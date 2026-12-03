/* Use Selkies' input owner for capture; a second mouse listener would send motion twice. */
(() => {
  if (document.getElementById("ld-controls-hint")) return;
  const panel = document.createElement("div");
  panel.id = "ld-controls-hint";
  panel.className = "allow-native-input";
  panel.style.cssText = "position:fixed;top:10px;left:50%;transform:translateX(-50%);z-index:2147483647;max-width:90vw;background:rgba(5,10,16,.85);color:#f2f5f7;border:1px solid #78838d;border-radius:8px;padding:8px 12px;font:13px/1.35 system-ui,sans-serif;text-align:center;pointer-events:auto";
  const button = document.createElement("button");
  button.type = "button";
  button.textContent = "Activar ratón para jugar";
  button.disabled = true;
  button.style.cssText = "font:inherit;font-weight:600;background:#d7edc0;color:#172417;border:0;border-radius:5px;padding:8px 12px;cursor:pointer";
  const status = document.createElement("div");
  status.style.marginTop = "4px";
  status.textContent = "Conectando los controles…";
  panel.append(button, status);
  document.body.append(panel);

  let captureRequested = false;
  let captureError = "";
  // A direct session needs the same controller as the embedding modal.
  let install = window.installWindowedMouseCapture || window.parent?.installWindowedMouseCapture;
  if (!install) {
    const bridge = document.createElement("script");
    bridge.src = "/assets/tablet.js?v=inventory-touch4";
    bridge.onload = () => { install = window.installWindowedMouseCapture; refresh(); };
    document.head.append(bridge);
  }
  function refresh() {
    const input = window.webrtcInput;
    install?.(input);
    const ready = !!(input?.inputAttached && input.ldWindowedCapture && typeof input.element?.requestPointerLock === "function");
    // Fullscreen alone says nothing about whether motion is relative.
    const locked = !!(ready && document.pointerLockElement === input.element);
    button.hidden = locked;
    button.disabled = !ready;
    panel.style.pointerEvents = locked ? "none" : "auto";
    panel.style.opacity = locked ? ".65" : "1";
    if (locked) {
      captureRequested = false;
      captureError = "";
      status.textContent = "Ratón capturado · Flechas: moverse · Tab: inventario · Esc: liberar";
    } else if (!ready) {
      status.textContent = "Conectando los controles…";
    } else if (!window.isSecureContext) {
      button.disabled = true;
      status.textContent = "Abre la sesión con HTTPS para activar el ratón.";
    } else {
      status.textContent = captureError || (captureRequested
        ? "Activando el ratón…"
        : "Cuando estés en la partida, activa el ratón para girar la cámara.");
    }
  }

  // Keep the activation click and its key events out of the game.
  for (const type of ["pointerdown", "pointerup", "mousedown", "mouseup", "keydown", "keyup"]) {
    panel.addEventListener(type, event => event.stopPropagation());
  }
  button.addEventListener("click", async event => {
    event.stopPropagation();
    const input = window.webrtcInput;
    if (!input || !input.inputAttached) return;
    captureError = "";
    captureRequested = true;
    // Selkies already handles relative motion on pointerlockchange. Its
    // enterGamingMode() also requests fullscreen, which is a separate control.
    try {
      input.element.focus({ preventScroll: true });
      await input.enterGamingMode();
    } catch (error) {
      captureRequested = false;
      captureError = "No se pudo capturar el ratón. Prueba con Chrome o Edge.";
    }
    refresh();
    setTimeout(() => {
      if (captureRequested && document.pointerLockElement !== input.element) {
        captureRequested = false;
        captureError = "No se pudo capturar. Pulsa otra vez; permite la captura si el navegador la solicita.";
        refresh();
      }
    }, 2000);
  });
  document.addEventListener("pointerlockchange", refresh);
  document.addEventListener("fullscreenchange", refresh);
  // Selkies attaches/replaces its input after connecting and reconnecting.
  setInterval(refresh, 500);
  refresh();
})();
