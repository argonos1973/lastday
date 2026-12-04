// Selkies composites the native cursor into the video while pointer-locked.
// Godot can therefore show its inventory cursor and capture it again without
// releasing the browser lock. Escape remains the browser's explicit release.
function installWindowedMouseCapture(input) {
  if (!input?.inputAttached || !input.element || input.ldWindowedCapture) return;
  input.ldWindowedCapture = true;
  input.enterGamingMode = () => {
    input.element.focus({ preventScroll: true });
    return input.element.requestPointerLock();
  };
  const doc = input.element.ownerDocument;
  // The game's own key surface is an editable field by design; only inputs
  // outside it (the stream's settings) should not trigger a capture.
  const editable = target => {
    const field = target?.closest?.("input,textarea,select,[contenteditable]");
    return !!field && field !== input.element && !input.element.contains(field);
  };
  const capture = () => {
    if (!input.inputAttached || !doc.contains(input.element)) return;
    if (doc.pointerLockElement === input.element) return;
    try {
      const request = input.enterGamingMode();
      if (request?.catch) request.catch(() => {});
    } catch {
      // Without a recent user gesture the browser refuses the lock; the
      // gesture listeners below retry on the first real click or key.
    }
  };
  // Browsers grant pointer lock only from a user gesture, so the first
  // gesture aimed at the game captures the mouse by itself instead of
  // needing a separate control. A click on the image is consumed so it
  // never reaches the game as a stray shot; keys still pass through.
  let lastPointerType = "mouse";
  // Selkies stops key propagation at the window, so all listeners must sit
  // there rather than on the document, in the capture phase.
  const win = doc.defaultView;
  const swallow = ["pointerdown", "pointerup", "mousedown", "mouseup", "click", "contextmenu"];
  for (const type of swallow) {
    win.addEventListener(type, event => {
      if (event.pointerType !== undefined) lastPointerType = event.pointerType || "mouse";
      if (event.pointerType === undefined ? lastPointerType !== "mouse" : event.pointerType !== "mouse") return;
      const gameSurface = event.target === input.element || input.element.contains(event.target);
      if (!gameSurface || doc.pointerLockElement === input.element) return;
      if (type === "pointerdown") capture();
      event.preventDefault();
      event.stopImmediatePropagation();
    }, true);
  }
  win.addEventListener("keydown", event => {
    if (event.repeat || editable(event.target)) return;
    capture();
  }, true);
  // No automatic request without a gesture: it would steal every click from
  // the surrounding page controls and the session-start activation almost
  // never survives until the stream attaches.
}

