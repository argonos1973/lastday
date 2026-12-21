#!/usr/bin/env python3
"""Last Day Cloud session orchestrator.

Small control plane for one Linux host. It intentionally uses the Docker CLI instead of
embedding Docker credentials in a long-lived Python client. Streaming containers are
bound to loopback and are reachable only through this process.
"""
from aiohttp import web, ClientError, ClientSession, WSMsgType, WSServerHandshakeError
import asyncio, base64, hashlib, hmac, json, os, secrets, shutil, signal, ssl, subprocess, time
from pathlib import Path
from render_cache import USERDATA, render_key, seed_render_cache
from session_performance import archive as archive_performance
from account_identity import AccountStore, AccountError, SESSION_LIFETIME
from turn_relay import lan_address, public_signal, requires_relay, server_public_network, transport_args

def env(name, default):
    return os.environ.get(name, default)

def envint(name, default):
    try: return int(env(name, default))
    except (TypeError, ValueError): return default

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "web"
SUPPORT = ROOT / "config" / "session"
STATE = Path(env("LD_CLOUD_STATE_DIR", str(Path.home() / "lastday-cloud" / "state")))
GAME_DIR = Path(env("LD_CLOUD_GAME_DIR", str(Path.home() / "lastday-cloud" / "game")))
IMAGE = env("LD_CLOUD_SESSION_IMAGE", "ghcr.io/selkies-project/selkies/base:main-ubuntu26.04")
BIND = env("LD_CLOUD_BIND", "0.0.0.0")
PORT = envint("LD_CLOUD_PORT", 8095)
TLS_PORT = envint("LD_CLOUD_TLS_PORT", 8443)
TLS_CERT = env("LD_CLOUD_TLS_CERT", str(Path.home() / "lastday-cloud" / "secrets" / "dev-tls.crt"))
TLS_KEY = env("LD_CLOUD_TLS_KEY", str(Path.home() / "lastday-cloud" / "secrets" / "dev-tls.key"))
PORT_BASE = envint("LD_CLOUD_PORT_BASE", 18100)
PORT_END = envint("LD_CLOUD_PORT_END", 18119)
WS_HEARTBEAT_SECONDS = 20
IDLE_SECONDS = envint("LD_CLOUD_IDLE_SECONDS", 3600)
RENDER_IDLE_SECONDS = max(0, envint("LD_CLOUD_RENDER_IDLE_SECONDS", 10))
PUBLIC_ACCESS = env("LD_CLOUD_PUBLIC_ACCESS", "true").lower() == "true"
# Configuración local persistente en STATE/local-config.json (no vive en el
# árbol de la app, sobrevive a los despliegues y no exige editar systemd).
# Es la configuración operativa específica de esta máquina: las claves que
# define ganan al entorno genérico de la unidad systemd, de modo que ajustes
# como el número de plazas o el cpuset no dependen de editar la unidad con
# root. El entorno se aplica solo para las claves que el archivo no define.
def load_local_config():
    try:
        data = json.loads((STATE / "local-config.json").read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}

LOCAL_CONFIG = load_local_config()

def cfg(key, env_name, default=""):
    if key in LOCAL_CONFIG:
        return str(LOCAL_CONFIG[key])
    return env(env_name, default)

# URL del servidor de juego que reciben las sesiones (LD_SERVER_URL dentro del
# contenedor). En la misma LAN que el servidor dedicado evita el rodeo por el
# túnel: ws://192.168.x.y:8081. Vacío = el cliente usa el wss público.
GAME_SERVER_URL = cfg("server_url", "LD_CLOUD_SERVER_URL")
# URL local HTTPS del propio orquestador, anunciada en /api/status para que la
# portada ofrezca acceso directo sin Cloudflare a quien esté en la misma red.
LAN_URL = cfg("lan_url", "LD_CLOUD_LAN_URL").rstrip("/")
if not lan_address(LAN_URL):
    LAN_URL = ""
MAX_SESSIONS = int(cfg("max_sessions", "LD_CLOUD_MAX_SESSIONS", "2"))
SHARE_GPU = cfg("share_gpu", "LD_CLOUD_SHARE_GPU", "true").lower() in ("true", "1")
ADMIN_PW_FILE = env("LD_CLOUD_ADMIN_PASSWORD_FILE", str(Path.home() / "lastday-cloud" / "secrets" / "admin-password"))
COOKIE = "ldc_session"
PLAYER_COOKIE = "ldc_player"
ACCOUNT_COOKIE = "ldc_account"
CONTROL_COOKIE = "ldc_control"
ACCOUNTS = None
AUTH_THROTTLE = {}
PLAYER_COOKIE_MAX_AGE = 400 * 24 * 3600
PLAYERS_FILE = STATE / "players.json"
PROFILES = {
    "lento":   {"w": 854, "h": 480, "fps": 30, "bitrate": 4500, "min_bitrate": 800},
    "minimo":  {"w": 1280, "h": 720, "fps": 30, "bitrate": 8000, "min_bitrate": 1200},
    "bajo":    {"w": 1280, "h": 720, "fps": 30, "bitrate": 12000, "min_bitrate": 1500},
    "medio":   {"w": 1600, "h": 900, "fps": 30, "bitrate": 16000, "min_bitrate": 2000},
    "alto":    {"w": 1920, "h": 1080, "fps": 30, "bitrate": 20000, "min_bitrate": 2500},
    "maximo":  {"w": 1920, "h": 1080, "fps": 60, "bitrate": 25000, "min_bitrate": 3000},
}
if cfg("experimental_profiles", "LD_CLOUD_EXPERIMENTAL_PROFILES").lower() in ("1", "true"):
    # Keep resolution, renderer and bitrate identical to bajo for an FPS A/B.
    for fps in (45, 60):
        PROFILES[f"fluido{fps}"] = {**PROFILES["bajo"], "fps": fps}
SESSIONS = {}
QUEUE = {}  # One pending request per player, in arrival order.
SECRET_FILE = STATE / "cookie-secret"
ACCOUNTS_FILE = STATE / "accounts.sqlite3"
SECRET = b""

def sh(args, timeout=15):
    return subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)

def docker(args, timeout=20):
    return sh(["docker", *args], timeout)

def now():
    return time.time()

def sign(value):
    return hmac.new(SECRET, value.encode(), hashlib.sha256).hexdigest()

