import Foundation

struct DialCountry: Identifiable, Hashable, Sendable {
    let iso: String
    let name: String
    let code: String

    var id: String { iso }

    var flag: String {
        iso.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map { String($0) }.joined()
    }

    /// The lounge's own country, preselected on the sign-in screen.
    static let home = DialCountry(iso: "SY", name: "Syria", code: "963")

    static let all: [DialCountry] = [
        home,
        .init(iso: "DZ", name: "Algeria", code: "213"),
        .init(iso: "BH", name: "Bahrain", code: "973"),
        .init(iso: "CA", name: "Canada", code: "1"),
        .init(iso: "EG", name: "Egypt", code: "20"),
        .init(iso: "FR", name: "France", code: "33"),
        .init(iso: "DE", name: "Germany", code: "49"),
        .init(iso: "IQ", name: "Iraq", code: "964"),
        .init(iso: "JO", name: "Jordan", code: "962"),
        .init(iso: "KW", name: "Kuwait", code: "965"),
        .init(iso: "LB", name: "Lebanon", code: "961"),
        .init(iso: "LY", name: "Libya", code: "218"),
        .init(iso: "MA", name: "Morocco", code: "212"),
        .init(iso: "NL", name: "Netherlands", code: "31"),
        .init(iso: "OM", name: "Oman", code: "968"),
        .init(iso: "PS", name: "Palestine", code: "970"),
        .init(iso: "QA", name: "Qatar", code: "974"),
        .init(iso: "SA", name: "Saudi Arabia", code: "966"),
        .init(iso: "SD", name: "Sudan", code: "249"),
        .init(iso: "SE", name: "Sweden", code: "46"),
        .init(iso: "TN", name: "Tunisia", code: "216"),
        .init(iso: "TR", name: "Türkiye", code: "90"),
        .init(iso: "AE", name: "United Arab Emirates", code: "971"),
        .init(iso: "GB", name: "United Kingdom", code: "44"),
        .init(iso: "US", name: "United States", code: "1"),
        .init(iso: "YE", name: "Yemen", code: "967"),
    ]
}

/// What someone signs in with, in the form Supabase stores.
enum Login: Equatable, Sendable {
    case phone(String)
    case email(String)

    var name: String {
        switch self {
        // ".invalid" is a reserved ending that can never receive mail.
        case .phone(let digits): "\(digits)@phone.cavey.invalid"
        case .email(let address): address
        }
    }

    static func email(typed: String) -> Login? {
        let address = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !address.contains(" ") else { return nil }
        return .email(address)
    }
}

enum PhoneNumber {
    /// Turns whatever was typed into one canonical form (country code plus number,
    /// digits only), so 0944…, 944…, +963 944… and ٠٩٤٤… are all the same account.
    static func canonical(_ input: String, country: DialCountry) -> String? {
        var digits = input.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.map(String.init).joined()
        let plus = input.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("+")
        var international = plus
        if !plus, digits.hasPrefix("00") {
            digits.removeFirst(2)
            international = true
        }
        if digits.hasPrefix(country.code), international || digits.count > 10 {
            digits.removeFirst(country.code.count)
            international = false
        }
        if !international {
            let national = String(digits.drop { $0 == "0" })
            guard national.count >= 6 else { return nil }
            digits = country.code + national
        }
        guard (8...15).contains(digits.count), digits.first != "0" else { return nil }
        return digits
    }

    /// "963944123456" becomes "+963 944 123 456".
    static func display(_ canonical: String) -> String {
        let code = DialCountry.all.map(\.code).filter { canonical.hasPrefix($0) }.max { $0.count < $1.count } ?? ""
        var rest = Substring(canonical.dropFirst(code.count))
        var groups: [Substring] = []
        while rest.count > 4 {
            groups.append(rest.prefix(3))
            rest = rest.dropFirst(3)
        }
        groups.append(rest)
        return (["+" + code] + groups.map(String.init)).joined(separator: code.isEmpty ? "" : " ")
    }
}
