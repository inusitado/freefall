import Foundation

/// The macOS GUI always starts protected. Neither defaults nor a launch
/// argument may opt out. Other products (CLI, fixtures, test runner) are separate.
public enum ProviderOnly {
    public static let enabled = Bundle.main.bundleIdentifier == "ai.freefall.app"
        || ["FreefallApp", "Freefall"].contains(Bundle.main.executableURL?.lastPathComponent ?? "")

    public static let hosts = ["OpenAI": "api.openai.com", "Anthropic": "api.anthropic.com",
                               "Gemini": "generativelanguage.googleapis.com", "DeepSeek": "api.deepseek.com"]

    public static func initialChoice(saved: String?, automatic: Bool) -> String {
        guard !automatic, let saved, hosts[saved] != nil else { return "Demo" }
        return saved
    }
}