def make_cookie(sid):
    exp = int(now() + 12 * 3600)
    raw = f"{sid}.{exp}.{SESSIONS[sid]['token']}"
    return f"{raw}.{sign(raw)}"

def cookie_session(request, expected_sid=None):
    # A browser's old session cookie is never sufficient to control a game;
    # every stream requires the account AND current exclusive controller lease.
    return verified_session(request, expected_sid)
    
def load_players():
    try: return json.loads(PLAYERS_FILE.read_text())
    except Exception: return {}

def save_players(players):
    tmp = PLAYERS_FILE.with_name(PLAYERS_FILE.name + ".tmp")
    tmp.write_text(json.dumps(players))
    tmp.replace(PLAYERS_FILE)

def make_player_cookie(pid):
    return f"{pid}.{sign('player:' + pid)}"

def player_token_pid(raw):
    pid, _, mac = raw.partition(".")
    if not pid or not mac or len(pid) > 64 or not hmac.compare_digest(mac, sign("player:" + pid)):
        return None
    return pid

def cookie_player(request):
    return player_token_pid(request.cookies.get(PLAYER_COOKIE, ""))

def secure_request(request):
    # Reverse proxies terminate public TLS at the edge; local TLS is also used.
    return request.secure or (request.remote in ("127.0.0.1", "::1") and
            request.headers.get("X-Forwarded-Proto", "").split(",")[0].strip() == "https")

def check_origin(request):
    origin = request.headers.get("Origin", "")
    if origin:
        from urllib.parse import urlsplit
        try:
            parsed = urlsplit(origin)
            if parsed.netloc.lower() != request.host.lower() or parsed.scheme not in ("https", "http"):
                raise web.HTTPForbidden(text="cross-origin request")
        except ValueError:
            raise web.HTTPForbidden(text="invalid origin")
    # Cloudflare Tunnel forwards requests from loopback after HTTPS termination.
    # Refuse public credentials on plain HTTP outside loopback, including LAN.
    if not secure_request(request) and request.remote not in ("127.0.0.1", "::1"):
        raise web.HTTPForbidden(text="account operations require HTTPS")

def set_player_cookie(response, pid, request=None):
    response.set_cookie(PLAYER_COOKIE, make_player_cookie(pid), max_age=PLAYER_COOKIE_MAX_AGE,
                        httponly=True, samesite="Lax", secure=secure_request(request) if request else False)

def authenticated_account(request):
    return ACCOUNTS.authenticated(request.cookies.get(ACCOUNT_COOKIE, "")) if ACCOUNTS is not None else None

def set_account_cookie(response, token, request):
    response.set_cookie(ACCOUNT_COOKIE, token, max_age=SESSION_LIFETIME,
                        httponly=True, samesite="Lax", secure=secure_request(request))

def set_control_cookie(response, token, request):
    response.set_cookie(CONTROL_COOKIE, token, max_age=12 * 3600,
                        httponly=True, samesite="Lax", secure=secure_request(request))

def control_digest(token):
    return hashlib.sha256(token.encode("ascii")).hexdigest()

def verified_session(request, sid=None):
    account = authenticated_account(request)
    if not account:
        return None
    sess = SESSIONS.get(sid) if sid is not None else None
    if sess is None and sid is None:
        sess = next((s for s in SESSIONS.values()
                     if s.get("player_id") == account["player_id"] and s["state"] in ("starting", "running", "creating")), None)
    if sess is None or sess.get("player_id") != account["player_id"]:
        return None
    token = request.cookies.get(CONTROL_COOKIE, "")
    if not token or not hmac.compare_digest(control_digest(token), sess.get("controller_hash", "")):
        return None
    return sess

async def revoke_stream_control(sess):
    sockets = list(sess.get("streams", ()))
    for ws in sockets:
        if not ws.closed:
            await ws.close(code=1008, message=b"control transferred")


# client_id is the game's own character token (user://client_id.txt inside the
# session home). The cloud home is ephemeral, so the id is bound to the
# long-lived ldc_player cookie here — the character follows the browser, like
# the on-disk file does for the local client.
def player_client_id(pid):
    players = load_players()
    cid = str(players.get(pid, {}).get("client_id", ""))
    if not cid:
        cid = f"{secrets.randbelow(2**31)}_{int(now() * 1000) % 100000}"
        players.setdefault(pid, {})["client_id"] = cid
        save_players(players)
    return cid

def live_player_session(pid):
    return next((s for s in SESSIONS.values()
                 if s.get("player_id") == pid and s["state"] in ("creating", "starting", "running")), None)

def json_response(data, status=200):
    return web.json_response(data, status=status)

def public_session(s):
    profile = PROFILES[s["profile"]]
    return {"id": s["id"], "state": s["state"], "profile": s["profile"], "created": s["created"],
            "width": profile["w"], "height": profile["h"], "fps": profile["fps"],
            "shared_gpu": s.get("shared_gpu", False),
            "transport_offer": s.get("transport_offer"),
            "age_seconds": max(0, int(now() - s["created"])), "last_activity": s["last_activity"],
            "port": s["port"], "container": s["container"], "control_url": f"/api/session/{s['id']}",
            "player_id": s.get("player_id", "")}

def check_config():
    global ACCOUNTS
    if not (GAME_DIR / "LastDay.x86_64").exists():
        raise RuntimeError(f"missing game executable: {GAME_DIR / 'LastDay.x86_64'}")
    if shutil.which("docker") is None:
        raise RuntimeError("docker CLI is not installed")
    STATE.mkdir(parents=True, exist_ok=True)
    (STATE / "homes").mkdir(parents=True, exist_ok=True)
    if not SECRET_FILE.exists():
        SECRET_FILE.write_text(secrets.token_hex(32))
        SECRET_FILE.chmod(0o600)
    global SECRET
    SECRET = SECRET_FILE.read_bytes().strip()
    ACCOUNTS = AccountStore(ACCOUNTS_FILE)

def free_port():
    used = {s["port"] for s in SESSIONS.values() if s["state"] not in ("ended", "error")}
    for port in range(PORT_BASE, PORT_END + 1):
        if port not in used: return port
    return None

def inspect_container(name):
    try: p = docker(["inspect", name, "--format", "{{json .State}}"], 8)
    except (OSError, subprocess.SubprocessError): return None
    if p.returncode: return {} if "no such" in p.stderr.lower() else None
    try: return json.loads(p.stdout)
    except json.JSONDecodeError: return None

