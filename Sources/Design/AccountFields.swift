import SwiftUI

/// Country code and phone number, shared by sign-in and the admin's new member form.
struct PhoneRow: View {
    @Binding var countryISO: String
    @Binding var phone: String
    var isLogin = false

    static func country(_ iso: String) -> DialCountry { DialCountry.all.first { $0.iso == iso } ?? .home }

    var body: some View {
        let country = Self.country(countryISO)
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
                .textContentType(isLogin ? .username : nil)
        }
    }
}

struct PasswordRow: View {
    @Binding var password: String
    var isLogin = false
    var onSubmit: () -> Void = {}
    @State private var visible = false

    var body: some View {
        GlassField {
            Group {
                if visible {
                    TextField("Password", text: $password)
                } else {
                    SecureField("Password", text: $password)
                }
            }
            .textContentType(isLogin ? .password : nil)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.go)
            .onSubmit(onSubmit)
            Button(visible ? "Hide password" : "Show password", systemImage: visible ? "eye.slash" : "eye") { visible.toggle() }
                .labelStyle(.iconOnly)
                .foregroundStyle(Theme.secondary)
        }
        .onAppear { if !isLogin { visible = true } }
    }
}

/// The gold glass button that finishes a form, with a spinner while it works.
struct GoldButton: View {
    let title: String
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(busy ? 0 : 1)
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
    }
}
