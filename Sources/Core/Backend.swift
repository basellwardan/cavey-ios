import Foundation

/// Where the app finds its Supabase project (Project Settings, API).
/// The publishable key is meant to ship inside apps. Never put the secret key here.
enum Backend {
    static let projectURL = "https://ztdsujgcjvkxbejrovxx.supabase.co"
    static let publishableKey = "sb_publishable_hGsMWI7CU0Fc7FYfzoNikA_D5cROztU"

    static var isConfigured: Bool { !projectURL.isEmpty && !publishableKey.isEmpty }
}
