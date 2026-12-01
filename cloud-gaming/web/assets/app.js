const I18N = {
  en: {
    eyebrow: "multiplayer survival",
    tagline: "Play from your browser. No downloads.",
    "lbl-server": "server",
    "lbl-sessions": "sessions",
    "lbl-available": "available",
    "lbl-latency": "web latency",
    play: "PLAY NOW",
    disclaimer: "Experimental public beta. The persistent world is the official server.",
    starting: "starting session…",
    fullscreen: "Fullscreen",
    volume: "Volume",
    mic: "Microphone",
    end: "End session",
    hint: "Controls: arrow keys move the character. To turn the camera properly press Ctrl+Shift+X (game mode); hold Escape for two seconds or repeat Ctrl+Shift+X to exit. Without game mode the pointer stops at the browser edges. Audio, microphone and quality are in the Selkies side menu.",
    online: "ONLINE",
    closed: "CLOSED",
    queue: "Queue position: ",
    creating: "Creating an isolated session…",
    full: "Server full. Queue position: ",
    "status-line": "profile {p} · {s}",
    "status-line-ms": "profile {p} · {s} · web {ms} ms",
    unauthenticated: "session not authenticated or ended",
    "volume-help": "Use the volume control in the streaming side menu. This button will control that setting directly in a future iteration.",
    "mic-help": "Enable the microphone from the streaming side menu when the browser asks for it.",
    "end-confirm": "End the session and free its resources?"
  },
  es: {
    eyebrow: "supervivencia multijugador",
    tagline: "Juega desde el navegador. Sin descargas.",
    "lbl-server": "servidor",
    "lbl-sessions": "sesiones",
    "lbl-available": "disponibles",
    "lbl-latency": "latencia web",
    play: "JUGAR AHORA",
    disclaimer: "Beta pública experimental. El mundo persistente es el servidor oficial.",
    starting: "iniciando sesión…",
    fullscreen: "Pantalla completa",
    volume: "Volumen",
    mic: "Micrófono",
    end: "Finalizar sesión",
    hint: "Controles: las flechas mueven al personaje. Para girar la cámara correctamente pulsa Ctrl+Shift+X (modo juego); mantén Escape dos segundos o repite Ctrl+Shift+X para salir. Sin ese modo el puntero se detiene en los bordes del navegador. Audio, micrófono y calidad están en el menú lateral de Selkies.",
    online: "EN LÍNEA",
    closed: "CERRADO",
    queue: "Posición en cola: ",
    creating: "Creando una sesión aislada…",
    full: "Servidor lleno. Posición en cola: ",
    "status-line": "perfil {p} · {s}",
    "status-line-ms": "perfil {p} · {s} · web {ms} ms",
    unauthenticated: "sesión no autenticada o finalizada",
    "volume-help": "Usa el control de volumen del menú lateral del streaming. En una iteración futura este botón controlará ese ajuste directamente.",
    "mic-help": "Activa el micrófono desde el menú lateral del streaming cuando el navegador lo solicite.",
    "end-confirm": "¿Finalizar la sesión y liberar sus recursos?"
  }
};

let LANG = localStorage.getItem("ldcloud-lang") || "en";
if (!I18N[LANG]) LANG = "en";

function t(key) { return (I18N[LANG] && I18N[LANG][key]) || I18N.en[key] || key; }
function tf(key, vars) {
  let s = t(key);
  for (const k in vars) s = s.replace("{" + k + "}", vars[k]);
  return s;
}

function applyLang() {
  document.documentElement.lang = LANG;
  document.querySelectorAll("[data-i18n]").forEach(el => { el.textContent = t(el.dataset.i18n); });
  document.querySelectorAll(".lang-btn").forEach(b => b.classList.toggle("active", b.dataset.lang === LANG));
}

document.querySelectorAll(".lang-btn").forEach(b => b.addEventListener("click", () => {
  LANG = b.dataset.lang;
  localStorage.setItem("ldcloud-lang", LANG);
  applyLang();
  refresh();
}));


// Fixed remote resolution with local scaling: bounded GPU cost server-side,
// video always fills the window regardless of its size. Sent over postMessage
// to the same-origin Selkies client; retried because the listener attaches
// after the stream connects.
function configureStream() {
  const frame = $("stream");
  const send = () => {
    if (!frame.contentWindow) return;
    try {
      frame.contentWindow.postMessage({ type: "setUseCssScaling", value: false }, location.origin);
      frame.contentWindow.postMessage({ type: "setManualResolution", width: 1600, height: 900 }, location.origin);
      frame.contentWindow.postMessage({ type: "setScaleLocally", value: true }, location.origin);
    } catch (e) {}
  };
  let tries = 0;
  const timer = setInterval(() => {
    send();
    if (++tries >= 10) clearInterval(timer);
  }, 1500);
  frame.addEventListener("load", send);
}

const $ = id => document.getElementById(id);
let refreshTimer = null, latencyTimer = null;

async function api(path, opts = {}) {
  const r = await fetch(path, { credentials: "same-origin", ...opts });
  if (!r.ok) throw new Error((await r.json().catch(() => ({ error: r.statusText }))).error || r.statusText);
  return r.json();
}

async function ping() {
  const t0 = performance.now();
  try {
    await api("/api/status");
    $("latency").textContent = Math.round(performance.now() - t0) + " ms";
  } catch { $("latency").textContent = "—"; }
}

async function refresh() {
  try {
    const s = await api("/api/status");
    $("server-state").textContent = s.public_access ? t("online") : t("closed");
    $("players").textContent = s.sessions_active + " / " + s.max_sessions;
    $("available").textContent = s.sessions_available;
    if (s.queue) $("message").textContent = t("queue") + s.queue;
  } catch (e) {
    $("server-state").textContent = "ERROR";
    $("message").textContent = e.message;
  }
}

$("play").addEventListener("click", async () => {
  const btn = $("play");
  btn.disabled = true;
  $("message").textContent = t("creating");
  try {
    const r = await api("/api/session", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({})
    });
    if (r.queued) { $("message").textContent = t("full") + r.position; return; }
    $("home").classList.add("hidden");
    $("player").classList.remove("hidden");
    $("stream-status").textContent = tf("status-line", { p: r.session.profile, s: r.session.state });
    $("stream").src = r.play_url;
    configureStream();
    latencyTimer = setInterval(async () => {
      const t0 = performance.now();
      try {
        const me = await api("/api/my-session");
        $("stream-status").textContent = tf("status-line-ms", { p: me.session.profile, s: me.session.state, ms: Math.round(performance.now() - t0) });
      } catch { $("stream-status").textContent = t("unauthenticated"); }
    }, 5000);
  } catch (e) { $("message").textContent = e.message; }
  finally { btn.disabled = false; }
});

$("fullscreen").addEventListener("click", () => {
  const el = $("player");
  if (document.fullscreenElement) document.exitFullscreen();
  else el.requestFullscreen();
});
$("mute").addEventListener("click", () => alert(t("volume-help")));
$("mic").addEventListener("click", () => alert(t("mic-help")));
$("end").addEventListener("click", async () => {
  if (!confirm(t("end-confirm"))) return;
  try { await api("/api/session", { method: "DELETE" }); } catch (e) {}
  location.href = "/end?destroy=1";
});

applyLang();
refresh();
ping();
refreshTimer = setInterval(refresh, 5000);