async def sync_states():
    for s in list(SESSIONS.values()):
        state = s["state"]
        if state not in ("starting", "running", "exited", "missing"):
            continue
        st = await asyncio.to_thread(inspect_container, s["container"])
        if s["state"] != state or st is None:
            continue
        if not st:
            s["state"] = "missing"
        elif st.get("Running"):
            s["state"] = "running" if st.get("Health", {}).get("Status") == "healthy" or s.get("stream_ready") else "starting"
        else:
            s["state"] = "exited"
            s["exit_code"] = st.get("ExitCode")
    update_gpu_share()

def create_container(sess):
    sid = sess["id"]
    profile = PROFILES[sess["profile"]]
    home = STATE / "homes" / sid
    openbox = home / ".config" / "openbox"
    openbox.mkdir(parents=True, exist_ok=True)
    shutil.copy2(SUPPORT / "autostart", openbox / "autostart")
    # The host service and the image both use uid/gid 1000 on this deployment;
    # the directories created above therefore already belong to the session user.
    cid = str(sess.get("client_id", ""))
    client_profile = env("LD_CLOUD_CLIENT_PROFILE", "1")
    gdir = home / USERDATA
    if cid or client_profile == "1":
        gdir.mkdir(parents=True, exist_ok=True)
    if cid:
        (gdir / "client_id.txt").write_text(cid)
    if client_profile == "1":
        # Godot release buffers even godot.log. The archive is read before
        # exit, so opt in at boot via project.godot's user override.
        try:
            with (gdir / "audio_device_override.cfg").open("x") as override:
                override.write("[application]\nrun/flush_stdout_on_print=true\n")
        except FileExistsError:
            pass  # Never replace an existing audio recovery preference.
    cache = cfg("render_cache", "LD_CLOUD_RENDER_CACHE")
    if cache:
        # This worker runs before the container exists. Only a trusted
        # offline bundle can seed a slot, never a previous player's home.
        sess["render_cache_hit"] = False
        try:
            source = Path(cache).resolve()
            if not source.is_relative_to((STATE / "homes").resolve()) and source.is_file():
                image = docker(["image", "inspect", "-f", "{{.Id}}", IMAGE], 4)
                if not image.returncode:
                    key = render_key(GAME_DIR, image.stdout.strip())
                    sess["render_cache_hit"] = seed_render_cache(home, source, key)
        except (OSError, RuntimeError, subprocess.SubprocessError):
            pass  # Cold compilation is the normal fallback.
    passwd = secrets.token_urlsafe(24)
    sess["stream_password"] = passwd
    sess["computer_use_token"] = secrets.token_urlsafe(32)
    render_group = env("LD_CLOUD_RENDER_GROUP", "")
    if not render_group:
        try: render_group = str(os.stat("/dev/dri/renderD128").st_gid)
        except OSError: render_group = ""
    cmd = [
        "run", "-d", "--init", "--name", sess["container"], "--hostname", f"lastday-{sid}",
        "--shm-size=2g", "--memory", cfg("memory", "LD_CLOUD_MEMORY", "6656m"), "--cpus", cfg("cpus", "LD_CLOUD_CPUS", "2.5"),
        "--pids-limit", "512", "--cap-drop", "ALL", "--security-opt", "no-new-privileges",
    ]
    # Optional cpuset (e.g. "0-11") keeps session threads off slow low-power
    # cores on heterogeneous CPUs; empty means free scheduling.
    cpuset = cfg("cpuset", "LD_CLOUD_CPUSET")
    if cpuset:
        cmd += ["--cpuset-cpus", cpuset]
    turn_key = cfg("turn_key_file", "LD_CLOUD_TURN_KEY_FILE")
    transport = transport_args(turn_key, home, LAN_URL, sess["port"])
    sess["transport_offer"] = "webrtc-dual" if "SELKIES_MODE=webrtc" in transport else "websockets"
    if turn_key and sess["transport_offer"] == "webrtc-dual":
        sess["public_network"] = server_public_network()
    preferred = 'h264enc,av1enc' if sess.get("prefer_h264") else 'av1enc,h264enc'
    cmd += [
        "-p", f"127.0.0.1:{sess['port']}:8080",
        "-v", f"{GAME_DIR}:/opt/lastday:ro",
        "-v", f"{SUPPORT}:/opt/lastday-cloud-support:ro",
        "-v", f"{SUPPORT}/60-lastday-output.conf:/etc/pipewire/pipewire-pulse.conf.d/60-lastday-output.conf:ro",
        "-v", f"{home}:/home/ubuntu",
        "-e", "SELKIES_PORT=8080", "-e", "SELKIES_ENABLE_HTTPS=false",
        *transport,
        "-e", f"SELKIES_SUBFOLDER=/s/{sid}",
        "-e", "SELKIES_ENABLE_BASIC_AUTH=true", "-e", "SELKIES_BASIC_AUTH_USER=ubuntu",
        "-e", f"SELKIES_BASIC_AUTH_PASSWORD={passwd}", "-e", f"PASSWD={passwd}",
        "-e", "SELKIES_WM=true", "-e", "SELKIES_DESKTOP=false|locked",
        "-e", "SELKIES_WM_MAXIMIZE=true|locked", "-e", "SELKIES_WM_MENUS=false",
        "-e", "SELKIES_WM_KEYBINDS=false", "-e", "SELKIES_WM_DECORATIONS=false",
        "-e", "SELKIES_APP_RESTART=true", "-e", "SELKIES_SESSION_SWITCH=false",
        "-e", "SELKIES_ENABLE_SHARING=false",
        "-e", "SELKIES_FILE_MANAGER_ENABLED=false",
        "-e", f"DISPLAY_SIZEW={profile['w']}", "-e", f"DISPLAY_SIZEH={profile['h']}",
        # Resize machinery stays enabled so each client can choose its
        # resolution; the landing page pins a fixed manual resolution with
        # local scaling via postMessage (bounded GPU cost, video fills any
        # window). Without that, the default follows the browser window.
        "-e", "SELKIES_ENABLE_RESIZE=true|locked",
        "-e", f"SELKIES_FRAMERATE={profile['fps']}",
        "-e", f"LD_CLOUD_FPS={profile['fps']}",
        # Let Selkies steer the CBR target to what each path carries. A fixed
        # target saturated the tunnel as soon as two sessions ran together.
        "-e", f"SELKIES_VIDEO_BITRATE={profile['bitrate']},{profile['min_bitrate']}-{profile['bitrate']}",
        "-e", "SELKIES_RATE_CONTROL_MODE=cbr", "-e", "SELKIES_CONGESTION_CONTROL=true",
        # Selkies treats a single encoder as a lock, even when the peer
        # negotiated H.264. The first allowed encoder remains the default.
        "-e", f"SELKIES_ENCODER={cfg('encoder', 'LD_CLOUD_ENCODER') or preferred}",
        # Let Selkies choose raw motion per browser/platform (off on macOS)
        # and retain the player's own preference instead of locking it globally.
        "-e", "SELKIES_MICROPHONE_ON_START=demand", "-e", "SELKIES_ENABLE_METRICS_HTTP=true",
        # The browser only streams its RTCStatsReport when this setting is on;
        # without it the teardown archive has no RTT/loss/codec evidence.
        "-e", "SELKIES_ENABLE_WEBRTC_STATISTICS=true|locked",
        "-e", "TZ=Europe/Madrid",
        "-e", f"LD_CLIENT_PROFILE={client_profile}",
        "-e", f"SELKIES_COMPUTER_USE_TOKEN={sess['computer_use_token']}",
    ]
    if GAME_SERVER_URL:
        cmd += ["-e", f"LD_SERVER_URL={GAME_SERVER_URL}"]
    if RENDER_IDLE_SECONDS:
        cmd += ["-e", "LD_CLOUD_IDLE_FILE=/home/ubuntu/.cloud-stream-idle"]
    if SHARE_GPU and MAX_SESSIONS > 1:
        cmd += ["-e", "LD_CLOUD_SHARED_FILE=/home/ubuntu/.cloud-gpu-shared"]
    if Path("/dev/dri").exists():
        cmd += ["--device", "/dev/dri"]
        if render_group: cmd += ["--group-add", render_group]
    cmd.append(IMAGE)
    p = docker(cmd, 30)
    if p.returncode:
        sess["state"] = "error"
        sess["error"] = (p.stderr or p.stdout).strip()[-1000:]
        return False
    sess["state"] = "starting"
    return True

