"""One HTTPS route per app-owned brain, chosen once at process startup.

The request check runs at the transport boundary, including for each retry.
The CPython audit hook is a backstop for other Python clients. It cannot
confine native code, the operating system or apps the user opens.
"""

from __future__ import annotations

import ipaddress
import re
import socket
import sys
from contextvars import ContextVar

import httpx

_ROUTES = {
    "openai": ("api.openai.com", rb"/v1/responses"),
    "anthropic": ("api.anthropic.com", rb"/v1/messages"),
    "gemini": (
        "generativelanguage.googleapis.com",
        rb"/v1beta/models/[A-Za-z0-9][A-Za-z0-9._-]{0,127}:streamGenerateContent\?alt=sse",
    ),
    "deepseek": ("api.deepseek.com", rb"/chat/completions"),
}
_vendor: str | None = None
_in_transport = ContextVar("freefall_verified_post", default=False)


def validate(vendor: str, request: httpx.Request) -> None:
    route = _ROUTES.get(vendor)
    url = request.url
    if not (
        route
        and request.method == "POST"
        and url.scheme == "https"
        and url.raw_host == route[0].encode("ascii")
        and url.port in (None, 443)
        and not url.userinfo
        and not url.fragment
        and re.fullmatch(route[1], url.raw_path)
        and request.headers.get("host") == route[0]
        and "sni_hostname" not in request.extensions
    ):
        raise PermissionError("Request outside the selected provider API")


class _ProviderTransport(httpx.AsyncHTTPTransport):
    async def handle_async_request(self, request: httpx.Request) -> httpx.Response:
        validate(_vendor or "", request)
        token = _in_transport.set(True)
        try:
            response = await super().handle_async_request(request)
        finally:
            _in_transport.reset(token)
        if 300 <= response.status_code < 400:
            await response.aclose()
            raise PermissionError("Provider redirects are disabled")
        return response


def client_options() -> dict:
    if _vendor is None:
        return {}
    return {
        "transport": _ProviderTransport(trust_env=False, verify=True),
        "follow_redirects": False,
        "trust_env": False,
    }


def _audit(event: str, args: tuple) -> None:
    if not event.startswith("socket."):
        return
    if event == "socket.getaddrinfo":
        # asyncio resolves on a worker thread, outside the requesting task.
        host, port = args[:2]
        if host == "127.0.0.1":
            return
        # AnyIO passes the IDNA-encoded ASCII bytes to asyncio. Accept the
        # exact wire spelling too, without normalizing arbitrary input.
        if _vendor in _ROUTES and port == 443:
            expected = _ROUTES[_vendor][0]
            if host in (expected, expected.encode("ascii")):
                return
    elif event == "socket.connect":
        sock, address = args
        if (
            _in_transport.get()
            and _vendor in _ROUTES
            and sock.family in (socket.AF_INET, socket.AF_INET6)
            and sock.type == socket.SOCK_STREAM
            and address[1] == 443
        ):
            ip = ipaddress.ip_address(address[0])
            if ip.is_global and not ip.is_multicast:
                return
    elif event == "socket.bind":
        sock, address = args
        if sock.family == socket.AF_INET and address[0] == "127.0.0.1":
            return
    elif event not in {
        "socket.sendto",
        "socket.sendmsg",
        "socket.gethostbyname",
        "socket.gethostbyaddr",
        "socket.getnameinfo",
    }:
        return
    raise PermissionError("Network access outside the selected provider is disabled")


def install(vendor: str) -> None:
    global _vendor
    if _vendor is not None or vendor not in {*_ROUTES, "fake"}:
        raise ValueError("Invalid or already selected app provider")
    _vendor = vendor
    sys.addaudithook(_audit)
