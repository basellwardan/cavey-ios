import SwiftUI

/// The only way a Cavey account is made: an admin enters the name, phone number
/// and a first password, then hands the password to the member.
struct NewMemberSheet: View {
    let created: (Member) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("dialCountry") private var countryISO = DialCountry.home.iso
    @State private var name = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    GlassField {
                        TextField("Name", text: $name).autocorrectionDisabled()
                    }
                    PhoneRow(countryISO: $countryISO, phone: $phone)
                    PasswordRow(password: $password, onSubmit: submit)
                    Text("Tell the member this password. They sign in with their phone number.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                    if let problem { ErrorLine(text: problem).padding(.horizontal, 6) }
                    GoldButton(title: "Create account", busy: busy, action: submit).padding(.top, 6)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
            }
            .navigationTitle("New member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.height(440), .large])
        .interactiveDismissDisabled(busy)
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
    }

    private func submit() {
        guard !busy else { return }
        problem = nil
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanName.isEmpty { return fail("Enter the member's name.") }
        guard let number = PhoneNumber.canonical(phone, country: PhoneRow.country(countryISO)) else {
            return fail("Enter a full phone number.")
        }
        if password.count < 8 { return fail("The password needs at least 8 characters.") }

        busy = true
        Task {
            defer { busy = false }
            do {
                let detail = try await model.api.createMember(name: cleanName, phone: number, password: password)
                dismiss()
                created(detail.member)
            } catch {
                model.handle(error)
                fail(CaveyError.from(error).text)
            }
        }
    }

    private func fail(_ text: String) { withAnimation(.smooth) { problem = text } }
}