async def destroy_session(sess, remove_home=False, reason="user"):
    if sess["state"] in ("creating", "stopping"):
        raise web.HTTPConflict(text="session operation already in progress")
    if sess["state"] in ("ended", "error"):
        return
    state = sess["state"]
    sess["state"] = "stopping"
    try:
        await asyncio.to_thread(archive_performance, STATE, sess, reason)
    except Exception as exc:
        # A metrics or disk failure must never strand a cloud slot.
        print(f"[lastday-cloud] performance summary unavailable for {sess['id']}: {type(exc).__name__}", flush=True)
    try:
        p = await asyncio.to_thread(docker, ["rm", "-fv", sess["container"]], 10)
        if p.returncode and "no such container" not in p.stderr.lower():
            raise RuntimeError("could not stop session container")
    except Exception:
        sess["state"] = state
        update_gpu_share()
        raise
    sess["state"] = "ended"
    sess["ended"] = now()
    update_gpu_share()
    if timer := sess.pop("render_idle_timer", None):
        timer.cancel()
    # Learn back the id the game actually used — a session started before
    # players.json existed (or one whose file was regenerated) still binds its
    # character to the player cookie for the next session.
    pid = sess.get("player_id", "")
    try:
        cid_file = STATE / "homes" / sess["id"] / USERDATA / "client_id.txt"
        cid = cid_file.read_text().strip() if cid_file.exists() else ""
        if pid and cid:
            players = load_players()
            if str(players.get(pid, {}).get("client_id", "")) != cid:
                players.setdefault(pid, {})["client_id"] = cid
                save_players(players)
    except OSError:
        pass
    if remove_home:
        await asyncio.to_thread(shutil.rmtree, STATE / "homes" / sess["id"], ignore_errors=True)

def occupied_slots():
    return sum(s["state"] in ("creating", "starting", "running", "stopping") for s in SESSIONS.values())

async def api_status(request):
    active = occupied_slots()
    # The signed link is the portable form of the identity: it survives cookie
    # loss and crosses browsers/profiles, which the cookie alone cannot.
    account = authenticated_account(request)
    pid = account["player_id"] if account else cookie_player(request)
    fresh = pid is None
    if fresh: pid = secrets.token_hex(12)
    # A cookie minted by this status response is not yet a survivor identity:
    # the durable game client_id only exists after the player link/session has
    # been bound. The landing page uses this to stop before accidentally
    # creating a fresh character in a browser that merely lost its cookies.
    players = load_players()
    identity_bound = account is not None
    payload = {
        "service": "lastday-cloud", "public_access": PUBLIC_ACCESS,
        "sessions_active": active, "sessions_available": max(0, MAX_SESSIONS - active),
        "max_sessions": MAX_SESSIONS, "queue": len(QUEUE), "profiles": sorted(PROFILES), "scoped_sessions": True,
        "multiplayer_server": "wss://servidor.cronicasdesupervivencia.com",
        "transport": ("selkies-webrtc-turn-dual" if cfg("turn_key_file", "LD_CLOUD_TURN_KEY_FILE")
                      else "selkies-websocket-tcp"), "time": now(),
        "identity_bound": identity_bound,
        "account_required": True,
        "account": {"username": account["username"]} if account else None,
        # Legacy migration only: an existing signed link can be used to bind
        # an old survivor to a new account. No such link is exposed afterwards.
        "player_link": f"/p/{make_player_cookie(pid)}" if not account and bool(str(players.get(pid, {}).get("client_id", ""))) else "",
    }
    # La portada solo comprueba el acceso directo a petición del jugador.
    if LAN_URL:
        payload["lan_url"] = LAN_URL
    if request.query.get("waiting") == "1":
        ticket = QUEUE.get(pid) if account else None
        payload["waiting"] = ticket is not None
        if ticket:
            ticket["last_poll"] = now()
    resp = json_response(payload)
    if fresh: set_player_cookie(resp, pid, request)
    return resp

