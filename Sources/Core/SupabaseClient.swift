import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum CaveyError: Error, Equatable {
    case wrongCredentials, phoneTaken, weakPassword, tooManyTries
    case signUpClosed, signedOut, notAdmin, offline, notConfigured
    case message(String)

    var text: String {
        switch self {
        case .wrongCredentials: "That phone number and password don't match."
        case .phoneTaken: "This number already has an account. Sign in instead."
        case .weakPassword: "Choose a longer password, at least 8 characters."
        case .tooManyTries: "Too many tries. Wait a minute, then try again."
        case .signUpClosed: "New accounts can't be created right now. Ask at the desk."
        case .signedOut: "You've been signed out. Sign in again."
        case .notAdmin: "Only an admin can do this."
        case .offline: "Can't reach Cavey. Check your internet connection."
        case .notConfigured: "This build isn't connected to a server yet."
        case .message(let text): text
        }
    }

    static func from(_ error: Error) -> CaveyError {
        (error as? CaveyError) ?? (error is URLError ? .offline : .message("Something went wrong. Try again."))
    }
}

protocol CaveyAPI: Sendable {
    func hasSession() async -> Bool
    func signIn(phone: String, password: String) async throws
    func signUp(name: String, phone: String, password: String) async throws
    func signOut() async
    func status() async throws -> Member
    func sendSuggestion(_ body: String) async throws
    func members(search: String) async throws -> MemberPage
    func member(_ id: UUID) async throws -> MemberDetail
    func addTime(_ id: UUID, kind: PlanKind, minutes: Int) async throws -> MemberDetail
    func setSession(_ id: UUID, kind: PlanKind, running: Bool) async throws -> MemberDetail
    func resetPassword(_ id: UUID, to password: String) async throws
    func suggestions() async throws -> [Suggestion]
}

struct AuthSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
}

protocol SessionStore: Sendable {
    func load() -> AuthSession?
    func save(_ session: AuthSession?)
}

typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

