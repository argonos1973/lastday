#!/usr/bin/env python3
"""Cheap static validation of the orchestrator and support scripts."""
import ast, json, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
orch = root / "orchestrator" / "cloud_orchestrator.py"
ast.parse(orch.read_text())
assert "SELKIES_DESKTOP=false|locked" in orch.read_text()
assert "SELKIES_SUBFOLDER=/s/{sid}" in orch.read_text()
assert "--cap-drop" in orch.read_text() and "no-new-privileges" in orch.read_text()
for name in ("autostart", "launch-lastday.sh"):
    p = root / "config" / "session" / name
    assert p.exists() and p.stat().st_mode & 0o111, name
text = (root / "CLOUD_GAMING.md").read_text()
for phrase in ("WebSocket", "SELKIES_SUBFOLDER", "No hay NVIDIA", "prueba local"):
    assert phrase in text, phrase
assert "accept-encoding" in orch.read_text() and "content-encoding" in orch.read_text(), "proxy must not double-compress browser responses"
assert '("authorization", "cookie", "accept-encoding")' in orch.read_text(), "proxy must preserve the same-origin Host"
assert "SELKIES_CONGESTION_CONTROL=true" in orch.read_text(), "two cloud sessions need adaptive video bitrate"
assert "min_bitrate" in orch.read_text() and "{profile['bitrate']}-{profile['bitrate']}" not in orch.read_text(), "video bitrate must stay a range, not a fixed target"
assert "dev-tls.crt" in (root / "bin" / "ensure_dev_tls.sh").read_text()
assert 'PLAYER_COOKIE = "ldc_player"' in orch.read_text(), "player identity cookie binds the character across sessions"
assert "players.json" in orch.read_text() and "client_id.txt" in orch.read_text(), "orchestrator must inject client_id.txt per player"
assert '"/p/{token}"' in orch.read_text() and "player_link" in orch.read_text(), "signed player link must carry identity across browsers"
assert '"identity_bound": identity_bound' in orch.read_text(), "status must tell the landing page whether this browser is bound to a survivor"
app = (root / "web" / "assets" / "app.js").read_text()
assert "LD_SERVER_URL" in orch.read_text() and "LD_CLOUD_SERVER_URL" in orch.read_text(), "sessions need the configurable game-server URL override for LAN direct play"
assert '"lan_url"' in orch.read_text() and "LAN_URL" in orch.read_text(), "status must advertise the optional local HTTPS access"
assert "probeLan" in app and "lan-banner" in app, "landing must probe and offer the direct local access when reachable"
assert "no-cors" in app, "the LAN probe only tests reachability; it must not depend on CORS"
assert 'def cfg(key, env_name, default="")' in orch.read_text(), "machine-specific local-config.json keys must win over the generic unit environment"
assert 'cfg("max_sessions", "LD_CLOUD_MAX_SESSIONS"' in orch.read_text() and 'cfg("cpuset", "LD_CLOUD_CPUSET")' in orch.read_text(), "session slots and container resources must be configurable without editing systemd"
assert "account-form" in (root / "web" / "index.html").read_text(), "account login is required"
assert "accountRequired" in app and "account-register" not in app, "the browser uses one account per player"
assert 'ACCOUNT_COOKIE = "ldc_account"' in orch.read_text(), "durable account authentication"
assert 'CONTROL_COOKIE = "ldc_control"' in orch.read_text(), "exclusive session controller"
assert "SELKIES_ENABLE_SHARING=false" in orch.read_text(), "only one browser can control one game"
assert '"/api/account/login"' in orch.read_text() and '"/api/account/register"' in orch.read_text()
assert "new_survivor_confirmation_required" not in orch.read_text(), "old guest admission was removed"
assert '"lento"' in orch.read_text() and '"min_bitrate": 800' in orch.read_text(), "slow links need a 480p profile with a low adaptive bitrate floor"
assert 'value="lento"' in (root / "web" / "index.html").read_text(), "players must be able to choose the slow-connection profile"
assert "adaptResolution" in app and "changeHeight" in app and "setManualResolution" in app, "auto mode must adjust stream resolution without replacing the session"
turn = (root / "orchestrator" / "turn_relay.py").read_text()
assert "SELKIES_ENABLE_DUAL_MODE=true" in turn and "SELKIES_WEBRTC_ICE_LITE=false" in turn, "optional TURN must keep websocket fallback"
assert "User-Agent" in turn and "turn_key_file" in orch.read_text(), "Cloudflare TURN needs a browser-like UA and remains disabled without a key file"
assert "SELKIES_ENCODER={cfg('encoder'" in orch.read_text() and "'av1enc'" in orch.read_text(), "hardware AV1 leads the codec offer with a local-config rollback hatch"
assert "SELKIES_ENABLE_WEBRTC_STATISTICS=true|locked" in orch.read_text(), "sessions must opt browsers into sending RTCStatsReport"
perf = (root / "orchestrator" / "session_performance.py").read_text()
assert "webrtc_summary" in perf and "webrtc_codec" in perf and "webrtc_packet_loss_percent" in perf, "the teardown archive must distill the client WebRTC statistics"
assert "webrtc_statistics_info{" in perf, "the WebRTC statistics live in the info metric labels"
for file in root.rglob("*"):
    if file.is_file() and file.suffix in (".py", ".js", ".html", ".css", ".md", ".cjs", ".sh", ".yml"):
        for line in file.read_text(errors="ignore").splitlines():
            assert not line.startswith(("<<<<<<<", ">>>>>>>")), f"merge conflict marker left in {file}"
print("orchestrator static checks: ok")