def play_response(request, sess, control, resumed):
    # Starting Docker and handing off sockets both yield. A later Play may
    # already own this slot; tabs share cookies even when their storage differs.
    if sess["controller_hash"] != control_digest(control):
        return json_response({"cancelled": True})
    response = json_response({"queued": False, "resumed": resumed, "session": public_session(sess),
                              "play_url": f"/play/{sess['id']}/{sess['token']}"}, 200 if resumed else 201)
    set_control_cookie(response, control, request)
    set_player_cookie(response, sess["player_id"], request)
    return response

async def api_create(request):
    check_origin(request)
    if not PUBLIC_ACCESS: return json_response({"error": "public access disabled"}, 403)
    account = authenticated_account(request)
    if not account:
        return json_response({"error": "account_required"}, 401)
    try:
        data = await request.json()
    except Exception: data = {}
    profile = data.get("profile", "bajo") if isinstance(data, dict) else None
    if not isinstance(profile, str) or profile not in PROFILES:
        return json_response({"error": "unknown quality profile"}, 400)
    pid = account["player_id"]
    ticket = QUEUE.get(pid)
    # An automatic retry from a waiting tab is not a new Play gesture. Never
    # let it take control back after another browser has claimed the slot.
    if "queue_id" in data and (not ticket or data["queue_id"] != ticket["id"]):
        return json_response({"cancelled": True})
    existing = live_player_session(pid)
    if existing is not None:
        # Same browser asking again (new tab, lost tab state): hand back the
        # live session instead of spawning a second container that would fight
        # for the same client_id on the world server.
        # A new browser takes over the SAME running Godot/Selkies process.
        # Old live WebSockets are forcibly closed, not just prevented from
        # reconnecting. This eliminates simultaneous keyboard/mouse control.
        control = secrets.token_urlsafe(32)
        existing["controller_hash"] = control_digest(control)
        existing["last_activity"] = now()
        await revoke_stream_control(existing)
        return play_response(request, existing, control, resumed=True)
    if occupied_slots() >= MAX_SESSIONS:
        if not ticket:
            ticket = QUEUE[pid] = {"id": secrets.token_hex(4), "created": now(), "remote": request.remote}
        ticket["profile"] = profile
        return json_response({"queued": True, "queue_id": ticket["id"], "position": list(QUEUE).index(pid) + 1}, 202)
    sid = secrets.token_hex(4)
    port = free_port()
    if port is None: return json_response({"error": "no local streaming ports available"}, 503)
    QUEUE.pop(pid, None)
    control = secrets.token_urlsafe(32)
    sess = {"id": sid, "token": secrets.token_urlsafe(32), "controller_hash": control_digest(control),
            "streams": set(), "profile": profile, "port": port,
            "prefer_h264": data.get("prefer_h264") is True,
            "container": f"lastday-cloud-{sid}", "state": "creating", "created": now(), "last_activity": now(),
            "remote": request.remote, "player_id": pid, "client_id": player_client_id(pid)}
    SESSIONS[sid] = sess
    try:
        ok = await asyncio.to_thread(create_container, sess)
    except (OSError, subprocess.SubprocessError):
        # A timed-out Docker call can still have started a container.
        sess["state"] = "starting"
        ok = False
    if not ok:
        return json_response({"error": "session container failed"}, 500)
    update_render_idle(sess)
    return play_response(request, sess, control, resumed=False)

# Authenticated accounts are the only way to allocate a cloud game.
# Each account maps to exactly one survivor; signing in on another device
# adopts the same client_id through the existing players.json mapping.
def auth_rate_limit(request, username):
    # Rate-limit attempts against a particular account; a Tunnel proxy can
    # present every visitor as 127.0.0.1, so a global IP throttle is unsafe.
    key = (request.remote or "unknown", username.strip().lower()[:32])
    recent = [t for t in AUTH_THROTTLE.get(key, []) if now() - t < 300]
    if len(recent) >= 20:
        raise web.HTTPTooManyRequests(text="Too many authentication attempts")
    recent.append(now())
    AUTH_THROTTLE[key] = recent
    if len(AUTH_THROTTLE) > 1024:
        AUTH_THROTTLE.clear()

async def read_credentials(request):
    check_origin(request)
    try:
        data = await request.json()
    except Exception:
        raise web.HTTPBadRequest(text="invalid JSON")
    if not isinstance(data, dict):
        raise web.HTTPBadRequest(text="invalid credentials")
    username = str(data.get("username", ""))
    auth_rate_limit(request, username)
    password = data.get("password", "")
    if not isinstance(password, str) or len(password) > 128:
        raise web.HTTPBadRequest(text="invalid password")
    return username, password

async def api_register_account(request):
    username, password = await read_credentials(request)
    # A new account adopts an existing legacy survivor if the visitor holds
    # their signed player link/cookie. Otherwise the newly-minted identity is
    # bound once and cannot acquire a second character.
    pid = cookie_player(request)
    if not pid:
        return json_response({"error": "open the game homepage first"}, 409)
    try:
        account = ACCOUNTS.register(username, password, pid)
    except AccountError as e:
        return json_response({"error": str(e)}, 409)
    token = ACCOUNTS.issue_login(pid)
    resp = json_response({"account": {"username": account["username"]}})
    set_account_cookie(resp, token, request)
    set_player_cookie(resp, pid, request)
    return resp

async def api_login_account(request):
    username, password = await read_credentials(request)
    account = ACCOUNTS.login(username, password)
    if not account:
        return json_response({"error": "Usuario o contrasena incorrectos"}, 401)
    token = ACCOUNTS.issue_login(account["player_id"])
    resp = json_response({"account": {"username": account["username"]}})
    set_account_cookie(resp, token, request)
    set_player_cookie(resp, account["player_id"], request)
    resp.del_cookie(CONTROL_COOKIE)
    return resp

async def api_logout_account(request):
    check_origin(request)
    if account := authenticated_account(request):
        QUEUE.pop(account["player_id"], None)
    ACCOUNTS.revoke_login(request.cookies.get(ACCOUNT_COOKIE, ""))
    resp = json_response({"ok": True})
    resp.del_cookie(ACCOUNT_COOKIE)
    resp.del_cookie(CONTROL_COOKIE)
    resp.del_cookie(PLAYER_COOKIE)
    return resp

