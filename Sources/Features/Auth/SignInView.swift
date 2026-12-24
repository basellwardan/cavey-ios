import SwiftUI

/// Members can only sign in here. Accounts are created by an admin at the desk.
struct SignInView: View {
    private enum Field { case phone, password }

    @Environment(AppModel.self) private var model
    @AppStorage("dialCountry") private var countryISO = DialCountry.home.iso
    @State private var phone = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text("Sign in")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.cream)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)

            PhoneRow(countryISO: $countryISO, phone: $phone, isLogin: true).focused($focus, equals: .phone)
            PasswordRow(password: $password, isLogin: true, onSubmit: submit).focused($focus, equals: .password)

            if let text = problem ?? model.notice { ErrorLine(text: text).padding(.horizontal, 6) }

            GoldButton(title: "Sign in", busy: busy, action: submit).padding(.top, 4)

            Text("No account, or forgot your password? Ask at the desk.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .padding(.vertical, 8)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .contentShape(.rect)
        .onTapGesture { focus = nil }
        .onChange(of: focus) { model.typing = focus != nil }
        .sensoryFeedback(.error, trigger: problem) { $1 != nil }
    }

    private func submit() {
        guard !busy else { return }
        problem = nil
        guard let number = PhoneNumber.canonical(phone, country: PhoneRow.country(countryISO)) else {
            return fail("Enter your full phone number.", at: .phone)
        }
        if password.isEmpty { return fail("Enter your password.", at: .password) }

        focus = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await model.signIn(phone: number, password: password)
            } catch {
                withAnimation(.smooth) { problem = CaveyError.from(error).text }
            }
        }
    }

    private func fail(_ text: String, at field: Field) {
        withAnimation(.smooth) { problem = text }
        focus = field
    }
}
