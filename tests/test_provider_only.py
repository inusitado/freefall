import unittest
from dataclasses import replace

from freefall.provider_only import make_config, parse_spec, prepare
from freefall.server.session import Session


class ProviderOnlyTests(unittest.TestCase):
    def test_specs(self):
        for spec in ("openai:gpt-4", "anthropic:claude-3", "gemini:gemini-2.5", "deepseek:chat", "fake:demo"):
            self.assertEqual(":".join(parse_spec(spec)), spec)
        for spec in (
            None,
            "",
            "openai",
            "fake:other",
            "chatgpt:abc",
            "openrouter:x",
            "openai:x/y",
            "openai:x\n",
            "openai:x:other",
            "OPENAI:x",
        ):
            with self.subTest(spec=spec), self.assertRaises(ValueError):
                parse_spec(spec)

    def test_environment_is_allowlisted(self):
        env = {
            "FREEFALL_OWNER_TOKEN": "x" * 32,
            "OPENAI_API_KEY": "selected",
            "GEMINI_API_KEY": "other",
            "HTTPS_PROXY": "proxy",
            "FREEFALL_OPENAI_BASE_URL": "override",
            "PATH": "untrusted",
            "HOME": "/example",
        }
        self.assertEqual(prepare("127.0.0.1", "openai:model", env), "openai")
        self.assertEqual(set(env), {"FREEFALL_OWNER_TOKEN", "OPENAI_API_KEY", "HOME"})

    def test_invalid_start_does_not_modify_environment(self):
        for host, token in (("localhost", "x" * 32), ("0.0.0.0", "x" * 32), ("127.0.0.1", "")):
            env = {"FREEFALL_OWNER_TOKEN": token, "HTTPS_PROXY": "proxy"}
            original = dict(env)
            with self.assertRaises(ValueError):
                prepare(host, "openai:model", env)
            self.assertEqual(env, original)

    def test_fresh_config_and_copy(self):
        cfg = make_config("deepseek:chat")
        self.assertEqual(cfg.decider, "local")
        self.assertEqual(cfg.stt, "off")
        self.assertFalse(cfg.grounder or cfg.live_provider or cfg.pointer or cfg.app_notes or cfg.log_sessions)
        self.assertTrue(cfg.confirmations)
        self.assertTrue(replace(cfg).provider_only)
        self.assertEqual(cfg.key_envs, {"deepseek": ["DEEPSEEK_API_KEY"]})

    def test_session_cannot_change_selection(self):
        s = Session(make_config("openai:model"))
        s.check_restricted_selection("openai:model", "local")
        with self.assertRaises(ValueError):
            s.check_restricted_selection("gemini:model")
        with self.assertRaises(ValueError):
            s.check_restricted_selection(decider="openai:model")


if __name__ == "__main__":
    unittest.main()
