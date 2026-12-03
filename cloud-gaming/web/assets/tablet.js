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
  let manual = false, current = null, surface = null, owner = null;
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
    movePad.style.setProperty("--dx", `${17 * dx / limit}px`);
    movePad.style.setProperty("--dy", `${17 * dy / limit}px`);
    const next = directions.filter((_, i) => [-dx, -dy, dx, dy][i] > radius * .25);
    if (dy < -radius * .78) next.push(65505); // Shift: push forward to sprint.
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
      const role = target === movePad || (video && event.clientX < box.left + box.width / 2) ? "move" : "look";
      if ([...contacts.values()].some(p => p.role === role)) return;
      const pad = target === movePad;
      contacts.set(event.pointerId, { role, x: pad ? box.left + box.width / 2 : event.clientX,
        y: pad ? box.top + box.height / 2 : event.clientY, radius: pad ? box.height / 2 : 64, dragged: false });
      target.setPointerCapture(event.pointerId);
    }
    const p = contacts.get(event.pointerId);
    if (!p) return;
    const dx = event.clientX - p.x, dy = event.clientY - p.y;
    if (Math.hypot(dx, dy) > 10) p.dragged = true;
    if (event.type === "pointermove" || event.type === "pointerdown") {
      if (video && !p.dragged) return;
      if (p.role === "move") move(dx, dy, p.radius);
      else if (dx || dy) {
        current._sendPointer(["m2", Math.round(dx * 2), Math.round(dy * 2), 0, 0], true);
        p.x = event.clientX; p.y = event.clientY;
      }
    } else {
      if (event.type === "pointerup" && video && !p.dragged) {
        current._calculateTouchCoordinates(event); // Includes letterboxing, DPR and remote desktop layout.
        for (const mask of [0, 1, 0]) current._sendPointer(["m", current.x, current.y, mask, 0], false);
      }
      if (p.role === "move") move(0, 0, p.radius);
      contacts.delete(event.pointerId);
    }
  }
  const listeners = ["pointerdown", "pointermove", "pointerup", "pointercancel", "lostpointercapture"];
  function suppress(event) { if (touch) { event.preventDefault(); event.stopImmediatePropagation(); } }
  const touchEvents = ["touchstart", "touchmove", "touchend", "touchcancel"];
  function useWindowedCapture(input) {
    if (!input) return;
    if (!input.ldWindowedCapture) {
      input.ldWindowedCapture = true;
      // Selkies' gaming mode couples pointer lock with fullscreen. Inside the
      // modal fullscreen is a separate parent control, and a cached injected
      // overlay may still reach the capture button through enterGamingMode.
      input.enterGamingMode = () => {
        const element = input.element;
        if (!input.inputAttached || !element) return;
        element.focus({ preventScroll: true });
        try {
          const request = element.requestPointerLock();
          if (request && typeof request.catch === "function") request.catch(() => {});
        } catch { /* The overlay stays available for another click. */ }
      };
    }
    const child = input.element?.ownerDocument?.defaultView;
    if (!child || child.ldWindowedCaptureKeys) return;
    child.ldWindowedCaptureKeys = true;
    child.addEventListener("keyup", event => {
      const active = child.webrtcInput, target = child.document.pointerLockElement;
      if (event.key === "Tab" && !event.shiftKey && !event.ctrlKey && !event.altKey && !event.metaKey
          && target && target === active?.element) {
        child.document.exitPointerLock();
      }
    }, true);
  }
  function bind() {
    const doc = frame.contentDocument, input = doc?.defaultView?.webrtcInput;
    useWindowedCapture(input);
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
  coarse.addEventListener("change", () => { if (!manual && coarse.matches) selectTouch(true); });
  frame.addEventListener("load", bind);
  let timer;
  paint();
  return {
    start() { bind(); clearInterval(timer); timer = setInterval(bind, 400); },
    stop() { clearInterval(timer); reset(); }
  };
}
