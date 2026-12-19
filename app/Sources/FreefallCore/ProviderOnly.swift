import Foundation

/// The macOS GUI always starts protected. Neither defaults nor a launch
/// argument may opt out. Other products (CLI, fixtures, test runner) are separate.
public enum ProviderOnly {
    public static let enabled = Bundle.main.bundleIdentifier == "ai.freefall.app"
        || ["FreefallApp", "Freefall"].contains(Bundle.main.executableURL?.lastPathComponent ?? "")

    public static let hosts = ["OpenAI": "api.openai.com", "Anthropic": "api.anthropic.com",
                               "Gemini": "generativelanguage.googleapis.com", "DeepSeek": "api.deepseek.com"]

    /// Neither another instance with the same name nor a recycled pid is the
    /// process whose windows the user agreed to share.
    public static func matches(_ authorized: ProcessIdentity?, bound: ProcessIdentity?, current: ProcessIdentity?) -> Bool {
        guard let authorized else { return false }
        return authorized == bound && ProcessIdentity.stillBound(authorized, current: current)
    }

    public static func initialChoice(saved: String?, automatic: Bool) -> String {
        guard !automatic, let saved, hosts[saved] != nil else { return "Demo" }
        return saved
    }
}
