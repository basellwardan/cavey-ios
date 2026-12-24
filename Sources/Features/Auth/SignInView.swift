import SwiftUI

struct SignInView: View {
    private enum Field { case name, phone, password }

    @Environment(AppModel.self) private var model
    @AppStorage("dialCountry") private var countryISO = DialCountry.home.iso
    @State private var creating = Launch.screen == "signup"
    @State private var name = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focus: Field?

    private var country: DialCountry { DialCountry.all.first { $0.iso == countryISO } ?? .home }

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text(creating ? "Create your account" : "Sign in")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.cream)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)

            if creating {
                GlassField {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                        .submitLabel(.next)
                        .focused($focus, equals: .name)
                        .onSubmit { focus = .phone }
                }
                .transition(.blurReplace)
            }

            GlassField {
                Menu {
                    Picker("Country", selection: $countryISO) {
                        ForEach(DialCountry.all) { Text("\($0.flag) \($0.name) +\($0.code)").tag($0.iso) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("+\(country.code)").monospacedDigit()
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Theme.gold)
                    .contentShape(.rect)
                }
                .accessibilityLabel("Country code, \(country.name)")
                TextField("Phone number", text: $phone)
                    .keyboardType(.phonePad)
                    .textContentType(.username)
                    .focused($focus, equals: .phone)
            }

            GlassField {
                Group {
                    if showPassword {
                        TextField("Password", text: $password)
                    } else {
                        SecureField("Password", text: $password)
                    }
                }
                .textContentType(creating ? .newPassword : .password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit(submit)
                Button(showPassword ? "Hide password" : "Show password",
                       systemImage: showPassword ? "eye.slash" : "eye") { showPassword.toggle() }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(Theme.secondary)
            }

            if let text = problem ?? model.notice { ErrorLine(text: text).padding(.horizontal, 6) }

            Button(action: submit) {
                ZStack {
                    Text(creating ? "Create account" : "Sign in").opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(Theme.ink) }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.gold)
            .disabled(busy)
            .padding(.top, 4)

            Button(creating ? "I already have an account" : "Create an account") {
                withAnimation(.smooth(duration: 0.35)) {
                    creating.toggle()
                    problem = nil
                }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Theme.cream)
            .frame(minHeight: 44)

            if !creating {
                Text("Forgot your password? Ask at the desk.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
            }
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
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if creating, cleanName.isEmpty { return fail("Enter your name.", at: .name) }
        guard let number = PhoneNumber.canonical(phone, country: country) else {
            return fail("Enter a full phone number.", at: .phone)
        }
        if password.isEmpty { return fail("Enter your password.", at: .password) }
        if creating, password.count < 8 { return fail(CaveyError.weakPassword.text, at: .password) }

        focus = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                if creating {
                    try await model.signUp(name: cleanName, phone: number, password: password)
                } else {
                    try await model.signIn(phone: number, password: password)
                }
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
