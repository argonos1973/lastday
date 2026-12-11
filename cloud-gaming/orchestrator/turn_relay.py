"""Prepare per-session ICE configuration without exposing the TURN key to Docker."""
import json
import re
from ipaddress import IPv4Address, IPv4Network
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, urlopen


def _lan_ice_args(lan_url, port):
    """Expose one ICE UDP socket on the configured private LAN address.

    Docker's bridge address is unreachable from LAN browsers. The mapped
    socket and advertised host candidate must have the same address/port;
    STUN and TURN candidates remain available for browsers outside the LAN.
    HTTP continues to use its separate loopback-only TCP publication.
    """
    try:
        address = IPv4Address(urlsplit(lan_url).hostname or "")
    except ValueError:
        return []
    networks = ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
    if not any(address in IPv4Network(network) for network in networks) or not 1024 <= port <= 65535:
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
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        print("[lastday-cloud] TURN unavailable; starting with WebSocket", flush=True)
        return websocket
    return ["-e", "SELKIES_MODE=webrtc", "-e", "SELKIES_ENABLE_DUAL_MODE=true",
            "-e", "SELKIES_WEBRTC_ICE_LITE=false",
            "-e", "SELKIES_RTC_CONFIG_JSON=/home/ubuntu/.config/turn-ice.json",
            *_lan_ice_args(lan_url, port)]
