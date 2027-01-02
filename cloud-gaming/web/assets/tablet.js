// Selkies composites the native cursor into the video while pointer-locked.
// Godot can therefore show its inventory cursor and capture it again without
// releasing the browser lock. Escape remains the browser's explicit release.
function installWindowedMouseCapture(input) {
  if (!input?.inputAttached || !input.element?.requestPointerLock) return;
  const doc = input.element.ownerDocument, win = doc.defaultView;
  // Both the modal and the direct session install this bridge. A reconnect
  // may keep the document and overlay but replace the Selkies input owner.
  const old = doc.ldMouseBinding;
  if (old?.input === input && old.element === input.element) return;
  old?.controller.abort();
  const controller = new win.AbortController();
  const options = {capture: true, signal: controller.signal};
  doc.ldMouseBinding = {input, element: input.element, controller};
  input.ldWindowedCapture = true;
  input.enterGamingMode = () => {
    input.element.focus({ preventScroll: true });
    return input.element.requestPointerLock();
  };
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
  let exitKeyAt = -Infinity;
  let locked = doc.pointerLockElement === input.element;
  const swallow = ["pointerdown", "pointerup", "mousedown", "mouseup", "click", "contextmenu"];
  for (const type of swallow) {
    win.addEventListener(type, event => {
      if (win.webrtcInput !== input || !input.inputAttached) return;
      if (type === "pointerdown") exitKeyAt = -Infinity;
      if (event.pointerType !== undefined) lastPointerType = event.pointerType || "mouse";
      if (event.pointerType === undefined ? lastPointerType !== "mouse" : event.pointerType !== "mouse") return;
      const gameSurface = event.target === input.element || input.element.contains(event.target);
      if (!gameSurface || doc.pointerLockElement === input.element) return;
      if (type === "pointerdown") capture();
      event.preventDefault();
      event.stopImmediatePropagation();
    }, options);
  }
  win.addEventListener("keydown", event => {
    if (win.webrtcInput !== input || event.repeat || editable(event.target)) return;
    exitKeyAt = event.key === "." && !event.shiftKey && !event.altKey && !event.ctrlKey && !event.metaKey
      ? win.performance.now() : -Infinity;
    if (event.key === "Escape") return;
    capture();
  }, options);
  // Some browsers swallow Esc to release pointer lock. Relay it only if
  // the exit shortcut was the last input, not on every unlock during play.
  doc.addEventListener("pointerlockchange", () => {
    const wasLocked = locked;
    locked = doc.pointerLockElement === input.element;
    if (wasLocked && !locked && win.webrtcInput === input && input.inputAttached &&
        win.performance.now() - exitKeyAt < 6000) {
      exitKeyAt = -Infinity;
      input._sendMomentaryKey?.(65307); // X11 Escape
    }
  }, options);
  // No automatic request without a gesture: it would steal every click from
  // the surrounding page controls and the session-start activation almost
  // never survives until the stream attaches.
}

