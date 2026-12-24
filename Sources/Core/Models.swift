import Foundation

enum PlanKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case study, gaming
    var id: String { rawValue }
}

struct Plan: Codable, Hashable, Sendable {
    var kind: PlanKind
    var totalSeconds: Int
    var remainingSeconds: Int
    var running: Bool
    /// When this balance was true. A running plan counts down from here, so the
    /// phone's clock setting never matters, only the time that passes.
    var receivedAt: Date

    init(kind: PlanKind, totalSeconds: Int, remainingSeconds: Int, running: Bool, receivedAt: Date = Date()) {
        self.kind = kind
        self.totalSeconds = totalSeconds
        self.remainingSeconds = remainingSeconds
        self.running = running
        self.receivedAt = receivedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(PlanKind.self, forKey: .kind)
        totalSeconds = try c.decode(Int.self, forKey: .totalSeconds)
        remainingSeconds = try c.decode(Int.self, forKey: .remainingSeconds)
        running = try c.decode(Bool.self, forKey: .running)
        receivedAt = try c.decodeIfPresent(Date.self, forKey: .receivedAt) ?? Date()
    }

    func remaining(at now: Date) -> Int {
        guard running else { return remainingSeconds }
        return max(0, remainingSeconds - Int(max(0, now.timeIntervalSince(receivedAt))))
    }

    func isRunning(at now: Date) -> Bool { running && remaining(at: now) > 0 }

    func fraction(at now: Date) -> Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1, Double(remaining(at: now)) / Double(totalSeconds))
    }

    /// Bought time that is nearly gone (or gone) turns the gauge red.
    func isLow(at now: Date) -> Bool { totalSeconds > 0 && remaining(at: now) <= 30 * 60 }
}

struct Member: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var phone: String?
    /// Only admins can have an email login. Members always have a phone number.
    var email: String?
    var fullName: String
    var isAdmin: Bool
    var plans: [Plan]

    var contact: String { phone.map(PhoneNumber.display) ?? email ?? "" }

    func plan(_ kind: PlanKind) -> Plan {
        plans.first { $0.kind == kind } ?? Plan(kind: kind, totalSeconds: 0, remainingSeconds: 0, running: false)
    }
}

struct TimeEntry: Codable, Equatable, Identifiable, Sendable {
    enum Reason: String, Codable, Sendable { case added, removed, session }
    var id: Int
    var kind: PlanKind
    var seconds: Int
    var reason: Reason
    var createdAt: Date
}

struct MemberDetail: Codable, Equatable, Sendable {
    var member: Member
    var entries: [TimeEntry]
}

struct MemberPage: Codable, Equatable, Sendable {
    var total: Int
    var studying: Int
    var gaming: Int
    var members: [Member]
}

struct Suggestion: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var body: String
    var fullName: String
    var phone: String
    var createdAt: Date
}

enum TimeText {
    /// "6h 24m", "45 min", "30 sec". Minutes round up so the last minute still reads "1 min".
    static func short(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s == 0 { return "0 min" }
        if s < 60 { return "\(s) sec" }
        let minutes = (s + 59) / 60
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    static func signed(_ seconds: Int) -> String { (seconds < 0 ? "−" : "+") + short(abs(seconds)) }
}
