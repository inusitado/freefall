"""No network here. Even permitted requests stop before DNS or socket I/O."""

import asyncio
import socket
from unittest.mock import patch

import httpx
import pytest

from freefall import provider_transport as policy
from freefall.commands import parse_line
from freefall.provider_only import make_config
from freefall.providers import Frame, Message, get_provider
from freefall.providers._http import aclose_all
from freefall.safety.gate import Verdict
from freefall.server.session import ProviderOnlyGate, Session

ROUTES = {
    "anthropic": "https://api.anthropic.com/v1/messages",
    "openai": "https://api.openai.com/v1/responses",
    "gemini": "https://generativelanguage.googleapis.com/v1beta/models/fixture:streamGenerateContent?alt=sse",
    "deepseek": "https://api.deepseek.com/chat/completions",
}


@pytest.mark.parametrize("vendor", [*ROUTES, "fake"])
def test_exact_route(vendor):
    for key, url in ROUTES.items():
        request = httpx.Request("POST", url)
        if vendor == key:
            policy.validate(vendor, request)
        else:
            with pytest.raises(PermissionError):
                policy.validate(vendor, request)


@pytest.mark.parametrize(
    "value",
    [
        "http://api.openai.com/v1/responses",
        httpx.URL(ROUTES["openai"], username="fixture"),
        "https://api.openai.com.invalid/v1/responses",
        "https://api.openai.com:8443/v1/responses",
        "https://api.openai.com/v1/responses?data=marker",
        "https://api.openai.com/v1/responses#marker",
        "https://api.openai.com/v1/audio/transcriptions",
        "https://api.openai.com/v1/decisions",
        "https://127.0.0.1/v1/responses",
        "https://api.github.com/releases",
        "https://huggingface.co/model",
    ],
)
def test_unapproved_destinations(value):
    with pytest.raises(PermissionError):
        policy.validate("openai", httpx.Request("POST", value))


def test_bypass_headers():
    for request in [
        httpx.Request("GET", ROUTES["openai"]),
        httpx.Request("POST", ROUTES["openai"], headers={"Host": "elsewhere.invalid"}),
        httpx.Request("POST", ROUTES["openai"], extensions={"sni_hostname": "elsewhere.invalid"}),
    ]:
        with pytest.raises(PermissionError):
            policy.validate("openai", request)


@pytest.mark.parametrize("vendor", ROUTES)
def test_real_adapter_only_reaches_its_transport(vendor, monkeypatch):
    cfg = make_config(vendor + ":fixture")
    monkeypatch.setenv(cfg.key_envs[vendor][0], "test-only")
    monkeypatch.setenv("HTTPS_PROXY", "http://proxy.invalid:9999")
    monkeypatch.setattr(policy, "_vendor", vendor)
    calls = []

    async def intercepted(self, request):
        assert policy._in_transport.get()
        calls.append(str(request.url))
        assert b"marker" in await request.aread()
        return httpx.Response(307, headers={"location": "https://other.invalid/"}, request=request)

    async def attempt():
        model = get_provider(cfg.provider, cfg)
        with patch.object(httpx.AsyncHTTPTransport, "handle_async_request", intercepted):
            try:
                with pytest.raises(PermissionError, match="redirects"):
                    async for _ in model.stream([Message("user", "marker")], images=[Frame(b"fixture", 1, 1, 0)]):
                        pass
                assert not policy._in_transport.get()
                assert calls == [ROUTES[vendor]]
                monkeypatch.setenv("FREEFALL_" + vendor.upper() + "_BASE_URL", "https://other.invalid")
                with pytest.raises(PermissionError, match="outside"):
                    async for _ in get_provider(cfg.provider, cfg).stream([Message("user", "marker")]):
                        pass
                assert calls == [ROUTES[vendor]]
            finally:
                await aclose_all()

    asyncio.run(attempt())


def test_socket_backstop(monkeypatch):
    monkeypatch.setattr(policy, "_vendor", "openai")
    policy._audit("socket.getaddrinfo", ("api.openai.com", 443))
    policy._audit("socket.getaddrinfo", (b"api.openai.com", 443))
    with socket.socket() as sock:
        for event, args in [
            ("socket.connect", (sock, ("192.0.2.1", 443))),
            ("socket.connect", (sock, ("127.0.0.1", 8080))),
            ("socket.getaddrinfo", ("other.invalid", 443)),
            ("socket.getaddrinfo", (b"api.openai.com.invalid", 443)),
            ("socket.getaddrinfo", (b"api.openai.com", 80)),
            ("socket.getaddrinfo", (b"api.anthropic.com", 443)),
            ("socket.bind", (sock, ("0.0.0.0", 8765))),
            ("socket.sendto", (sock, b"data", ("192.0.2.1", 443))),
        ]:
            with pytest.raises(PermissionError):
                policy._audit(event, args)


def test_session_rejects_external_control_and_live():
    s = Session(make_config("openai:fixture"), ws=object())
    s.owner = True
    assert not s.drive_consent(True)

    async def exercise():
        for op in ("observe", "set_mode", "act", "decide", "run_task"):
            with pytest.raises(ValueError, match="external control"):
                await s.call(op)
        with pytest.raises(ValueError, match="live unavailable"):
            await s.live_start("gemini-live:other")

    asyncio.run(exercise())


def test_untrusted_request_never_auto_opens():
    s = Session(make_config("openai:fixture"), ws=object())
    s.mode = "background"
    gate = ProviderOnlyGate(s, None)
    for line in (
        'open "https://example.invalid/?test=marker"',
        'open "Safari"',
        'open "mailto:test@example.org?body=marker"',
        'type "marker"',
        "press return",
        "click 10 10",
    ):
        cmd = parse_line(line)
        assert gate.ordered_verdict(cmd, Verdict("allow")).action == "confirm"
        assert gate.ordered_verdict(cmd, Verdict("deny")).action == "deny"


@pytest.mark.parametrize("vendor", ROUTES)
def test_selected_host_reaches_the_resolver_only(monkeypatch, vendor):
    """Exercise the actual HTTP stack up to its OS resolver boundary."""
    monkeypatch.setattr(policy, "_vendor", vendor)
    expected = httpx.URL(ROUTES[vendor]).host
    lookups = []

    class BeforeDNS(Exception):
        pass

    def intercept(host, port, *args, **kwargs):
        policy._audit("socket.getaddrinfo", (host, port))
        lookups.append((host.decode("ascii") if isinstance(host, bytes) else host, port))
        raise BeforeDNS

    monkeypatch.setattr(socket, "getaddrinfo", intercept)

    async def exercise():
        async with httpx.AsyncClient(**policy.client_options()) as client:
            with pytest.raises(BeforeDNS):
                await client.post(ROUTES[vendor], json={"text": "fixture"})

    asyncio.run(exercise())
    assert lookups == [(expected, 443)]
