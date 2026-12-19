import Foundation
import Testing
@testable import FreefallCore

@Suite struct ProviderOnlyLaunchTests {
    @Test func neverReusesAnAutomaticChoice() {
        #expect(ProviderOnly.initialChoice(saved: "ChatGPT plan", automatic: true) == "Demo")
        #expect(ProviderOnly.initialChoice(saved: "OpenAI", automatic: true) == "Demo")
        #expect(ProviderOnly.initialChoice(saved: "Anthropic", automatic: false) == "Anthropic")
        #expect(ProviderOnly.initialChoice(saved: "OpenRouter", automatic: false) == "Demo")
    }

    @Test func approvalIsForOneProcessLifetime() {
        let selected = ProcessIdentity(pid: 140, startSec: 112, startUsec: 5)
        let reused = ProcessIdentity(pid: 140, startSec: 112, startUsec: 6)
        let other = ProcessIdentity(pid: 141, startSec: 112, startUsec: 5)
        #expect(ProviderOnly.matches(selected, bound: selected, current: selected))
        #expect(!ProviderOnly.matches(nil, bound: nil, current: nil))
        #expect(!ProviderOnly.matches(selected, bound: nil, current: selected))
        #expect(!ProviderOnly.matches(selected, bound: selected, current: nil))
        #expect(!ProviderOnly.matches(selected, bound: other, current: other))
        #expect(!ProviderOnly.matches(selected, bound: selected, current: reused))
        #expect(!ProviderOnly.matches(selected, bound: reused, current: reused))
    }

    @Test func canonicalEndpointOnly() {
        #expect(BrainLaunch.providerOnlyEndpoint("ws://127.0.0.1:8765/v1/session")?.port == 8765)
        for value in [
            "ws://localhost:8765/v1/session", "wss://127.0.0.1:8765/v1/session",
            "ws://127.0.0.1/v1/session", "ws://127.0.0.1:8765/v1/session?x=1",
            "ws://user@127.0.0.1:8765/v1/session", "ws://127.0.0.1:8765/v1/session#x",
            "ws://127.0.0.1:8765/v1/%73ession", "ws://127.0.0.1:0/v1/session",
            "ws://example.com:8765/v1/session"
        ] {
            #expect(BrainLaunch.providerOnlyEndpoint(value) == nil)
        }
    }

    @Test func onlySupportedProviders() {
        #expect(BrainLaunch.providerOnlyKey("fake:demo").valid)
        #expect(BrainLaunch.providerOnlyKey("fake:demo").account == nil)
        for (spec, key) in [("openai:model", "OPENAI_API_KEY"), ("anthropic:model", "ANTHROPIC_API_KEY"),
                            ("gemini:model", "GEMINI_API_KEY"), ("deepseek:model", "DEEPSEEK_API_KEY")] {
            #expect(BrainLaunch.providerOnlyKey(spec).account == key)
        }
        for spec in ["fake:other", "openrouter:model", "ollama:model", "chatgpt:default", "openai:",
                     "openai:-x", "openai:a b", "OpenAI:model"] {
            #expect(!BrainLaunch.providerOnlyKey(spec).valid)
        }
    }

    @Test func environmentIsAnAllowlist() throws {
        let base = ["HOME": "/home/test", "LANG": "en_US.UTF-8", "PATH": "/untrusted",
                    "HTTPS_PROXY": "proxy", "PYTHONPATH": "/untrusted", "FREEFALL_PROVIDER": "other",
                    "OPENAI_API_KEY": "inherited", "DYLD_INSERT_LIBRARIES": "library"]
        let keys = ["OPENAI_API_KEY": "other", "ANTHROPIC_API_KEY": "selected"]
        let env = try #require(BrainLaunch.providerOnlyEnvironment(base: base, keys: keys,
                               spec: "anthropic:model", ownerToken: "test-token"))
        #expect(env["ANTHROPIC_API_KEY"] == "selected")
        #expect(env["FREEFALL_APP_KEYS"] == "ANTHROPIC_API_KEY")
        #expect(env["FREEFALL_OWNER_TOKEN"] == "test-token")
        #expect(env["HOME"] == "/home/test")
        for name in ["OPENAI_API_KEY", "PATH", "HTTPS_PROXY", "PYTHONPATH", "FREEFALL_PROVIDER",
                     "DYLD_INSERT_LIBRARIES"] {
            #expect(env[name] == nil)
        }
        let demo = try #require(BrainLaunch.providerOnlyEnvironment(base: base, keys: keys,
                                spec: "fake:demo", ownerToken: "test-token"))
        #expect(demo["ANTHROPIC_API_KEY"] == nil && demo["OPENAI_API_KEY"] == nil)
        #expect(demo["FREEFALL_APP_KEYS"] == "")
        #expect(BrainLaunch.providerOnlyEnvironment(base: base, keys: keys, spec: "fake:demo", ownerToken: "") == nil)
    }

    @Test func strictCommandUsesOnlyBundledPythonAndIgnoresExtras() throws {
        let cmd = try BrainLaunch.command(install: .init(python: "/other/python"), bundlePath: "/App",
            uvCandidates: ["/uv"], host: "127.0.0.1", port: 8765, providerSpec: "fake:demo",
            extraArguments: ["--stt", "openai:other"], providerOnly: true, exists: { $0 == "/App/Contents/Resources/brain/python/bin/python3" })
        #expect(cmd.bundled)
        #expect(cmd.arguments == ["-I", "-B", "-u", "-m", "freefall.cli", "serve", "--host",
                                  "127.0.0.1", "--port", "8765", "--provider-only", "--app-provider", "fake:demo"])
        #expect(throws: BrainLaunch.LaunchError.notInstalled) {
            try BrainLaunch.command(install: .init(python: "/other/python"), bundlePath: "/App",
                uvCandidates: ["/uv"], host: "127.0.0.1", port: 8765, providerSpec: "fake:demo",
                providerOnly: true, exists: { $0 == "/other/python" })
        }
        #expect(throws: BrainLaunch.LaunchError.notInstalled) {
            try BrainLaunch.command(install: nil, bundlePath: "/App", uvCandidates: [],
                host: "0.0.0.0", port: 8765, providerSpec: "fake:demo", providerOnly: true, exists: { _ in true })
        }
    }

    @Test func selfTestCanDisableUVFallback() {
        #expect(throws: BrainLaunch.LaunchError.notInstalled) {
            try BrainLaunch.command(install: .init(root: "/repo"), bundlePath: "/App", uvCandidates: ["/uv"],
                host: "127.0.0.1", port: 8765, providerSpec: "fake:demo", providerOnly: false,
                allowUV: false, exists: { $0 == "/repo/pyproject.toml" || $0 == "/uv" })
        }
    }
}
