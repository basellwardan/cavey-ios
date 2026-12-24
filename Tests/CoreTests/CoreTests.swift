import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import CaveyCore

final class PhoneTests: XCTestCase {
    func testEveryWayOfTypingANumberIsOneAccount() {
        for typed in ["0944123456", "944123456", "+963 944 123 456", "00963944123456", "963944123456",
                      "+963 0944 123 456", "0944-123-456", "٠٩٤٤١٢٣٤٥٦"] {
            XCTAssertEqual(PhoneNumber.canonical(typed, country: .home), "963944123456", typed)
        }
    }

    func testForeignNumberTypedInFullKeepsItsOwnCode() {
        XCTAssertEqual(PhoneNumber.canonical("+962 79 000 0000", country: .home), "962790000000")
    }

    func testRejectsNonsense() {
        for typed in ["", "abc", "0", "12345", "+1234567890123456789"] {
            XCTAssertNil(PhoneNumber.canonical(typed, country: .home), typed)
        }
    }

    func testAdminEmailIsTidiedAndChecked() {
        XCTAssertEqual(Login.email(typed: " Desk@Example.com ")?.name, "desk@example.com")
        for bad in ["", "desk", "@x.com", "desk@", "desk@x", "a b@x.com", "a@b@c.com"] { XCTAssertNil(Login.email(typed: bad), bad) }
        XCTAssertEqual(Login.phone("963944123456").name, "963944123456@phone.cavey.invalid")
    }

    func testAdminWithAnEmailHasNoPhone() throws {
        let json = #"{"id":"8b1f4d0e-6f0b-4d5e-9b67-0d7c1c8f3a11","phone":null,"email":"desk@example.com","full_name":"Desk","is_admin":true,"plans":[]}"#
        let admin = try SupabaseClient.decoder.decode(Member.self, from: Data(json.utf8))
        XCTAssertEqual(admin.contact, "desk@example.com")
        XCTAssertTrue(admin.isAdmin)
    }

    func testDisplay() {
        XCTAssertEqual(PhoneNumber.display("963944123456"), "+963 944 123 456")
        XCTAssertEqual(PhoneNumber.display("12025550143"), "+1 202 555 0143")
    }
}

final class TimeTests: XCTestCase {
    func testShortText() {
        let cases = [0: "0 min", 30: "30 sec", 60: "1 min", 61: "2 min", 2700: "45 min", 3600: "1h",
                     3541: "1h", 23040: "6h 24m", -5: "0 min"]
        for (seconds, text) in cases { XCTAssertEqual(TimeText.short(seconds), text) }
        XCTAssertEqual(TimeText.signed(-1800), "−30 min")
    }

    func testRunningPlanCountsDownAndStopsAtZero() {
        let t = Date(timeIntervalSince1970: 1000)
        let plan = Plan(kind: .study, totalSeconds: 7200, remainingSeconds: 3600, running: true, receivedAt: t)
        XCTAssertEqual(plan.remaining(at: t.addingTimeInterval(600)), 3000)
        XCTAssertEqual(plan.fraction(at: t), 0.5)
        XCTAssertFalse(plan.isLow(at: t))
        XCTAssertTrue(plan.isLow(at: t.addingTimeInterval(1800)))
        XCTAssertEqual(plan.remaining(at: t.addingTimeInterval(9999)), 0)
        XCTAssertFalse(plan.isRunning(at: t.addingTimeInterval(9999)))
        XCTAssertEqual(plan.remaining(at: t.addingTimeInterval(-50)), 3600)
    }

    func testPausedPlanStaysPutAndEmptyPlanIsNotLow() {
        let paused = Plan(kind: .gaming, totalSeconds: 3600, remainingSeconds: 3600, running: false, receivedAt: .distantPast)
        XCTAssertEqual(paused.remaining(at: Date()), 3600)
        let empty = Plan(kind: .gaming, totalSeconds: 0, remainingSeconds: 0, running: false)
        XCTAssertFalse(empty.isLow(at: Date()))
        XCTAssertEqual(empty.fraction(at: Date()), 0)
    }
}

