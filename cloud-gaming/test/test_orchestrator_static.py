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
assert "identityWarningTitle" in app and "new-survivor" in app, "unbound browsers must confirm before creating a new survivor"
assert "new_survivor_confirmation_required" in orch.read_text(), "admission must reject silently minted survivor identities"
assert "LD_SERVER_URL" in orch.read_text() and "LD_CLOUD_SERVER_URL" in orch.read_text(), "sessions need the configurable game-server URL override for LAN direct play"
assert '"lan_url"' in orch.read_text() and "LAN_URL" in orch.read_text(), "status must advertise the optional local HTTPS access"
assert "probeLan" in app and "lan-banner" in app, "landing must probe and offer the direct local access when reachable"
assert "no-cors" in app, "the LAN probe only tests reachability; it must not depend on CORS"
assert 'def cfg(key, env_name, default="")' in orch.read_text(), "machine-specific local-config.json keys must win over the generic unit environment"
assert 'cfg("max_sessions", "LD_CLOUD_MAX_SESSIONS"' in orch.read_text() and 'cfg("cpuset", "LD_CLOUD_CPUSET")' in orch.read_text(), "session slots and container resources must be configurable without editing systemd"
print("orchestrator static checks: ok")
