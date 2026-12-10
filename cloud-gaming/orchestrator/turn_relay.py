"""Prepare per-session ICE configuration without exposing the TURN key to Docker."""
import json
import re
from pathlib import Path
from urllib.request import Request, urlopen


def transport_args(key_file, home):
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
            "-e", "SELKIES_RTC_CONFIG_JSON=/home/ubuntu/.config/turn-ice.json"]
