"""Restricted app startup. This mode never loads user configuration."""

import os
import re
import sys
from dataclasses import dataclass
from typing import ClassVar

from .config import Config

KEYS = {
    "openai": ("OPENAI_API_KEY",),
    "anthropic": ("ANTHROPIC_API_KEY",),
    "gemini": ("GEMINI_API_KEY",),
    "deepseek": ("DEEPSEEK_API_KEY",),
    "fake": (),
}
MODEL = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", re.ASCII)
OWNER_TOKEN = "FREEFALL_OWNER_TOKEN"


@dataclass
class ProviderOnlyConfig(Config):
    # A class attribute survives dataclasses.replace() without changing the
    # ordinary configuration schema.
    provider_only: ClassVar[bool] = True


def parse_spec(spec):
    if not isinstance(spec, str):
        raise ValueError("provider-only requires an app provider")
    vendor, sep, model = spec.partition(":")
    if vendor not in KEYS or not sep or not MODEL.fullmatch(model) or (vendor == "fake" and model != "demo"):
        raise ValueError("invalid provider-only app provider")
    return vendor, model


def make_config(spec):
    vendor, _ = parse_spec(spec)
    return ProviderOnlyConfig(
        provider=spec,
        decider="local",
        stt="off",
        stt_early="off",
        live_provider="",
        grounder="",
        pointer="",
        dexter_url="",
        app_notes=False,
        log_sessions=False,
        confirmations=True,
        risk_check="mutating",
        risk_fast_path=False,
        allowed_providers=[],
        allowed_deciders=[],
        key_envs={vendor: list(KEYS[vendor])} if vendor != "fake" else {},
    )


def prepare(host, spec, environ=None):
    """Validate before changing the environment. Return the selected vendor."""
    env = os.environ if environ is None else environ
    vendor, _ = parse_spec(spec)
    if host != "127.0.0.1":
        raise ValueError("provider-only requires host 127.0.0.1")
    token = env.get(OWNER_TOKEN)
    if not token or len(token) < 32:
        raise ValueError("provider-only requires an app owner token")
    # Keep only runtime essentials and the selected provider's credential.
    # In particular discard proxy settings, URL overrides and other keys.
    keep = {
        "HOME",
        "USER",
        "LOGNAME",
        "TMPDIR",
        "TEMP",
        "TMP",
        "SYSTEMROOT",
        "SystemRoot",
        "WINDIR",
        "FREEFALL_EXIT_WITH_APP",
        OWNER_TOKEN,
    }
    keep.update(KEYS[vendor])
    for name in list(env):
        if name not in keep:
            del env[name]
    return vendor


_subprocess_guard_installed = False


def prohibit_subprocesses():
    global _subprocess_guard_installed
    if _subprocess_guard_installed:
        return

    def audit(event, args):
        if event in {"subprocess.Popen", "os.system", "os.posix_spawn", "os.exec", "os.spawn", "os.fork", "os.forkpty"}:
            raise PermissionError("process creation is disabled in provider-only mode")

    sys.addaudithook(audit)
    _subprocess_guard_installed = True