final class ArcTests: XCTestCase {
    func testPointAndAngleAgree() {
        let track = ArcTrack(width: 402, top: 26)
        for angle in [-33.0, -10, 0, 20, 33] {
            let p = track.point(at: angle)
            XCTAssertEqual(track.angle(x: p.x, y: p.y), angle, accuracy: 0.001)
        }
        XCTAssertEqual(track.angle(x: -500, y: 80), -33)
        XCTAssertEqual(track.angle(x: 900, y: 80), 33)
        XCTAssertEqual(ArcTrack.progress(-33), 0)
        XCTAssertEqual(ArcTrack.progress(33), 1)
    }
}

final class MemoryStore: SessionStore, @unchecked Sendable {
    var value: AuthSession?
    init(_ value: AuthSession? = nil) { self.value = value }
    func load() -> AuthSession? { value }
    func save(_ session: AuthSession?) { value = session }
}

actor FakeServer {
    private(set) var requests: [URLRequest] = []
    private var answers: [(path: String, status: Int, body: String)]
    init(_ answers: [(String, Int, String)]) { self.answers = answers.map { (path: $0.0, status: $0.1, body: $0.2) } }

    func answer(_ request: URLRequest) throws -> (Data, Int) {
        requests.append(request)
        let path = request.url!.absoluteString
        guard let i = answers.firstIndex(where: { path.contains($0.path) }) else { throw URLError(.notConnectedToInternet) }
        let hit = answers.remove(at: i)
        return (Data(hit.body.utf8), hit.status)
    }
    func paths() -> [String] { requests.map { $0.url!.absoluteString.replacingOccurrences(of: "https://x.supabase.co", with: "") } }
    func json(_ i: Int) -> [String: Any] { (try? JSONSerialization.jsonObject(with: requests[i].httpBody ?? Data())) as? [String: Any] ?? [:] }
    func header(_ i: Int, _ name: String) -> String? { requests[i].value(forHTTPHeaderField: name) }
}

final class ClientTests: XCTestCase {
    let tokens = #"{"access_token":"A2","refresh_token":"R2","expires_in":3600,"token_type":"bearer"}"#
    let me = #"{"id":"8b1f4d0e-6f0b-4d5e-9b67-0d7c1c8f3a11","phone":"963944123456","full_name":"Sam","is_admin":false,"plans":[{"kind":"study","total_seconds":7200,"remaining_seconds":3600,"running":true},{"kind":"gaming","total_seconds":0,"remaining_seconds":0,"running":false}]}"#
    let live = AuthSession(accessToken: "A1", refreshToken: "R1", expiresAt: Date().addingTimeInterval(3000))

    func client(_ server: FakeServer, _ store: MemoryStore) -> SupabaseClient {
        SupabaseClient(base: "https://x.supabase.co/", key: "pk", store: store) { try await server.answer($0) }
    }

    func testSignInThenStatus() async throws {
        let server = FakeServer([("grant_type=password", 200, tokens), ("rpc/my_status", 200, me)])
        let store = MemoryStore()
        let api = client(server, store)
        try await api.signIn(.phone("963944123456"), password: "secret-pass")
        XCTAssertEqual(store.value?.accessToken, "A2")
        let member = try await api.status()
        XCTAssertEqual(member.fullName, "Sam")
        XCTAssertEqual(member.plan(.study).remainingSeconds, 3600)
        XCTAssertTrue(member.plan(.study).running)
        let paths = await server.paths(), body = await server.json(0)
        XCTAssertEqual(paths, ["/auth/v1/token?grant_type=password", "/rest/v1/rpc/my_status"])
        XCTAssertEqual(body["email"] as? String, "963944123456@phone.cavey.invalid")
        let auth0 = await server.header(0, "Authorization"), auth1 = await server.header(1, "Authorization")
        XCTAssertNil(auth0)
        XCTAssertEqual(auth1, "Bearer A2")
    }

