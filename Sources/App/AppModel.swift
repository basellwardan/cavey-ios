import SwiftUI

@MainActor @Observable
final class AppModel {
    enum Stage { case intro, signedOut, member, admin }

    private(set) var stage: Stage = .intro
    private(set) var me: Member?
    /// Shown quietly when the numbers on screen may be out of date.
    private(set) var notice: String?
    /// The logo tucks up out of the way while someone is typing.
    var typing = false

    let api: any CaveyAPI
    private let cache: UserDefaults
    private static let cacheKey = "cavey.me"

    init(api: any CaveyAPI, cache: UserDefaults = .standard) {
        self.api = api
        self.cache = cache
    }

    static func launch() -> AppModel {
        #if DEBUG
        if let screen = Launch.screen {
            return AppModel(api: DemoAPI(screen: screen), cache: UserDefaults(suiteName: "demo") ?? .standard)
        }
        #endif
        return AppModel(api: SupabaseClient.live())
    }

    /// Works out where the app should open, without showing it yet.
    func restore() async -> Stage {
        guard await api.hasSession() else { return .signedOut }
        do {
            try await load()
        } catch {
            let problem = CaveyError.from(error)
            notice = problem.text
            guard problem != .signedOut, let saved = cachedMember() else { return .signedOut }
            me = saved
        }
        return home
    }

    func open(_ stage: Stage) { self.stage = stage }

    func signIn(phone: String, password: String) async throws {
        try await api.signIn(phone: phone, password: password)
        try await enter()
    }

    func signUp(name: String, phone: String, password: String) async throws {
        try await api.signUp(name: name, phone: phone, password: password)
        try await enter()
    }

    func signOut() async {
        await api.signOut()
        leave(because: nil)
    }

    func refresh() async {
        guard stage == .member || stage == .admin else { return }
        do {
            try await load()
            if stage != home { withAnimation(.smooth(duration: 0.6)) { stage = home } }
        } catch {
            handle(error)
        }
    }

    /// Call with any error from the server: ends the session here if it ended there.
    func handle(_ error: Error) {
        let problem = CaveyError.from(error)
        if problem == .signedOut { leave(because: problem.text) } else { notice = problem.text }
    }

    private var home: Stage { me?.isAdmin == true ? .admin : .member }

    private func enter() async throws {
        try await load()
        typing = false
        withAnimation(.spring(duration: 0.8, bounce: 0.12)) { stage = home }
    }

    private func leave(because reason: String?) {
        notice = reason
        cache.removeObject(forKey: Self.cacheKey)
        withAnimation(.spring(duration: 0.8, bounce: 0.12)) {
            me = nil
            stage = .signedOut
        }
    }

    private func load() async throws {
        let fresh = try await api.status()
        me = fresh
        notice = nil
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .secondsSince1970
        cache.set(try? encoder.encode(fresh), forKey: Self.cacheKey)
    }

    private func cachedMember() -> Member? {
        cache.data(forKey: Self.cacheKey).flatMap { try? SupabaseClient.decoder.decode(Member.self, from: $0) }
    }
}