// The remote game sees Linux, not the tablet. Buttons and pads live beside
// the video so neither the inventory nor Selkies can cover them.
function installTabletControls(frame, toggleFullscreen) {
  const mode = document.getElementById("touch-mode");
  const deck = document.getElementById("touch-deck");
  const actions = document.getElementById("touch-actions");
  const movePad = document.getElementById("move-pad");
  const lookPad = document.getElementById("look-pad");
  const hint = document.querySelector("#player .hint");
  const coarse = matchMedia("(any-pointer: coarse)");
  let touch = navigator.maxTouchPoints > 0 || coarse.matches;
  let manual = false, current = null, surface = null, owner = null, running = false;
  const contacts = new Map(), held = new Set();
  const directions = [65361, 65362, 65363, 65364]; // X11 Left, Up, Right, Down
  function keys(next) {
    for (const k of held) if (!next.includes(k)) current?._sendKeyEvent(k, `ld-${k}`, false);
    for (const k of next) if (!held.has(k)) current?._sendKeyEvent(k, `ld-${k}`, true);
    held.clear();
    next.forEach(k => held.add(k));
  }
  function reset() {
    keys([]);
    if ([...contacts.values()].some(p => p.role === "ui")) {
      current?._sendPointer(["m", current.x, current.y, 0, 0], false);
    }
    contacts.clear();
    running = false;
    actions.querySelector("[data-action=sprint]")?.setAttribute("aria-pressed", "false");
    movePad.style.removeProperty("--dx");
    movePad.style.removeProperty("--dy");
  }
  function paint() {
    mode.setAttribute("aria-pressed", String(touch));
    deck.hidden = !touch;
    hint.dataset.i18n = touch ? (current ? "touchHint" : "touchWaiting") : "hint";
    hint.textContent = t(hint.dataset.i18n);
    for (const b of actions.querySelectorAll("button")) b.disabled = !current;
    owner?.documentElement.classList.toggle("ld-tablet", touch);
  }
  function selectTouch(value) {
    if (touch === value) return;
    reset();
    touch = value;
    paint();
  }
  function detect(event) {
    if (!manual && (event.pointerType === "touch" || event.pointerType === "pen")) selectTouch(true);
  }
  mode.onclick = () => { manual = true; selectTouch(!touch); };
  actions.onclick = event => {
    const action = event.target.closest("button")?.dataset.action;
    if (!current?.inputAttached || !action) return;
    if (action === "sprint") {
      running = !running;
      event.target.closest("button").setAttribute("aria-pressed", String(running));
      const next = [...held].filter(k => k !== 65505);
      if (running && next.includes(65362)) next.push(65505);
      keys(next);
      return;
    }
    if (action === "attack") {
      current._sendPointer(["m2", 0, 0, 1, 0], false);
      current._sendPointer(["m2", 0, 0, 0, 0], false);
    } else {
      const k = { jump: 32, interact: 102, inventory: 65289 }[action];
      if (action === "inventory") reset();
      current._sendMomentaryKey(k);
    }
  };
  function move(dx, dy, radius) {
    const limit = Math.max(radius, Math.hypot(dx, dy));
    movePad.style.setProperty("--dx", `${radius * .55 * dx / limit}px`);
    movePad.style.setProperty("--dy", `${radius * .55 * dy / limit}px`);
    const next = directions.filter((k, i) => [-dx, -dy, dx, dy][i] > radius * (held.has(k) ? .12 : .22));
    if (running && next.includes(65362)) next.push(65505);
    keys(next);
  }
  function pointer(event) {
    const target = event.currentTarget, video = target === surface;
    if (video && event.pointerType === "mouse") return;
    if (event.type === "pointerdown") detect(event);
    if (!touch || !current?.inputAttached) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    if (event.type === "pointerdown") {
      const box = target.getBoundingClientRect();
      // The video remains an absolute touch surface for Godot's menus and
      // inventory drag/drop. Only the dedicated pads move or turn the player.
      const role = video ? "ui" : target === movePad ? "move" : "look";
      if ([...contacts.values()].some(p => p.role === role)) return;
      const pad = target === movePad;
      contacts.set(event.pointerId, { role, x: pad ? box.left + box.width / 2 : event.clientX,
        y: pad ? box.top + box.height / 2 : event.clientY, radius: pad ? box.height / 2 : 64, fx: 0, fy: 0 });
      target.setPointerCapture(event.pointerId);
    }
    const p = contacts.get(event.pointerId);
    if (!p) return;
    const dx = event.clientX - p.x, dy = event.clientY - p.y;
    if (p.role === "ui") {
      current._calculateTouchCoordinates(event); // Letterboxing, DPR and remote desktop layout.
      const down = event.type === "pointerdown" || event.type === "pointermove";
      current._sendPointer(["m", current.x, current.y, down ? 1 : 0, 0], false);
      if (!down) contacts.delete(event.pointerId);
      return;
    }
    if (event.type === "pointermove" || event.type === "pointerdown") {
      if (p.role === "move") move(dx, dy, p.radius);
      else if (dx || dy) {
        const box = surface.getBoundingClientRect();
        const gain = Math.max(.75, Math.min(2, (surface.width || surface.videoWidth || box.width) / box.width));
        p.fx += dx * gain; p.fy += dy * gain;
        const x = Math.trunc(p.fx), y = Math.trunc(p.fy);
        if (x || y) current._sendPointer(["m2", x, y, 0, 0], true);
        p.fx -= x; p.fy -= y;
        p.x = event.clientX; p.y = event.clientY;
      }
    } else {
      if (p.role === "move") move(0, 0, p.radius);
      contacts.delete(event.pointerId);
    }
  }
  const listeners = ["pointerdown", "pointermove", "pointerup", "pointercancel", "lostpointercapture"];
  function suppress(event) { if (touch) { event.preventDefault(); event.stopImmediatePropagation(); } }
  const touchEvents = ["touchstart", "touchmove", "touchend", "touchcancel"];
  function bind() {
    const doc = frame.contentDocument, input = doc?.defaultView?.webrtcInput;
    installWindowedMouseCapture(input);
    const ready = input?.inputAttached && input.element &&
      ["_calculateTouchCoordinates", "_sendPointer", "_sendKeyEvent", "_sendMomentaryKey"].every(k => typeof input[k] === "function");
    if (doc?.head && doc !== owner) {
      owner = doc;
      const style = doc.createElement("style");
      style.textContent = ".ld-tablet #ld-controls-hint{display:none!important}";
      doc.head.append(style);
      paint();
    }
    if (current === (ready ? input : null) && surface === (ready ? input.element : null)) return;
    reset();
    if (surface) {
      for (const name of listeners) surface.removeEventListener(name, pointer, true);
      for (const name of touchEvents) surface.removeEventListener(name, suppress, true);
    }
    current = ready ? input : null;
    surface = current?.element || null;
    paint();
    if (!surface) return;
    // Selkies delegates this shortcut to its embedding player. Fullscreen the
    // parent, otherwise the stream covers the tablet's action buttons.
    current.onfullscreenhotkey = toggleFullscreen;
    surface.style.touchAction = "none";
    for (const name of listeners) surface.addEventListener(name, pointer, { capture: true, passive: false });
    for (const name of touchEvents) surface.addEventListener(name, suppress, { capture: true, passive: false });
  }
  for (const pad of [movePad, lookPad]) {
    for (const name of listeners) pad.addEventListener(name, pointer, { passive: false });
  }
  document.addEventListener("pointerdown", detect, true);
  document.addEventListener("visibilitychange", () => { if (document.hidden) reset(); });
  window.addEventListener("blur", () => setTimeout(() => { if (!document.hasFocus()) reset(); }, 0));
  window.addEventListener("resize", reset);
  coarse.addEventListener("change", () => { if (!manual && coarse.matches) selectTouch(true); });
  frame.addEventListener("load", bind);
  let timer;
  paint();
  return {
    start() { bind(); clearInterval(timer); timer = setInterval(bind, 400); },
    stop() { clearInterval(timer); reset(); }
  };
}