async def api_claim_player(request):
    # /p/<token> binds this browser to the player the link carries: the cookie
    # is scoped to one browser/origin, the signed link is what crosses to any
    # other browser, profile or device. Whoever holds the link is that player,
    # so it must be kept private like a password.
    pid = player_token_pid(request.match_info["token"])
    if pid is None:
        print("[lastday-cloud] player link claim rejected", flush=True)
        raise web.HTTPFound("/")
    print(f"[lastday-cloud] player link claim: {pid[:8]}", flush=True)
    if ACCOUNTS.account_for_player(pid):
        raise web.HTTPFound("/?login=1")
    resp = web.HTTPFound("/?claimed=1")
    set_player_cookie(resp, pid, request)
    return resp

async def play(request):
    sid, token = request.match_info["sid"], request.match_info["token"]
    sess = verified_session(request, sid)
    if not sess or sess["state"] in ("ended", "error") or not hmac.compare_digest(token, sess["token"]):
        raise web.HTTPNotFound()
    sess["last_activity"] = now()
    response = web.HTTPFound(f"/s/{sid}/")
    response.set_cookie(COOKIE, make_cookie(sid), max_age=12 * 3600, httponly=True, samesite="Lax", secure=secure_request(request))
    return response

async def api_delete_my_session(request):
    check_origin(request)
    sess = cookie_session(request, request.match_info.get("sid"))
    if not sess: return json_response({"error": "no authenticated session"}, 401)
    await destroy_session(sess, remove_home=False)
    response = json_response({"ended": sess["id"]})
    response.del_cookie(f"{COOKIE}_{sess['id']}")
    return response


async def end_play(request):
    sess = cookie_session(request)
    response = web.HTTPFound("/")
    response.del_cookie(COOKIE)
    if sess and request.query.get("destroy") == "1":
        await destroy_session(sess)
    return response

async def api_my_session(request):
    sess = cookie_session(request, request.match_info.get("sid"))
    if not sess: return json_response({"authenticated": False}, 401)
    return json_response({"authenticated": True, "session": public_session(sess)})

async def admin_auth(request):
    try: password = Path(ADMIN_PW_FILE).read_text().strip()
    except OSError: password = ""
    auth = request.headers.get("Authorization", "")
    if not password or not auth.startswith("Basic "): return False
    try: user, pw = base64.b64decode(auth[6:]).decode().split(":", 1)
    except Exception: return False
    return user == "admin" and hmac.compare_digest(pw, password)

async def require_admin(request):
    if not await admin_auth(request):
        raise web.HTTPUnauthorized(headers={"WWW-Authenticate": 'Basic realm="Last Day Cloud admin"'})
    return True

async def admin_status(request):
    await require_admin(request)
    await sync_states()
    load = os.getloadavg() if hasattr(os, "getloadavg") else [0, 0, 0]
    mem = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, v = line.split(":", 1); mem[k] = int(v.strip().split()[0])
    except Exception: pass
    stats = []
    names = [s["container"] for s in SESSIONS.values() if s["state"] in ("starting", "running")]
    if names:
        p = await asyncio.to_thread(docker, ["stats", "--no-stream", "--format", "{{json .}}", *names], 8)
        for line in p.stdout.splitlines():
            try: stats.append(json.loads(line))
            except json.JSONDecodeError: pass
    return json_response({"sessions": [public_session(s) for s in SESSIONS.values()], "queue": list(QUEUE.values()),
        "loadavg": load, "meminfo_kb": {k: mem.get(k) for k in ("MemTotal", "MemAvailable", "MemFree")},
        "docker_stats": stats, "gpu": {"render_node": "/dev/dri/renderD128" if Path("/dev/dri/renderD128").exists() else None,
        "note": "GPU/FPS encoder metrics require the Selkies dashboard/backend stats; no capacity figure is inferred"}})

async def admin_delete_session(request):
    await require_admin(request)
    sess = SESSIONS.get(request.match_info["sid"])
    if not sess: raise web.HTTPNotFound()
    await destroy_session(sess, remove_home=request.query.get("remove_home") == "1", reason="admin")
    return json_response({"ended": sess["id"]})

async def static_index(request):
    return web.FileResponse(WEB / "index.html")

async def admin_page(request):
    return web.FileResponse(WEB / "admin.html")


CONTROL_HINT_HTML = b"""<script src="/assets/game-controls.js?v=mouse-rebind2" defer></script>"""

def inject_control_hint(response_headers, data):
    if "text/html" not in response_headers.get("Content-Type", "").lower():
        return data
    marker = b"</body>"
    pos = data.lower().rfind(marker)
    if pos < 0 or CONTROL_HINT_HTML in data:
        return data
    return data[:pos] + CONTROL_HINT_HTML + data[pos:]

def lan_stream(request):
    # The tunnel also connects from loopback and forwards HTTPS headers.
    return (request.secure and f"https://{request.host}".lower() == LAN_URL.lower()
            and request.headers.get("Origin", LAN_URL).lower() == LAN_URL.lower())

def public_ice_policy(request, sess):
    if (sess.get("transport_offer") != "webrtc-dual" or not cfg("turn_key_file", "LD_CLOUD_TURN_KEY_FILE")
            or lan_stream(request)):
        return None
    # Only the local tunnel may supply the visitor address. A handoff can
    # change networks without changing the container.
    viewer = request.remote
    if viewer in ("127.0.0.1", "::1"):
        viewer = request.headers.get("CF-Connecting-IP")
    return "relay" if requires_relay(viewer, sess.get("public_network")) else "all"

# The proxy terminates each socket. Only the browser-facing one negotiates compression.
HOP = {"connection", "keep-alive", "proxy-authenticate", "proxy-authorization", "te", "trailer",
       "transfer-encoding", "upgrade", "sec-websocket-extensions"}

def upstream_headers(request, sess):
    headers = {k: v for k, v in request.headers.items() if k.lower() not in HOP and k.lower() not in ("authorization", "cookie", "accept-encoding")}
    # Don't restore another controller's ICE policy or the previous mode.
    if request.match_info.get("tail", "").rstrip("/") in ("", "index.html", "api/turn"):
        headers = {k: v for k, v in headers.items() if k.lower() not in ("if-none-match", "if-modified-since")}
    headers["Authorization"] = "Basic " + base64.b64encode(f"ubuntu:{sess['stream_password']}".encode()).decode()
    headers["X-Forwarded-For"] = request.remote or ""
    headers["X-Forwarded-Proto"] = request.scheme
    return headers

