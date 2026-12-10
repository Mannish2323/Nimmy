"""SSRF protection for outbound connectors, webhooks, and external MCP URLs."""

from __future__ import annotations

import ipaddress
import socket
from typing import Optional
from urllib.parse import urlparse

_BLOCKED_HOSTS = frozenset(
    {
        "localhost",
        "169.254.169.254",
        "metadata.google.internal",
        "metadata.google.com",
        "100.100.100.200",
    }
)

_BLOCKED_CIDRS = (
    ipaddress.ip_network("0.0.0.0/8"),
    ipaddress.ip_network("10.0.0.0/8"),
    ipaddress.ip_network("172.16.0.0/12"),
    ipaddress.ip_network("192.168.0.0/16"),
    ipaddress.ip_network("127.0.0.0/8"),
    ipaddress.ip_network("169.254.0.0/16"),
    ipaddress.ip_network("100.64.0.0/10"),
    ipaddress.ip_network("192.0.0.0/24"),
    ipaddress.ip_network("198.18.0.0/15"),
    ipaddress.ip_network("224.0.0.0/4"),
    ipaddress.ip_network("240.0.0.0/4"),
    ipaddress.ip_network("255.255.255.255/32"),
    ipaddress.ip_network("::/128"),
    ipaddress.ip_network("::1/128"),
    ipaddress.ip_network("64:ff9b:1::/48"),
    ipaddress.ip_network("fc00::/7"),
    ipaddress.ip_network("fe80::/10"),
    ipaddress.ip_network("ff00::/8"),
)

_PUBLIC_PROTOCOL_IPS = frozenset(
    ipaddress.ip_address(ip) for ip in ("192.0.0.9", "192.0.0.10")
)

# Private-network opt-in is deliberately narrower than "any non-public IP".
_PRIVATE_LAN_CIDRS = tuple(
    ipaddress.ip_network(network)
    for network in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "fc00::/7")
)
_METADATA_IPS = frozenset(
    ipaddress.ip_address(ip)
    for ip in ("169.254.169.254", "100.100.100.200", "fd00:ec2::254")
)


def _embedded_ipv4(addr: ipaddress.IPv6Address) -> Optional[ipaddress.IPv4Address]:
    mapped = addr.ipv4_mapped
    if mapped is not None:
        return mapped
    packed = addr.packed
    if packed[:12] == bytes.fromhex("0064ff9b0000000000000000"):
        return ipaddress.IPv4Address(packed[12:])
    if packed[:2] == b"\x20\x02":
        return ipaddress.IPv4Address(packed[2:6])
    if (
        packed[:12] == b"\x00" * 12
        and addr != ipaddress.IPv6Address("::")
        and addr != ipaddress.IPv6Address("::1")
    ):
        return ipaddress.IPv4Address(packed[12:])
    return None


def _disguised_ipv4(host: str) -> Optional[ipaddress.IPv4Address]:
    try:
        packed = socket.inet_aton(host)
    except OSError:
        return None
    addr = ipaddress.IPv4Address(packed)
    if str(addr) == host:
        return None
    return addr


def is_private_ip(ip_str: str) -> bool:
    """Return True if *ip_str* falls inside a private, loopback, or reserved range."""
    try:
        addr = ipaddress.ip_address(ip_str)
    except ValueError:
        return False
    if isinstance(addr, ipaddress.IPv6Address):
        embedded = _embedded_ipv4(addr)
        if embedded is not None:
            addr = embedded
    if addr in _PUBLIC_PROTOCOL_IPS:
        return False
    return (
        not addr.is_global
        or addr.is_multicast
        or addr.is_reserved
        or (isinstance(addr, ipaddress.IPv6Address) and addr.is_site_local)
        or any(addr in net for net in _BLOCKED_CIDRS)
    )


def _blocked_destination(ip_str: str, *, allow_private: bool) -> bool:
    """Always deny sensitive destinations, including embedded IPv4 forms."""
    try:
        addr = ipaddress.ip_address(ip_str)
    except ValueError:
        return True
    if isinstance(addr, ipaddress.IPv6Address):
        addr = _embedded_ipv4(addr) or addr
    if addr in _METADATA_IPS:
        return True
    if allow_private and any(addr in network for network in _PRIVATE_LAN_CIDRS):
        return False
    return is_private_ip(str(addr))


def check_ssrf(url: str, *, allow_private: bool = False) -> Optional[str]:
    """Validate an HTTP(S) destination; private opt-in never permits metadata.

    This validates all DNS answers at check time. Callers still need network
    egress enforcement or a pinned transport to defend against DNS rebinding
    between this check and the HTTP client's subsequent connection lookup.
    """
    if any(ord(char) <= 32 or ord(char) == 127 for char in url) or "\\" in url:
        return "Invalid characters in URL"
    try:
        parsed = urlparse(url)
        hostname = (parsed.hostname or "").lower().rstrip(".")
        _ = parsed.port  # Reject malformed/out-of-range ports before the client.
    except ValueError:
        return "Malformed URL"
    if parsed.scheme.lower() not in ("http", "https"):
        return "Only HTTP(S) URLs are allowed"

    if not hostname:
        return "No hostname in URL"
    if parsed.username is not None or parsed.password is not None or "%" in hostname:
        return "URL credentials and encoded/scoped hostnames are not allowed"
    if hostname in _BLOCKED_HOSTS or hostname.endswith(".localhost"):
        return "Blocked host"

    try:
        literal = ipaddress.ip_address(hostname)
    except ValueError:
        literal = None

    if literal is not None:
        if _blocked_destination(str(literal), allow_private=allow_private):
            return "URL destination is not permitted"
        return None

    disguised = _disguised_ipv4(hostname)
    if disguised is not None:
        if _blocked_destination(str(disguised), allow_private=allow_private):
            return "URL destination is not permitted"
        return None

    try:
        resolved = socket.getaddrinfo(hostname, None, socket.AF_UNSPEC, socket.SOCK_STREAM)
    except (OSError, UnicodeError):
        return "Could not resolve host (blocked, fail-closed)"

    if not resolved:
        return "Host returned no addresses (blocked, fail-closed)"

    for _family, _stype, _proto, _canonname, sockaddr in resolved:
        ip = sockaddr[0]
        if _blocked_destination(ip, allow_private=allow_private):
            return "URL destination is not permitted"

    return None
