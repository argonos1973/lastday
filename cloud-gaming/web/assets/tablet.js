// The remote game always sees a Linux desktop. Select input at the browser,
// where a convertible can use a finger and a mouse in the same session.
function installTabletControls(frame) {
  const mode = document.getElementById("touch-mode");
  const actions = document.getElementById("touch-actions");
  const hint = document.querySelector("#player .hint");
  const coarse = matchMedia("(pointer: coarse)");
  let touch = navigator.maxTouchPoints > 0 && !matchMedia("(pointer: fine)").matches;
  let playing = false, current = null, surface = null, owner = null;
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
    contacts.clear();
  }
  function paint() {
    mode.hidden = !touch;
    mode.dataset.i18n = playing ? "touchMenus" : "touchGame";
    hint.dataset.i18n = !touch ? "hint" : playing ? "touchGameHint" : "touchMenuHint";
    for (const el of [mode, hint]) el.textContent = t(el.dataset.i18n);
    actions.hidden = !touch || !playing;
    owner?.documentElement.classList.toggle("ld-tablet", touch);
  }
  function selectTouch(value) {
    if (touch === value) return;
    reset();
    touch = value;
    playing = false;
    paint();
  }
  mode.onclick = () => { reset(); playing = !playing; paint(); };
  actions.onclick = event => {
    const action = event.target.closest("button")?.dataset.action;
    if (!current?.inputAttached || !action) return;
    if (action === "attack") {
      current._sendPointer(["m2", 0, 0, 1, 0], false);
      current._sendPointer(["m2", 0, 0, 0, 0], false);
    } else {
      const k = { jump: 32, interact: 102, inventory: 65289 }[action];
      current._sendMomentaryKey(k);
      if (action === "inventory") { reset(); playing = false; paint(); }
    }
  };
  function pointer(event) {
    if (event.pointerType === "mouse") {
      if (event.type === "pointerdown") selectTouch(false);
      return;
    }
    if (event.pointerType !== "touch" || !current?.inputAttached) return;
    if (event.type === "pointerdown") {
      selectTouch(true);
      current.setTrackpadMode(false);
      const box = surface.getBoundingClientRect();
      const role = !playing ? "tap" : event.clientX < box.left + box.width / 2 ? "move" : "look";
      if (![...contacts.values()].some(p => p.role === role)) {
        contacts.set(event.pointerId, { role, x: event.clientX, y: event.clientY, dragged: false });
        surface.setPointerCapture(event.pointerId);
      }
    }
    // Own this touch exclusively. Selkies' separate TouchEvent recognizer and
    // the browser's compatibility mouse events must not also click the menu.
    event.stopImmediatePropagation();
    event.preventDefault();
    const p = contacts.get(event.pointerId);
    if (!p) return;
    const dx = event.clientX - p.x, dy = event.clientY - p.y;
    if (Math.hypot(dx, dy) > 12) p.dragged = true;
    if (event.type === "pointermove" && p.role === "move") {
      const next = directions.filter((_, i) => [-dx, -dy, dx, dy][i] > 14);
      if (dy < -60) next.push(65505); // Shift: extend the forward drag to sprint.
      keys(next);
    } else if (event.type === "pointermove" && p.role === "look") {
      current._sendPointer(["m2", Math.round(dx * 2), Math.round(dy * 2), 0, 0], true);
      p.x = event.clientX; p.y = event.clientY;
    } else if (event.type === "pointerup" || event.type === "pointercancel" || event.type === "lostpointercapture") {
      if (event.type === "pointerup" && p.role === "tap" && !p.dragged) {
        current._calculateTouchCoordinates(event); // Includes letterboxing, DPR and remote desktop layout.
        for (const mask of [0, 1, 0]) current._sendPointer(["m", current.x, current.y, mask, 0], false);
      }
      if (p.role === "move") keys([]);
      contacts.delete(event.pointerId);
    }
  }
  const listeners = ["pointerdown", "pointermove", "pointerup", "pointercancel", "lostpointercapture"];
  function suppress(event) { if (touch) { event.preventDefault(); event.stopImmediatePropagation(); } }
  const touchEvents = ["touchstart", "touchmove", "touchend", "touchcancel"];
  function bind() {
    const doc = frame.contentDocument, input = frame.contentWindow?.webrtcInput;
    if (doc && doc !== owner) {
      owner = doc;
      const style = doc.createElement("style");
      style.textContent = ".ld-tablet #ld-controls-hint{display:none!important}";
      doc.head.append(style);
      frame.contentWindow.addEventListener("blur", reset);
      paint();
    }
    if (current === input && surface === input?.element) return;
    reset();
    if (surface) {
      for (const name of listeners) surface.removeEventListener(name, pointer, true);
      for (const name of touchEvents) surface.removeEventListener(name, suppress, true);
    }
    current = input;
    surface = input?.element;
    if (!surface || !["_calculateTouchCoordinates", "_sendPointer", "_sendKeyEvent", "_sendMomentaryKey", "setTrackpadMode"]
        .every(method => typeof current[method] === "function")) return;
    surface.style.touchAction = "none";
    for (const name of listeners) surface.addEventListener(name, pointer, { capture: true, passive: false });
    for (const name of touchEvents) surface.addEventListener(name, suppress, { capture: true, passive: false });
  }
  document.addEventListener("visibilitychange", () => { if (document.hidden) reset(); });
  coarse.addEventListener("change", () => selectTouch(coarse.matches));
  frame.addEventListener("load", bind);
  setInterval(bind, 400); // Selkies can replace its input element on reconnect.
  paint();
}