async def _ws_upstream_connect(request, sess, target):
    # Selkies listens only after Xvfb/PipeWire/the app are up inside the
    # container. A fresh session that is still booting would otherwise fail
    # the player's first stream connection with connection refused.
    lease = sess.get("controller_hash")
    while True:
        if sess["state"] not in ("starting", "running") or lease != sess.get("controller_hash"):
            raise web.HTTPUnauthorized(text="control transferred")
        try:
            return await request.app["http"].ws_connect(target, headers=upstream_headers(request, sess),
                max_msg_size=8 * 1024 * 1024, heartbeat=WS_HEARTBEAT_SECONDS)
        except (ClientError, asyncio.TimeoutError) as exc:
            # HTML can be ready before the first socket. Once connected, a
            # late signalling 503 after a mode switch is not a cold start.
            status = exc.status if isinstance(exc, WSServerHandshakeError) else None
            if status in (None, 502, 503, 504) and not sess.get("ws_ready") and now() - sess["created"] < 45:
                await asyncio.sleep(1)
                continue
            if status == 503:
                raise web.HTTPServiceUnavailable(text="stream transport unavailable") from None
            raise web.HTTPBadGateway(text="stream backend unavailable") from None

def update_gpu_share():
    """Count drawing games, not sockets. Keep the budget through a short handoff."""
    if not SHARE_GPU or MAX_SESSIONS < 2:
        return
    drawing = {sid for sid, s in SESSIONS.items()
               if s["state"] in ("starting", "running") and not s.get("render_idle")}
    # A normal close retains the home. Clear its marker as well as the survivor's.
    for sid, s in SESSIONS.items():
        shared = len(drawing) > 1 and sid in drawing
        if shared == s.get("shared_gpu", False):
            continue
        marker = STATE / "homes" / sid / ".cloud-gpu-shared"
        try:
            if shared:
                marker.touch(exist_ok=False)
            else:
                marker.unlink(missing_ok=True)
        except FileExistsError:
            pass
        except OSError:
            print(f"[lastday-cloud] could not update GPU budget for {s['id']}", flush=True)
            continue
        s["shared_gpu"] = shared


def update_render_idle(sess):
    """A quiet WebRTC signalling socket still owns a live picture."""
    if timer := sess.pop("render_idle_timer", None):
        timer.cancel()
    if sess.get("streams"):
        sess["render_idle"] = False
    update_gpu_share()
    if not RENDER_IDLE_SECONDS or sess["state"] not in ("starting", "running"):
        return
    marker = STATE / "homes" / sess["id"] / ".cloud-stream-idle"
    if sess["streams"]:
        try:
            marker.unlink(missing_ok=True)
        except OSError:
            print(f"[lastday-cloud] could not resume rendering for {sess['id']}", flush=True)
        return

    def idle():
        sess.pop("render_idle_timer", None)
        if sess["state"] in ("starting", "running") and not sess["streams"]:
            try:
                marker.touch(exist_ok=False)
            except FileExistsError:
                pass
            except OSError:
                print(f"[lastday-cloud] could not suspend rendering for {sess['id']}", flush=True)
                return
            sess["render_idle"] = True
            update_gpu_share()

    sess["render_idle_timer"] = asyncio.get_running_loop().call_later(RENDER_IDLE_SECONDS, idle)


async def proxy_ws(request, sess, target):
    """Relay sockets with keepalives on both sides of the proxy.

    WebRTC carries video and input separately, leaving signaling quiet while
    a player is active. Protocol pings keep that connection alive through the
    public tunnel without counting as player activity. A lost peer closes
    both sockets and their readers so the previous controller is released.
    """
    upstream = await _ws_upstream_connect(request, sess, target)
    outgoing = web.WebSocketResponse(protocols=(), max_msg_size=8 * 1024 * 1024,
        heartbeat=WS_HEARTBEAT_SECONDS)
    tasks = []
    try:
        # A cold upstream can finish connecting after a controller handoff.
        lease = sess.get("controller_hash")
        if sess["state"] not in ("starting", "running") or cookie_session(request, sess["id"]) is not sess:
            raise web.HTTPUnauthorized(text="control transferred")
        await outgoing.prepare(request)
        if lease != sess.get("controller_hash") or sess["state"] not in ("starting", "running"):
            await outgoing.close(code=1008, message=b"control transferred")
            return outgoing
        sess["ws_ready"] = True
        sess.setdefault("streams", set()).add(outgoing)
        update_render_idle(sess)
        signalling = request.match_info.get("tail", "").rstrip("/") == "api/webrtc/signaling"
        policy = public_ice_policy(request, sess) if signalling else None

        async def client_to_upstream():
            async for msg in outgoing:
                sess["last_activity"] = now()
                if msg.type == WSMsgType.TEXT:
                    data = public_signal(msg.data, relay_only=policy == "relay") if policy else msg.data
                    if data is not None:
                        await upstream.send_str(data)
                elif msg.type == WSMsgType.BINARY: await upstream.send_bytes(msg.data)
                elif msg.type == WSMsgType.CLOSE: await upstream.close()
        async def upstream_to_client():
            async for msg in upstream:
                if msg.type == WSMsgType.TEXT:
                    # Keep the public STUN address. A browser relay can reach
                    # it even if Selkies gets no TURN allocation on reconnect.
                    data = public_signal(msg.data) if policy else msg.data
                    if data is not None:
                        await outgoing.send_str(data)
                elif msg.type == WSMsgType.BINARY: await outgoing.send_bytes(msg.data)
                elif msg.type == WSMsgType.CLOSE: await outgoing.close()
        tasks = [asyncio.create_task(client_to_upstream()), asyncio.create_task(upstream_to_client())]
        done, _pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        for task in done:
            try:
                task.result()
            except ConnectionResetError:
                # Either peer can disconnect while the last frame is being sent.
                pass
    finally:
        if outgoing in sess["streams"]:
            sess["streams"].remove(outgoing)
            if not sess["streams"]:
                sess["last_activity"] = now()
                update_render_idle(sess)
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        if not upstream.closed:
            await upstream.close()
        if outgoing.prepared and not outgoing.closed:
            await outgoing.close()
    return outgoing