// The remote game sees Linux, not the tablet. Reuse Selkies' coordinate
// transform, ordered buttons and keyboard heartbeat for both transports.
function installTabletControls(frame, toggleFullscreen) {
  const player = $("player"), mode = $("touch-mode"), deck = $("touch-deck"), tools = $("touch-tools");
  const actions = $("touch-actions"), more = $("more-actions"), layout = $("touch-layout"), speed = $("look-speed");
  const movePad = $("move-pad"), lookPad = $("look-pad"), hint = player.querySelector(".session-footer .hint");
  const coarse = matchMedia("(any-pointer: coarse)");
  let touch = navigator.maxTouchPoints > 0 || coarse.matches;
  let manual = false, current = null, surface = null, owner = null, running = false;
  // X11 keysyms. Keep pad directions independent of action buttons: changing
  // course must not release a held F, throttle or weapon.
  const SHIFT = 65505, UP = 65362, directions = [65361, UP, 65363, 65364];
  const holdKeys = { interact: 102, drop: 103, gauges: 122, rise: 32, descend: 65507,
    strafeLeft: 113, strafeRight: 101, brake: 32, handbrake: SHIFT };
  const tapKeys = { inventory: 65289, confirm: 65293, cancel: 65307, jump: 32, take: 'c', crouch: 'a',
    reload: 'r', craft: 'k', build: 'q', eat: 'm', flashlight: 'l', camouflage: 'e', shoulder: 'j', stow: 'h', sit: 's', sleep: 'd',
    camp: 'b', ignite: 'n', status: 'u', players: 'p', wolf: 'o', whistle: 'x', rotate: 'r',
    helm: 'e', anchor: 'g', trim: 'r', tow: 'y', galley: 'c', bridgeLight: 'l', searchlight: 'l',
    seats: 'g', camper: 'c', bed: 'b', trunk: 'k', fuel: 'r', headlights: 'l',
    exit: 'f', help: '0', chat: 65293 };
  const shifted = { sails: 'r', tender: 'j', fish: 'f', cabinLight: 'l' };
  const mouseButtons = { attack: 1, aim: 4 };
  const banks = {
    walk: ['sprint','crouch','jump','take', 'aim','attack','interact','reload'],
    road: ['brake','handbrake','headlights','trunk', 'seats','camper','bed','interact'],
    boat: ['helm','anchor','sails','gauges', 'aim','attack','interact','trim'],
    flight: ['strafeLeft','strafeRight','help','exit', 'rise','descend','aim','attack']
  };
  const extras = {
    walk: ['craft','eat','drink','sleep','flashlight','camouflage','stow','shoulder','drop','sit','camp','ignite','rotate','wheelUp','wheelDown','wolf','whistle'],
    road: ['fuel','help','view1','view2','view3','view4','view5','view6','wheelUp','wheelDown'],
    boat: ['bridgeLight','cabinLight','craft','galley','drink','sleep','fish','tow','tender','shoulder','stow','reload','help','wheelUp','wheelDown'],
    flight: ['searchlight','view1','view2','view3','view4','view5','view6','wheelUp','wheelDown']
  };
  const contacts = new Map(), held = new Set();
  let mask = 0;
  const key = (k, down) => current._sendKeyEvent(k, `ld-${k}`, down);
  function setKeys(next) {
    for (const k of held) if (!next.has(k)) key(k, false);
    for (const k of next) if (!held.has(k)) key(k, true);
    held.clear();
    next.forEach(k => held.add(k));
  }
  function syncButtons() {
    const next = new Set();
    let buttons = 0;
    for (const p of contacts.values()) {
      if (p.keys) p.keys.forEach(k => next.add(k));
      if (p.role in holdKeys) next.add(holdKeys[p.role]);
      buttons |= mouseButtons[p.role] || 0;
    }
    if (running && next.has(UP)) next.add(SHIFT);
    setKeys(next);
    if (mask !== buttons) {
      mask = buttons;
      current._sendPointer(["m2", 0, 0, mask, 0], false);
    }
  }
  function showActions(open) {
    actions.hidden = !open;
    more.setAttribute("aria-expanded", String(open));
    if (open) {
      $("options").open = false;
      actions.scrollTop = 0;
    }
  }
  function reset() {
    for (const p of contacts.values()) {
      clearTimeout(p.timer);
      p.target.classList.remove('held');
    }
    const dragging = [...contacts.values()].find(p => p.dragging);
    contacts.clear();
    running = false;
    // A detached transport may already reject sends. Don't carry an old
    // pointer, key or timer into the new stream if the last release fails.
    try {
      if (dragging) absolute(dragging.last, 0);
      syncButtons();
    } catch (error) {
      console.warn('Could not release disconnected stream input', error);
      held.clear();
      mask = 0;
    }
    deck.querySelector("[data-action=sprint]")?.setAttribute("aria-pressed", "false");
    movePad.style.removeProperty("--dx");
    movePad.style.removeProperty("--dy");
  }
  function makeButton(action, pad = false) {
    const b = document.createElement('button');
    b.dataset.action = action;
    if (action.startsWith('view')) {
      const label = document.createElement('span');
      label.dataset.i18n = 'view';
      label.textContent = t('view');
      b.append(label, ` ${action.slice(-1)}`);
    } else {
      b.dataset.i18n = action;
      b.textContent = t(action);
    }
    if (action === 'sprint') b.setAttribute('aria-pressed', 'false');
    if (action in holdKeys || action in mouseButtons) b.dataset.hold = '';
    if (pad || b.hasAttribute('data-hold')) {
      for (const type of listeners) b.addEventListener(type, pointer, {passive:false});
    }
    return b;
  }
  function renderLayout() {
    reset();
    const build = tools.querySelector('[data-action=build]');
    if (build) build.hidden = layout.value !== 'walk';
    deck.querySelectorAll('button').forEach(b => b.remove());
    banks[layout.value].forEach((action, i) => (i < 4 ? movePad : lookPad).parentNode.append(makeButton(action, true)));
    $('extra-actions').replaceChildren(...['cancel','confirm','chat',...extras[layout.value],'status','players'].map(action => makeButton(action)));
    paint();
  }
  function paint() {
    mode.setAttribute("aria-pressed", String(touch));
    deck.hidden = tools.hidden = !touch;
    player.classList.toggle('touch', touch);
    player.parentNode.classList.toggle('touch', touch);
    $('focus-view').hidden = !touch || document.fullscreenEnabled;
    hint.dataset.i18n = touch ? (current ? "touchHint" : "touchWaiting") : "hint";
    hint.textContent = t(hint.dataset.i18n);
    for (const b of player.querySelectorAll("[data-action]")) b.disabled = !current;
    owner?.documentElement.classList.toggle("ld-tablet", touch);
  }
  function selectTouch(value) {
    if (touch === value) return;
    reset();
    showActions(false);
    setFocusView(false);
    touch = value;
    paint();
  }
  function detect(event) {
    if (!manual && (event.pointerType === "touch" || event.pointerType === "pen")) selectTouch(true);
  }
  mode.onclick = () => { manual = true; selectTouch(!touch); };
  function setFocusView(enabled) {
    player.classList.toggle('focus-view', enabled);
    const button = $('focus-view');
    button.setAttribute('aria-pressed', String(enabled));
    button.dataset.i18n = enabled ? 'normalView' : 'focusView';
    button.textContent = t(button.dataset.i18n);
  }
  $('focus-view').onclick = () => {
    reset();
    setFocusView(!player.classList.contains('focus-view'));
  };
  layout.onchange = () => { renderLayout(); showActions(false); };
  const savedSpeed = Number(localStorage.getItem('ldcloud-look-speed'));
  if (savedSpeed >= 1 && savedSpeed <= 8) speed.value = String(savedSpeed);
  speed.onchange = () => localStorage.setItem('ldcloud-look-speed', speed.value);
  more.onclick = () => { reset(); showActions(actions.hidden); };
  $('close-actions').onclick = () => { reset(); showActions(false); };
  $('options').addEventListener('toggle', () => {
    if ($('options').open) { reset(); showActions(false); }
  });
  function move(p, dx, dy) {
    const radius = p.radius;
    const limit = Math.max(radius, Math.hypot(dx, dy));
    movePad.style.setProperty("--dx", `${radius * .55 * dx / limit}px`);
    movePad.style.setProperty("--dy", `${radius * .55 * dy / limit}px`);
    p.keys = directions.filter((k, i) => [-dx, -dy, dx, dy][i] > limit * (held.has(k) ? .12 : .22));
    syncButtons();
  }
  // Focus the actual Selkies text relay *during* the user's gesture. A
  // delayed postMessage alone cannot raise the soft keyboard on some phones.
  function keyboard() {
    const field = current.keyboardInputAssist || owner.getElementById('keyboard-input-assist');
    if (!field) {
      $('stream-status').textContent = t('keyboardMissing');
      return;
    }
    const vk = owner.defaultView.navigator.virtualKeyboard;
    field.value = '';
    field.removeAttribute('aria-hidden');
    field.focus({preventScroll:true});
    if (vk?.show) {
      try { vk.show(); } catch { /* Focus alone raises the keyboard on phones. */ }
    }
    field.addEventListener('blur', () => {
      field.setAttribute('aria-hidden', 'true');
      if (field.getAttribute('virtualkeyboardpolicy') === 'manual') {
        try { vk?.hide?.(); } catch { /* Already hidden. */ }
      }
    }, {once:true});
  }
  function wheel(up) {
    // Selkies: bits 4/3 pulse up/down. Buttons travel on the ordered channel.
    current._sendPointer(['m2', 0, 0, mask | (up ? 16 : 8), 1], false);
    current._sendPointer(['m2', 0, 0, mask, 1], false);
  }
  function activate(button) {
    const action = button.dataset.action;
    if (!current?.inputAttached || !touch || !action) return;
    if (action === 'sprint') {
      running = !running;
      button.setAttribute('aria-pressed', String(running));
      syncButtons();
      return;
    }
    if (actions.contains(button) || tools.contains(button)) {
      reset();
      showActions(false);
    }
    if (action === 'wheelUp' || action === 'wheelDown') return wheel(action === 'wheelUp');
    if (action === 'keyboard') return keyboard();
    if (action in mouseButtons || action === 'drink') {
      current._sendPointer(['m2', 0, 0, mask | (mouseButtons[action] || 4), 0], false);
      current._sendPointer(['m2', 0, 0, mask, 0], false);
      return;
    }
    const k = action.startsWith('view') ? action.slice(-1) : shifted[action] ?? tapKeys[action] ?? holdKeys[action];
    const shift = action in shifted && !held.has(SHIFT);
    if (shift) key(SHIFT, true);
    current._sendMomentaryKey(typeof k === 'string' ? k.charCodeAt(0) : k);
    if (shift) key(SHIFT, false);
    if (action === 'chat') keyboard();
  }
  player.addEventListener('click', event => {
    const button = event.target.closest('[data-action]');
    // A keyboard/assistive click has no pointerdown. Never replay a real
    // button press from the click the browser synthesizes after pointerup.
    if (!button) return;
    if ((event.detail || event.pointerType) && (deck.contains(button) || button.hasAttribute('data-hold'))) return;
    activate(button);
  });
  function absolute(point, buttons) {
    current._calculateTouchCoordinates(point); // Includes the stream's DPR, scaling and letterbox.
    current._sendPointer(['m', current.x, current.y, buttons, 0], false);
  }
  function beginUI(p) {
    if (owner.activeElement?.id === 'keyboard-input-assist') owner.activeElement.blur();
    if (contacts.size === 2) {
      for (const finger of contacts.values()) {
        clearTimeout(finger.timer);
        finger.scroll = true;
      }
      absolute(contacts.values().next().value.last, 0); // Scroll the first finger's column.
      return;
    }
    // Delay the left press until we know it isn't a context menu or scroll.
    // Sending it on contact would also activate the item underneath the menu.
    p.timer = setTimeout(() => {
      if (!current?.inputAttached) return;
      p.context = true;
      absolute(p.last, 4);
      absolute(p.last, 0);
    }, 480);
  }
  function updateUI(p, event) {
    if (p.context) return;
    if (p.scroll) {
      // Follow only the first finger: a two-finger swipe should not scroll twice.
      if (contacts.size === 2 && contacts.values().next().value === p && event.type === 'pointermove') {
        p.fy += event.clientY - p.last.clientY;
        if (Math.abs(p.fy) >= 36) {
          wheel(p.fy > 0);
          p.fy %= 36;
        }
        p.last = event;
      }
      return;
    }
    if (event.type === 'pointermove') {
      if (!p.dragging) {
        if (Math.hypot(event.clientX - p.x, event.clientY - p.y) < 6) return;
        clearTimeout(p.timer);
        p.dragging = true;
        absolute(p.last, 1); // Begin at the item, not where the drag crossed its threshold.
      }
      p.last = event;
      absolute(event, 1);
    } else {
      clearTimeout(p.timer);
      const up = event.type === 'pointerup';
      if (up && !p.dragging) absolute(p.last, 1);
      if (up || p.dragging) absolute(up && p.dragging ? event : p.last, 0);
    }
  }
  function pointer(event) {
    const target = event.currentTarget, video = target === surface, start = event.type === 'pointerdown';
    if (video && event.pointerType === 'mouse') return;
    if (start) detect(event);
    if (!touch || !current) return;
    if (!current.inputAttached) { reset(); return; }
    event.preventDefault();
    event.stopImmediatePropagation();
    const id = event.pointerId;
    if (start) {
      if (event.button !== 0 || contacts.has(id)) return;
      if (!actions.hidden && !actions.contains(target)) { showActions(false); return; }
      const role = video ? 'ui' : target === movePad ? 'move' : target === lookPad ? 'look' : target.dataset.action;
      // UI gestures own the absolute cursor exclusively. Never combine them
      // with relative camera deltas, a held attack or another drag.
      for (const other of contacts.values()) {
        if (video ? other.role !== 'ui' || other.context || other.dragging || contacts.size >= 2
                  : other.role === 'ui' || other.role === role) return;
      }
      if (target.dataset.action && !target.hasAttribute('data-hold')) {
        activate(target); // Works even for a second finger while the stick is held.
        return;
      }
      const box = target.getBoundingClientRect(), pad = role === 'move';
      // The OS can take over a bezel gesture between pointerdown and capture.
      try { target.setPointerCapture(id); } catch { return; }
      const p = {role, target, last:event, x:pad ? box.left + box.width / 2 : event.clientX,
        y:pad ? box.top + box.height / 2 : event.clientY, radius:box.height / 2, fx:0, fy:0};
      contacts.set(id, p);
      if (video) return beginUI(p);
      target.classList.add('held');
      if (pad) move(p, event.clientX - p.x, event.clientY - p.y);
      else syncButtons();
      return;
    }
    const p = contacts.get(id);
    if (!p || p.target !== target) return;
    if (video) updateUI(p, event);
    if (event.type !== 'pointermove') {
      contacts.delete(id);
      target.classList.remove('held');
      if (p.role === 'move') {
        movePad.style.removeProperty('--dx');
        movePad.style.removeProperty('--dy');
      }
      syncButtons();
      if (actions.contains(target)) showActions(false);
    } else if (p.role === 'move') move(p, event.clientX - p.x, event.clientY - p.y);
    else if (p.role === 'look' || p.role in mouseButtons || p.role === 'drop') {
      // Drag on fire/aim itself to keep the other thumb free for movement.
      p.fx += (event.clientX - p.x) * speed.valueAsNumber;
      p.fy += (event.clientY - p.y) * speed.valueAsNumber;
      const x = Math.trunc(p.fx), y = Math.trunc(p.fy);
      if (x || y) current._sendPointer(['m2', x, y, mask, 0], true);
      p.fx -= x; p.fy -= y;
      p.x = event.clientX; p.y = event.clientY;
    }
  }
  const listeners = ["pointerdown", "pointermove", "pointerup", "pointercancel", "lostpointercapture"];
  function suppress(event) { if (touch) { event.preventDefault(); event.stopImmediatePropagation(); } }
  const touchEvents = ["touchstart", "touchmove", "touchend", "touchcancel", "contextmenu"];
  let active = false, timer;
  function bind() {
    const doc = active ? frame.contentDocument : null, input = doc?.defaultView?.webrtcInput;
    installWindowedMouseCapture(input);
    const ready = input?.inputAttached && input.element &&
      ["_calculateTouchCoordinates", "_sendPointer", "_sendKeyEvent", "_sendMomentaryKey"].every(k => typeof input[k] === "function");
    if (doc?.head && doc !== owner) {
      owner = doc;
      const style = doc.createElement("style");
      style.textContent = `.ld-tablet #ld-controls-hint,
        .ld-tablet [data-virtual-keyboard-button]{display:none!important}
        .ld-tablet #overlayInput{-webkit-touch-callout:none;user-select:none}`;
      doc.head.append(style);
      paint();
    }
    if (!doc) owner = null;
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
  window.addEventListener('pagehide', reset);
  window.addEventListener("blur", () => setTimeout(() => { if (!document.hasFocus()) reset(); }, 0));
  window.addEventListener("resize", reset);
  document.addEventListener('fullscreenchange', reset);
  coarse.addEventListener?.("change", () => { if (!manual && coarse.matches) selectTouch(true); });
  frame.addEventListener("load", bind);
  renderLayout();
  return {
    reset,
    start() { active = true; bind(); clearInterval(timer); timer = setInterval(bind, 400); },
    stop() { active = false; clearInterval(timer); reset(); showActions(false); setFocusView(false); bind(); }
  };
}
