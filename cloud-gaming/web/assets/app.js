const I18N = {
  en: {
    eyebrow: "multiplayer survival",
    tagline: "Play from your browser. No downloads.",
    "lbl-server": "server",
    "lbl-sessions": "sessions",
    "lbl-available": "available",
    "lbl-latency": "web latency",
    play: "PLAY NOW",
    streamResolution: "Video resolution",
    fullHD: "1080p · Full HD",
    balanced: "900p · Lower bandwidth",
    disclaimer: "Experimental public beta. The persistent world is the official server.",
    starting: "starting session…",
    fullscreen: "Fullscreen",
    enlarge: "Enlarge image",
    volume: "Volume",
    mic: "Microphone",
    end: "End session",
    hint: "Use the arrow keys to move. Click the mouse capture button to turn the camera. Press Esc to release the mouse.",
    touchGame: "Game controls", touchMenus: "Menu controls",
    touchMenuHint: "Tap directly on a menu button. After joining the world, tap Game controls.",
    touchGameHint: "Drag on the left to walk and on the right to look. Switch to Menu controls to tap menus.",
    jump: "Jump", interact: "Interact", inventory: "Inventory", attack: "Attack",
    online: "ONLINE",
    closed: "CLOSED",
    queue: "Queue position: ",
    creating: "Creating an isolated session…",
    full: "Server full. Queue position: ",
    waiting: "Server full. Waiting for a free slot…",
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
    streamResolution: "Resolución del vídeo",
    fullHD: "1080p · Full HD",
    balanced: "900p · Menor consumo",
    disclaimer: "Beta pública experimental. El mundo persistente es el servidor oficial.",
    starting: "iniciando sesión…",
    fullscreen: "Pantalla completa",
    enlarge: "Ampliar imagen",
    volume: "Volumen",
    mic: "Micrófono",
    end: "Finalizar sesión",
    hint: "Usa las flechas para moverte. Pulsa «Activar ratón para jugar» para girar la cámara. Pulsa Esc para liberar el ratón.",
    touchGame: "Controles de juego", touchMenus: "Controles de menú",
    touchMenuHint: "Toca directamente los botones del menú. Al entrar en el mundo, pulsa Controles de juego.",
    touchGameHint: "Arrastra a la izquierda para caminar y a la derecha para mirar. Usa Controles de menú para tocar los menús.",
    jump: "Saltar", interact: "Interactuar", inventory: "Inventario", attack: "Atacar",
    online: "EN LÍNEA",
    closed: "CERRADO",
    queue: "Posición en cola: ",
    creating: "Creando una sesión aislada…",
    full: "Servidor lleno. Posición en cola: ",
    waiting: "Servidor lleno. Esperando una plaza libre…",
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


const streamSizes = { alto: { width: 1920, height: 1080 }, medio: { width: 1600, height: 900 } };

function configureStream({ width, height }) {
  // One video pixel per physical display pixel, including fullscreen on Retina.
  const sizePlayer = () => $("player").style.setProperty("--native-width", `${width / window.devicePixelRatio}px`);
  sizePlayer();
  window.addEventListener("resize", sizePlayer);
  document.addEventListener("fullscreenchange", sizePlayer);
  const frame = $("stream");
  installTabletControls(frame);
  let timer;
  frame.addEventListener("load", () => {
    clearInterval(timer);
    const until = performance.now() + 45000;
    let configured = false;
    const sync = () => {
      if (performance.now() >= until) return clearInterval(timer);
      const child = frame.contentWindow;
      if (!frame.contentDocument || !child?.webrtcInput?.inputAttached) return;
      if (!configured) {
        child.postMessage({ type: "setUseCssScaling", value: false }, location.origin);
        child.postMessage({ type: "setScaleLocally", value: true }, location.origin);
        configured = true;
      }
      const canvas = frame.contentDocument.getElementById("videoCanvas");
      // Reapplying the same size clears Selkies' video decoder and its current frame.
      if (child.manual_resolution && canvas?.width === width && canvas.height === height) {
        clearInterval(timer);
      } else {
        child.postMessage({ type: "setManualResolution", width, height }, location.origin);
      }
    };
    timer = setInterval(sync, 1000);
    sync();
  });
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

let queueTimer = null;

async function createSession() {
  const r = await api("/api/session", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ profile: $("stream-profile")?.value || "alto" })
  });
  if (r.queued) {
    // No slot free: poll until one opens and retry automatically, so a
    // waiting player is admitted without having to click again.
    $("message").textContent = tf("waiting", { n: r.position });
    if (!queueTimer) {
      queueTimer = setInterval(async () => {
        try {
          const s = await api("/api/status");
          if (s.sessions_available > 0) {
            clearInterval(queueTimer);
            queueTimer = null;
            $("message").textContent = t("creating");
            await createSession();
          }
        } catch { /* transient, next tick retries */ }
      }, 8000);
    }
    return;
  }
  if (queueTimer) { clearInterval(queueTimer); queueTimer = null; }
  $("home").classList.add("hidden");
  $("player").classList.remove("hidden");
  $("stream-status").textContent = tf("status-line", { p: r.session.profile, s: r.session.state });
  configureStream(streamSizes[r.session.profile]);
  $("stream").src = r.play_url;
  latencyTimer = setInterval(async () => {
    const t0 = performance.now();
    try {
      const me = await api("/api/my-session");
      $("stream-status").textContent = tf("status-line-ms", { p: me.session.profile, s: me.session.state, ms: Math.round(performance.now() - t0) });
    } catch { $("stream-status").textContent = t("unauthenticated"); }
  }, 5000);
}

$("play").addEventListener("click", async () => {
  const btn = $("play");
  btn.disabled = true;
  $("message").textContent = t("creating");
  try {
    await createSession();
  } catch (e) {
    if (queueTimer) { clearInterval(queueTimer); queueTimer = null; }
    $("message").textContent = e.message;
  }
  finally { btn.disabled = queueTimer !== null; }
});

$("fullscreen").addEventListener("click", () => {
  const el = $("player");
  if (document.fullscreenElement) document.exitFullscreen();
  else el.requestFullscreen();
});
$("enlarge")?.addEventListener("click", () => {
  const enlarged = $("player").classList.toggle("enlarged");
  $("enlarge").setAttribute("aria-pressed", String(enlarged));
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