    func testAdminCreatesAMemberThroughTheServerFunction() async throws {
        let detail = #"{"member":\#(me),"entries":[]}"#
        let server = FakeServer([("functions/v1/create-member", 201, #"{"id":"8b1f4d0e-6f0b-4d5e-9b67-0d7c1c8f3a11"}"#),
                                 ("admin_member", 200, detail)])
        let made = try await client(server, MemoryStore(live)).createMember(name: "Sam", phone: "963944123456", password: "long-enough")
        XCTAssertEqual(made.member.fullName, "Sam")
        let body = await server.json(0), token = await server.header(0, "Authorization")
        XCTAssertEqual(body as? [String: String], ["full_name": "Sam", "phone": "963944123456", "password": "long-enough"])
        XCTAssertEqual(token, "Bearer A1")
    }

    func testTakenNumberIsExplained() async {
        let server = FakeServer([("create-member", 422, #"{"code":"email_exists","message":"x"}"#)])
        await assertThrows(.phoneTaken) {
            _ = try await self.client(server, MemoryStore(self.live)).createMember(name: "S", phone: "963944123456", password: "long-enough")
        }
    }

    func testExpiredTokenIsRefreshedOnceForParallelCalls() async throws {
        let store = MemoryStore(AuthSession(accessToken: "A1", refreshToken: "R1", expiresAt: Date()))
        let server = FakeServer([("refresh_token", 200, tokens), ("my_status", 200, me), ("my_status", 200, me)])
        let api = client(server, store)
        async let a = api.status()
        async let b = api.status()
        _ = try await (a, b)
        let refreshes = await server.paths().filter { $0.contains("refresh_token") }.count
        XCTAssertEqual(refreshes, 1)
        XCTAssertEqual(store.value?.refreshToken, "R2")
    }

    func testRejectedTokenIsRenewedAndTheCallRetried() async throws {
        let server = FakeServer([("my_status", 401, #"{"code":"PGRST303","message":"JWT expired"}"#),
                                 ("refresh_token", 200, tokens), ("my_status", 200, me)])
        _ = try await client(server, MemoryStore(live)).status()
        let last = await server.header(2, "Authorization")
        XCTAssertEqual(last, "Bearer A2")
    }

    func testDeadRefreshTokenSignsOutButNoNetworkDoesNot() async {
        let old = AuthSession(accessToken: "A1", refreshToken: "R1", expiresAt: Date())
        let dead = MemoryStore(old)
        let server = FakeServer([("refresh_token", 400, #"{"error_code":"refresh_token_not_found","msg":"x"}"#)])
        await assertThrows(.signedOut) { _ = try await self.client(server, dead).status() }
        XCTAssertNil(dead.value)

        let offline = MemoryStore(old)
        await assertThrows(.offline) { _ = try await self.client(FakeServer([]), offline).status() }
        XCTAssertEqual(offline.value, old)
    }

    func testServerErrorsBecomePlainWords() {
        func map(_ status: Int, _ json: String) -> CaveyError { SupabaseClient.error(status: status, data: Data(json.utf8)) }
        XCTAssertEqual(map(400, #"{"code":400,"error_code":"invalid_credentials","msg":"x"}"#), .wrongCredentials)
        XCTAssertEqual(map(422, #"{"code":422,"error_code":"user_already_exists","msg":"x"}"#), .phoneTaken)
        XCTAssertEqual(map(403, #"{"code":"42501","message":"Only an admin can do this"}"#), .notAdmin)
        XCTAssertEqual(map(400, #"{"code":"22023","message":"No time left. Add hours first"}"#), .message("No time left. Add hours first"))
        XCTAssertEqual(map(429, "{}"), .tooManyTries)
        XCTAssertEqual(map(502, "<html>"), .message("Cavey's server has a problem. Try again in a moment."))
    }

    func testAdminCallSendsTheArgumentsTheDatabaseExpects() async throws {
        let detail = #"{"member":\#(me),"entries":[{"id":3,"kind":"study","seconds":-1200,"reason":"session","created_at":1766600000.5}]}"#
        let server = FakeServer([("admin_add_time", 200, detail)])
        let id = UUID()
        let result = try await client(server, MemoryStore(live)).addTime(id, kind: .gaming, minutes: 90)
        XCTAssertEqual(result.entries.first?.reason, .session)
        let body = await server.json(0)
        XCTAssertEqual(body["p_kind"] as? String, "gaming")
        XCTAssertEqual(body["p_minutes"] as? Int, 90)
        XCTAssertEqual(body["p_user"] as? String, id.uuidString)
    }

    func assertThrows(_ expected: CaveyError, _ work: () async throws -> Void, line: UInt = #line) async {
        do { try await work(); XCTFail("expected \(expected)", line: line) }
        catch { XCTAssertEqual(error as? CaveyError, expected, line: line) }
    }
}
