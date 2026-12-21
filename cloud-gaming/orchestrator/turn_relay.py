"""Prepare per-session TURN credentials and separate public and LAN ICE paths."""
import json
import re
from http.client import HTTPException
from ipaddress import ip_address, IPv4Address, IPv4Network, IPv6Network
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, urlopen


def public_network(value):
    try:
        address = ip_address(value)
    except ValueError:
        return None  # Also excludes mDNS names.
    if address.version == 6 and address.ipv4_mapped:
        address = address.ipv4_mapped
    if not address.is_global or address.is_multicast:
        return None
    # Two LAN devices can have distinct global IPv6 addresses on the same link.
    return address if address.version == 4 else IPv6Network((address, 64), strict=False)


def server_public_network():
    """Sample the host's egress once in the container startup worker, without credentials."""
    request = Request("https://rtc.live.cloudflare.com/cdn-cgi/trace", headers={"User-Agent": "Mozilla/5.0"})
    try:
        with urlopen(request, timeout=1) as response:
            for line in response.read(2048).decode("ascii").splitlines():
                if line.startswith("ip="):
                    return public_network(line[3:])
    except (OSError, ValueError, HTTPException):
        pass
    return None


def requires_relay(viewer, server):
    network = public_network(viewer)
    return not server or not network or network.version != server.version or network == server


def _candidate(line, relay_only):
    fields = line.split() if isinstance(line, str) else []
    if len(fields) < 8 or fields[6] != "typ" or not public_network(fields[4]):
        return None
    if relay_only and fields[7] != "relay":
        return None
    # A relay or STUN candidate can still disclose the private base address.
    for i in range(8, len(fields) - 1, 2):
        if fields[i] == "raddr":
            fields[i + 1] = "::" if ":" in fields[i + 1] else "0.0.0.0"
        elif fields[i] == "rport":
            fields[i + 1] = "0"
    return " ".join(fields)


def public_signal(message, *, relay_only=False):
    """Strip LAN candidates in both directions, in SDP and in subsequent trickle ICE."""
    peer, _, payload = message.partition(" ")
    if not payload.lstrip().startswith("{"):
        return message
    try:
        data = json.loads(payload)
    except ValueError:
        return message
    if not isinstance(data, dict):
        return message
    ice, desc = data.get("ice"), data.get("sdp")
    if isinstance(ice, dict) and ice.get("candidate"):
        candidate = _candidate(ice["candidate"], relay_only)
        if not candidate:
            return None
        ice["candidate"] = candidate
    elif isinstance(desc, dict) and isinstance(desc.get("sdp"), str):
        lines = []
        for line in desc["sdp"].splitlines():
            if line.startswith("a=candidate:"):
                line = _candidate(line, relay_only)
                if not line:
                    continue
            elif line.startswith("a=remote-candidates:"):
                continue
            elif line.startswith(("c=IN ", "a=rtcp:", "o=")):
                # The default connection line can repeat a removed host.
                line = re.sub(r"IN IP4 \S+$", "IN IP4 0.0.0.0", line)
                line = re.sub(r"IN IP6 \S+$", "IN IP6 ::", line)
            lines.append(line)
        desc["sdp"] = "\r\n".join(lines) + "\r\n"
    else:
        return message
    return peer + " " + json.dumps(data, separators=(",", ":"))


def lan_address(lan_url):
    """Only an explicit private HTTPS origin can opt out of public ICE filtering."""
    try:
        origin = urlsplit(lan_url)
        if (origin.scheme != "https" or origin.username is not None or origin.port == 0
                or origin.netloc.endswith(":") or origin.path not in ("", "/") or origin.query or origin.fragment):
            return None
        address = IPv4Address(origin.hostname or "")
    except ValueError:
        return None
    networks = ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
    return address if any(address in IPv4Network(network) for network in networks) else None


def _lan_ice_args(lan_url, port):
    """Map the same UDP socket that Selkies advertises, never Docker's bridge."""
    address = lan_address(lan_url)
    if not address or not 1024 <= port <= 65535:
        return []
    return ["-p", f"{address}:{port}:{port}/udp",
            "-e", f"SELKIES_WEBRTC_PUBLIC_IP={address}",
            "-e", f"SELKIES_WEBRTC_UDP_MUX_PORT={port}"]


def transport_args(key_file, home, lan_url="", port=0):
    websocket = ["-e", "SELKIES_MODE=websockets", "-e", "SELKIES_ENABLE_DUAL_MODE=false"]
    if not key_file:
        return websocket
    try:
        key = json.loads(Path(key_file).read_text())
        uid = key["uid"]
        if not re.fullmatch("[a-zA-Z0-9-]{1,64}", uid):
            raise ValueError("invalid key id")
        req = Request(f"https://rtc.live.cloudflare.com/v1/turn/keys/{uid}/credentials/generate-ice-servers",
                      data=b'{"ttl":43200}', headers={"Authorization": "Bearer " + key["secret"],
                                                      "Content-Type": "application/json",
                                                      # rtc.live.cloudflare.com rejects urllib's default UA with error 1010.
                                                      "User-Agent": "Mozilla/5.0"})
        with urlopen(req, timeout=4) as response:
            servers = json.load(response)["iceServers"]
        if isinstance(servers, dict):
            servers = [servers]
        if not any(s.get("username") and s.get("credential") and
                   any(u.startswith("turn:") and "transport=udp" in u for u in
                       (s["urls"] if isinstance(s["urls"], list) else [s["urls"]]))
                   for s in servers):
            raise ValueError("no authenticated UDP relay")
        # The session home is created on the host before its container starts.
        path = home / ".config" / "turn-ice.json"
        with path.open("x") as out:
            path.chmod(0o600)
            json.dump({"iceServers": servers}, out)
    except (OSError, ValueError, KeyError, TypeError, AttributeError, HTTPException):
        print("[lastday-cloud] TURN unavailable; starting with WebSocket", flush=True)
        return websocket
    return ["-e", "SELKIES_MODE=webrtc", "-e", "SELKIES_ENABLE_DUAL_MODE=true",
            "-e", "SELKIES_WEBRTC_ICE_LITE=false",
            "-e", "SELKIES_RTC_CONFIG_JSON=/home/ubuntu/.config/turn-ice.json",
            *_lan_ice_args(lan_url, port)]