async def proxy_session(request):
    parts = request.path.split("/")
    if len(parts) < 3 or parts[1] != "s": raise web.HTTPNotFound()
    sess = SESSIONS.get(parts[2])
    if not sess or sess["state"] not in ("starting", "running"): raise web.HTTPNotFound()
    if cookie_session(request, sess["id"]) != sess: raise web.HTTPUnauthorized(text="invalid or expired cloud session")
    sess["last_activity"] = now()
    target = f"http://127.0.0.1:{sess['port']}{request.rel_url}"
    if request.headers.get("Upgrade", "").lower() == "websocket":
        return await proxy_ws(request, sess, target)
    turn = request.match_info.get("tail", "").rstrip("/") == "api/turn"
    body = await request.read() if request.can_read_body else None
    # Same boot race as the websocket path: retry while the session container
    # is still starting instead of failing the first page load.
    attempts = 45 if request.method in ("GET", "HEAD") and now() - sess["created"] < 45 else 1
    for attempt in range(attempts):
        try:
            async with request.app["http"].request(request.method, target, headers=upstream_headers(request, sess), data=body, allow_redirects=False) as up:
                data = inject_control_hint(up.headers, await up.read())
                if (turn and up.status == 200 and request.method == "GET"
                        and public_ice_policy(request, sess) == "relay"):
                    # Selkies passes this object directly to RTCPeerConnection.
                    try:
                        config = json.loads(data)
                    except ValueError:
                        config = None
                    if not isinstance(config, dict):
                        return json_response({"error": "invalid stream configuration"}, 502)
                    config["iceTransportPolicy"] = "relay"
                    data = json.dumps(config).encode()
                if up.status == 200 and sess["state"] == "starting":
                    sess["stream_ready"] = True
                    sess["state"] = "running"
                headers = {k: v for k, v in up.headers.items() if k.lower() not in HOP and k.lower() not in ("content-length", "content-encoding")}
                response = web.Response(status=up.status, headers=headers, body=data)
                if turn or response.content_type == "text/html":
                    response.headers["Cache-Control"] = "private, no-store"
                    response.headers.pop("ETag", None)
                    response.headers.pop("Last-Modified", None)
                return response
        except asyncio.TimeoutError:
            return json_response({"error": "stream backend timeout"}, 504)
        except Exception as exc:
            if sess["state"] in ("ended", "error", "exited", "missing") or attempt + 1 >= attempts:
                return json_response({"error": "stream backend unavailable", "detail": str(exc)}, 502)
            await asyncio.sleep(1)
    return json_response({"error": "stream backend unavailable", "detail": "session never came up"}, 502)

async def reap_inactive_sessions():
    for sess in list(SESSIONS.values()):
        if sess["state"] in ("starting", "running"):
            died = (STATE / "homes" / sess["id"] / ".cloud-player-died").exists()
            # WebRTC input bypasses the proxy. Count idle time from the last
            # stream closing, not the last message on its signalling socket.
            if not died and (sess["streams"] or now() - sess["last_activity"] <= IDLE_SECONDS):
                continue
            remove_home = True
            reason = "player_died" if died else "idle"
        elif sess["state"] in ("exited", "missing") and now() - sess.get("created", now()) > 60:
            remove_home = False
            reason = sess["state"]
        else:
            continue
        try:
            await destroy_session(sess, remove_home, reason)
        except (OSError, subprocess.SubprocessError, RuntimeError):
            print(f"[lastday-cloud] could not retire {sess['id']}; will retry")


async def reaper(app):
    while True:
        await asyncio.sleep(20)
        await sync_states()
        ACCOUNTS.prune_logins()
        await reap_inactive_sessions()
        # Pending requests do not hold a slot; the browser retries when one opens.
        for pid, ticket in list(QUEUE.items()):
            if now() - ticket.get("last_poll", ticket["created"]) >= 3600:
                del QUEUE[pid]

async def startup(app):
    app["http"] = ClientSession()
    app["reaper"] = asyncio.create_task(reaper(app))

async def cleanup(app):
    app["reaper"].cancel()
    for sess in SESSIONS.values():
        if timer := sess.pop("render_idle_timer", None):
            timer.cancel()
    await app["http"].close()

def make_app():
    check_config()
    app = web.Application(client_max_size=32 * 1024 * 1024)
    app.router.add_get("/", static_index)
    app.router.add_get("/admin", admin_page)
    app.router.add_static("/assets/", WEB / "assets", show_index=False)
    app.router.add_get("/api/status", api_status)
    app.router.add_post("/api/account/register", api_register_account)
    app.router.add_post("/api/account/login", api_login_account)
    app.router.add_post("/api/account/logout", api_logout_account)
    app.router.add_post("/api/session", api_create)
    app.router.add_delete("/api/session", api_delete_my_session)
    app.router.add_get("/api/session/{sid}", api_my_session)
    app.router.add_delete("/api/session/{sid}", api_delete_my_session)
    app.router.add_get("/api/my-session", api_my_session)
    app.router.add_get("/p/{token}", api_claim_player)
    app.router.add_get("/api/admin/status", admin_status)
    app.router.add_delete("/api/admin/session/{sid}", admin_delete_session)
    app.router.add_get("/play/{sid}/{token}", play)
    app.router.add_get("/end", end_play)
    app.router.add_route("*", "/s/{sid}/{tail:.*}", proxy_session)
    app.router.add_route("*", "/s/{sid}", proxy_session)
    app.on_startup.append(startup)
    app.on_cleanup.append(cleanup)
    return app

async def serve():
    runner = web.AppRunner(make_app())
    await runner.setup()
    sites = [web.TCPSite(runner, BIND, PORT)]
    tls_context = None
    try:
        if Path(TLS_CERT).exists() and Path(TLS_KEY).exists():
            tls_context = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
            tls_context.load_cert_chain(TLS_CERT, TLS_KEY)
            sites.append(web.TCPSite(runner, BIND, TLS_PORT, ssl_context=tls_context))
    except Exception as exc:
        print(f"[lastday-cloud] TLS disabled: {exc}")
    for site in sites:
        await site.start()
    print(f"[lastday-cloud] HTTP listening on {BIND}:{PORT}")
    if tls_context: print(f"[lastday-cloud] HTTPS listening on {BIND}:{TLS_PORT}")
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        try: loop.add_signal_handler(sig, stop.set)
        except (NotImplementedError, RuntimeError): pass
    try:
        await stop.wait()
    finally:
        await runner.cleanup()

def main():
    asyncio.run(serve())

if __name__ == "__main__":
    main()