/// A small client for the parts of Supabase that Cavey uses: password sign-in,
/// token refresh, and calling the database functions in supabase/schema.sql.
actor SupabaseClient: CaveyAPI {
    private let base: String
    private let key: String
    private let store: SessionStore
    private let transport: Transport
    private var session: AuthSession?
    private var refreshing: Task<AuthSession, Error>?

    init(base: String, key: String, store: SessionStore, transport: @escaping Transport) {
        self.base = base.hasSuffix("/") ? String(base.dropLast()) : base
        self.key = key
        self.store = store
        self.transport = transport
        session = store.load()
    }

    /// Supabase's login name for a phone number. ".invalid" can never receive mail.
    static func login(for phone: String) -> String { "\(phone)@phone.cavey.invalid" }

    // MARK: Account

    func hasSession() -> Bool { session != nil }

    func signIn(phone: String, password: String) async throws {
        let data = try await send("/auth/v1/token?grant_type=password",
                                  body: ["email": Self.login(for: phone), "password": password])
        keep(try Self.session(from: data))
    }

    func signUp(name: String, phone: String, password: String) async throws {
        let data = try await send("/auth/v1/signup",
                                  body: ["email": Self.login(for: phone), "password": password,
                                         "data": ["full_name": name]])
        // No tokens in the answer means the project still waits for an email confirmation.
        guard let new = try? Self.session(from: data) else { throw CaveyError.signUpClosed }
        keep(new)
    }

    func signOut() async {
        if let token = session?.accessToken {
            _ = try? await send("/auth/v1/logout?scope=local", body: [:], token: token)
        }
        keep(nil)
    }

    // MARK: Database functions

    func status() async throws -> Member { try await rpc("my_status") }
    func sendSuggestion(_ body: String) async throws { _ = try await call("send_suggestion", ["p_body": body]) }
    func members(search: String) async throws -> MemberPage { try await rpc("admin_members", ["p_search": search]) }
    func member(_ id: UUID) async throws -> MemberDetail { try await rpc("admin_member", ["p_user": id.uuidString]) }

    func addTime(_ id: UUID, kind: PlanKind, minutes: Int) async throws -> MemberDetail {
        try await rpc("admin_add_time", ["p_user": id.uuidString, "p_kind": kind.rawValue, "p_minutes": minutes])
    }

    func setSession(_ id: UUID, kind: PlanKind, running: Bool) async throws -> MemberDetail {
        try await rpc("admin_set_session", ["p_user": id.uuidString, "p_kind": kind.rawValue, "p_running": running])
    }

    func resetPassword(_ id: UUID, to password: String) async throws {
        _ = try await call("admin_reset_password", ["p_user": id.uuidString, "p_password": password])
    }

    func suggestions() async throws -> [Suggestion] { try await rpc("admin_suggestions") }

    // MARK: Plumbing

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    private func rpc<T: Decodable>(_ name: String, _ args: [String: Any] = [:]) async throws -> T {
        let data = try await call(name, args)
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw CaveyError.message("Cavey sent an answer this app can't read. Update the app.")
        }
    }

    private func call(_ name: String, _ args: [String: Any]) async throws -> Data {
        // Encoded up front so nothing non-Sendable crosses an await.
        let body = try JSONSerialization.data(withJSONObject: args)
        let token = try await freshToken()
        do {
            return try await send("/rest/v1/rpc/\(name)", data: body, token: token)
        } catch CaveyError.signedOut {
            // The token was revoked or expired early: renew it once, then retry.
            let renewed = try await renew(replacing: token)
            return try await send("/rest/v1/rpc/\(name)", data: body, token: renewed)
        }
    }

    private func freshToken() async throws -> String {
        guard let session else { throw CaveyError.signedOut }
        guard session.expiresAt.timeIntervalSinceNow < 60 else { return session.accessToken }
        return try await renew(replacing: session.accessToken)
    }

    /// Refresh tokens work once, so callers that need a new one share a single request.
    private func renew(replacing old: String) async throws -> String {
        if let refreshing { return try await refreshing.value.accessToken }
        guard let current = session else { throw CaveyError.signedOut }
        if current.accessToken != old { return current.accessToken }

        let task = Task { () throws -> AuthSession in
            let data = try await self.send("/auth/v1/token?grant_type=refresh_token",
                                           body: ["refresh_token": current.refreshToken])
            return try Self.session(from: data)
        }
        refreshing = task
        defer { refreshing = nil }
        do {
            let new = try await task.value
            keep(new)
            return new.accessToken
        } catch let error as CaveyError where error != .offline && error != .tooManyTries {
            keep(nil)
            throw CaveyError.signedOut
        }
    }

    private func keep(_ new: AuthSession?) {
        session = new
        store.save(new)
    }

    private func send(_ path: String, body: [String: Any], token: String? = nil) async throws -> Data {
        try await send(path, data: try JSONSerialization.data(withJSONObject: body), token: token)
    }

    private func send(_ path: String, data body: Data, token: String?) async throws -> Data {
        guard !base.isEmpty, !key.isEmpty, let url = URL(string: base + path) else { throw CaveyError.notConfigured }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let status: Int
        do {
            (data, status) = try await transport(request)
        } catch {
            throw CaveyError.offline
        }
        guard (200..<300).contains(status) else { throw Self.error(status: status, data: data) }
        return data
    }

    private struct TokenAnswer: Decodable {
        var accessToken: String
        var refreshToken: String
        var expiresIn: Double
    }

    static func session(from data: Data) throws -> AuthSession {
        let answer = try decoder.decode(TokenAnswer.self, from: data)
        return AuthSession(accessToken: answer.accessToken, refreshToken: answer.refreshToken,
                           expiresAt: Date().addingTimeInterval(answer.expiresIn))
    }

    static func error(status: Int, data: Data) -> CaveyError {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let code = json["error_code"] as? String ?? json["code"] as? String ?? ""
        let text = json["msg"] as? String ?? json["message"] as? String ?? json["error_description"] as? String
        switch code {
        case "invalid_credentials": return .wrongCredentials
        case "user_already_exists", "email_exists": return .phoneTaken
        case "weak_password": return .weakPassword
        case "signup_disabled", "email_provider_disabled", "email_address_invalid", "email_not_confirmed":
            return .signUpClosed
        case "42501": return .notAdmin
        // Raised on purpose by schema.sql, written to be shown to people.
        case "22023", "54000", "P0002": return .message(text ?? "That didn't work.")
        default: break
        }
        switch status {
        case 401: return .signedOut
        case 429: return .tooManyTries
        case 500...: return .message("Cavey's server has a problem. Try again in a moment.")
        default: return .message(text ?? "Something went wrong. Try again.")
        }
    }
}
