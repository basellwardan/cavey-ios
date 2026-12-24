import Foundation

/// Where the app finds its Supabase project (Project Settings, API).
/// The publishable key is meant to ship inside apps. Never put the secret key here.
enum Backend {
    static let projectURL = ""
    static let publishableKey = ""

    static var isConfigured: Bool { !projectURL.isEmpty && !publishableKey.isEmpty }
}
