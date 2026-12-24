import Foundation

/// `-demo <screen>` opens a screen with sample data, for screenshots.
/// Debug builds only: the shipped app has no demo mode.
enum Launch {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "demo")
        #else
        return nil
        #endif
    }
}

#if DEBUG
actor DemoAPI: CaveyAPI {
    private var people: [Member]
    private var log: [UUID: [TimeEntry]] = [:]
    private var signedInAs: Int?
    private var nextID = 100

    init(screen: String) {
        func member(_ name: String, _ phone: String?, email: String? = nil, admin: Bool = false,
                    study: (Int, Int, Bool), gaming: (Int, Int, Bool)) -> Member {
            Member(id: UUID(), phone: phone, email: email, fullName: name, isAdmin: admin, plans: [
                Plan(kind: .study, totalSeconds: study.0 * 60, remainingSeconds: study.1 * 60, running: study.2),
                Plan(kind: .gaming, totalSeconds: gaming.0 * 60, remainingSeconds: gaming.1 * 60, running: gaming.2),
            ])
        }
        people = [
            member("Demo Member", "963900000001", study: (600, 384, true), gaming: (120, 25, false)),
            member("Demo Desk", nil, email: "desk@example.com", admin: true, study: (0, 0, false), gaming: (0, 0, false)),
            member("Sample Student", "963900000003", study: (300, 210, false), gaming: (180, 96, true)),
            member("Test Player", "963900000004", study: (0, 0, false), gaming: (300, 300, false)),
            member("Example Guest", "963900000005", study: (60, 12, false), gaming: (0, 0, false)),
        ]
        switch screen {
        case "intro", "login", "adminlogin": signedInAs = nil
        case "admin", "new", "member", "custom", "suggestions": signedInAs = 1
        case "empty": signedInAs = 3
        default: signedInAs = 0
        }
        log[people[0].id] = [
            TimeEntry(id: 3, kind: .study, seconds: -5400, reason: .session, createdAt: .now.addingTimeInterval(-9000)),
            TimeEntry(id: 2, kind: .gaming, seconds: 7200, reason: .added, createdAt: .now.addingTimeInterval(-90000)),
            TimeEntry(id: 1, kind: .study, seconds: 36000, reason: .added, createdAt: .now.addingTimeInterval(-95000)),
        ]
    }

    func hasSession() -> Bool { signedInAs != nil }
    func signIn(_ login: Login, password: String) throws {
        guard let i = people.firstIndex(where: { ($0.phone.map { Login.phone($0) } ?? $0.email.map { Login.email($0) }) == login }) else { throw CaveyError.wrongCredentials }
        signedInAs = i
    }
    func signOut() { signedInAs = nil }
    func status() throws -> Member {
        guard let signedInAs else { throw CaveyError.signedOut }
        return people[signedInAs]
    }
    func sendSuggestion(_ body: String) {}
    func members(search: String) -> MemberPage {
        let found = people.filter { !$0.isAdmin }.filter { search.isEmpty || $0.fullName.localizedCaseInsensitiveContains(search) || ($0.phone ?? "").contains(search) }
        return MemberPage(total: people.count - 1, studying: 1, gaming: 1, members: found)
    }
    func createMember(name: String, phone: String, password: String) throws -> MemberDetail {
        guard !people.contains(where: { $0.phone == phone }) else { throw CaveyError.phoneTaken }
        let new = Member(id: UUID(), phone: phone, fullName: name, isAdmin: false,
                         plans: PlanKind.allCases.map { Plan(kind: $0, totalSeconds: 0, remainingSeconds: 0, running: false) })
        people.append(new)
        return try member(new.id)
    }
    func member(_ id: UUID) throws -> MemberDetail {
        guard let person = people.first(where: { $0.id == id }) else { throw CaveyError.message("Member not found") }
        return MemberDetail(member: person, entries: log[id] ?? [])
    }
    func addTime(_ id: UUID, kind: PlanKind, minutes: Int) throws -> MemberDetail {
        change(id, kind) { plan in
            plan.remainingSeconds = max(0, plan.remaining(at: .now) + minutes * 60)
            plan.receivedAt = .now
            if minutes > 0 { plan.totalSeconds = plan.remainingSeconds }
        }
        nextID += 1
        log[id, default: []].insert(TimeEntry(id: nextID, kind: kind, seconds: minutes * 60,
                                              reason: minutes > 0 ? .added : .removed, createdAt: .now), at: 0)
        return try member(id)
    }
    func setSession(_ id: UUID, kind: PlanKind, running: Bool) throws -> MemberDetail {
        change(id, kind) { plan in
            plan.remainingSeconds = plan.remaining(at: .now)
            plan.receivedAt = .now
            plan.running = running
        }
        return try member(id)
    }
    func resetPassword(_ id: UUID, to password: String) {}
    func suggestions() -> [Suggestion] {
        [Suggestion(id: 2, body: "More sockets near the window tables, please.", fullName: "Sample Student",
                    phone: "963900000003", createdAt: .now.addingTimeInterval(-3600)),
         Suggestion(id: 1, body: "A quiet hour after 9 pm during exams.", fullName: "Demo Member",
                    phone: "963900000001", createdAt: .now.addingTimeInterval(-86400))]
    }

    private func change(_ id: UUID, _ kind: PlanKind, _ edit: (inout Plan) -> Void) {
        guard let i = people.firstIndex(where: { $0.id == id }),
              let j = people[i].plans.firstIndex(where: { $0.kind == kind }) else { return }
        edit(&people[i].plans[j])
    }
}
#endif
