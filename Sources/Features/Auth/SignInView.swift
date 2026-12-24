import SwiftUI

/// Members sign in with their phone number. Accounts are created by an admin at the
/// desk. Admins can switch to an email login with the link at the bottom.
struct SignInView: View {
    private enum Field { case login, password }

    @Environment(AppModel.self) private var model
    @AppStorage("dialCountry") private var countryISO = DialCountry.home.iso
    @State private var asAdmin = Launch.screen == "adminlogin"
    @State private var phone = ""
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Field?

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text(asAdmin ? "Admin sign in" : "Sign in")
                .contentTransition(.opacity)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.cream)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)

            Group {
                if asAdmin {
                    GlassField {
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    .transition(.blurReplace)
                } else {
                    PhoneRow(countryISO: $countryISO, phone: $phone, isLogin: true).transition(.blurReplace)
                }
            }
            .focused($focus, equals: .login)
            PasswordRow(password: $password, isLogin: true, onSubmit: submit).focused($focus, equals: .password)

            if let text = problem ?? model.notice { ErrorLine(text: text).padding(.horizontal, 6) }

            GoldButton(title: "Sign in", busy: busy, action: submit).padding(.top, 4)

            if !asAdmin {
                Text("No account, or forgot your password? Ask at the desk.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
            Button(asAdmin ? "Sign in with a phone number" : "Admin sign in") {
                focus = nil
                withAnimation(.smooth(duration: 0.35)) {
                    asAdmin.toggle()
                    problem = nil
                }
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.cream.opacity(0.85))
            .frame(minHeight: 44)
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
        let login = asAdmin ? Login.email(typed: email)
            : PhoneNumber.canonical(phone, country: PhoneRow.country(countryISO)).map { Login.phone($0) }
        guard let login else {
            return fail(asAdmin ? "Enter your full email address." : "Enter your full phone number.", at: .login)
        }
        if password.isEmpty { return fail("Enter your password.", at: .password) }

        focus = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                try await model.signIn(login, password: password)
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
