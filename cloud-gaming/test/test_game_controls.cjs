// Run with CLOUD_PLAY_URL, CLOUD_TEST_DIR and puppeteer-core on NODE_PATH.
// CLOUD_LOCAL_CONTROLS=1 tests the local overlay against the running Selkies.
// This checks browser capture and the wire, not the state of the game's world.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const puppeteer = require("puppeteer-core");
const wait = ms => new Promise(resolve => setTimeout(resolve, ms));

(async () => {
  const url = process.env.CLOUD_PLAY_URL || (process.env.CLOUD_SESSION_FILE
    && JSON.parse(fs.readFileSync(process.env.CLOUD_SESSION_FILE, "utf8")).url);
  const out = process.env.CLOUD_TEST_DIR;
  assert(url && out, "Set CLOUD_PLAY_URL and CLOUD_TEST_DIR (an existing scratch directory)");
  assert(fs.statSync(out).isDirectory());
  const browser = await puppeteer.launch({
    executablePath: process.env.CHROME_PATH || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    headless: true,
    userDataDir: path.join(out, "chrome"),
    defaultViewport: { width: 1280, height: 720 },
    args: ["--no-first-run", "--disable-background-networking"],
  });
  try {
    const page = await browser.newPage();
    if (process.env.CLOUD_COOKIES_FILE) {
      await page.setCookie(...JSON.parse(fs.readFileSync(process.env.CLOUD_COOKIES_FILE,"utf8")));
    }
    if (process.env.CLOUD_LOCAL_CONTROLS === "1") {
      await page.setRequestInterception(true);
      page.on("request", request => {
        const name = path.basename(new URL(request.url()).pathname);
        if (["game-controls.js", "tablet.js"].includes(name)) {
          return request.respond({contentType:"application/javascript", body:fs.readFileSync(path.join(__dirname,"../web/assets",name),"utf8")});
        }
        request.continue();
      });
    }
    let frames = [];
    const transports = new Set();
    function recordInput(data, transport) {
      if (/^m2?,/.test(data)) {
        frames.push(data);
        transports.add(transport);
      }
    }
    await page.exposeFunction("__ldRecordControlInput", data => recordInput(data, "webrtc"));
    await page.evaluateOnNewDocument(() => {
      if (typeof RTCDataChannel === "undefined") return;
      const send = RTCDataChannel.prototype.send;
      RTCDataChannel.prototype.send = function(data) {
        let text = data;
        if (data instanceof ArrayBuffer || ArrayBuffer.isView(data)) {
          text = new TextDecoder().decode(data);
        }
        if (typeof text === "string" && /^m2?,/.test(text)) {
          window.__ldRecordControlInput(text).catch(() => {});
        }
        return send.call(this, data);
      };
    });
    async function watchSocket(client) {
      client.on("Network.webSocketFrameSent", event => {
        const data = event.response.opcode === 2
          ? Buffer.from(event.response.payloadData, "base64").toString("utf8")
          : event.response.payloadData;
        recordInput(data, "websocket");
      });
      await client.send("Network.enable");
    }
    // Current Selkies holds its socket in a worker, with a main-thread fallback.
    page.on("workercreated", worker => watchSocket(worker.client).catch(() => {}));
    await watchSocket(await page.createCDPSession());
    page.on("pageerror", error => console.error("pageerror:", error.message));
    for (let attempt = 0; attempt < 15; attempt++) {
      const response = await page.goto(url, { waitUntil: "domcontentloaded", timeout: 30000 });
      if (response.status() === 200) break;
      assert(response.status() >= 500 && attempt < 14, `Session HTTP ${response.status()}`);
      await wait(1000); // A restarted container can precede its HTTP listener.
    }
    await page.waitForFunction(() => window.webrtcInput?.inputAttached, { timeout: 30000 });
    if (process.env.CLOUD_LOCAL_CONTROLS === "1" && !await page.$("#ld-controls-hint")) {
      await page.addScriptTag({path:path.join(__dirname,"../web/assets/tablet.js")});
      await page.addScriptTag({path:path.join(__dirname,"../web/assets/game-controls.js")});
    }
    await wait(2500);
    console.log("initial", await page.evaluate(() => ({
      locked: !!document.pointerLockElement,
      gaming: window.webrtcInput.gamingMode,
      raw: window.webrtcInput.constructor.rawPointerMotion,
      inputElement: window.webrtcInput.element.id,
      trackpad: window.webrtcInput._trackpadMode,
    })));
    await page.waitForSelector("#ld-controls-hint button:enabled");
    await page.screenshot({ path: path.join(out, "before.png") });
    const activation = await page.$eval("#ld-controls-hint button", button => {
      const box = button.getBoundingClientRect();
      return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
    });
    frames = [];
    await page.click("#ld-controls-hint button");
    await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element
      && !document.fullscreenElement, { timeout: 10000 });
    assert(!frames.some(frame => Number(frame.split(",")[3]) !== 0), "capture click leaked a button into the game");
    console.log("capture: OK; no game click");
    await wait(500);
    frames = [];
    // Cross the viewport edge repeatedly while locked.
    for (let dx = 20; dx <= 1000; dx += 20) {
      await page.mouse.move(activation.x + dx, activation.y);
      await wait(20);
    }
    await wait(700);
    const relative = frames.filter(frame => frame.startsWith("m2,"));
    assert(relative.length > 10, "relative mouse motion missing");
    assert(!frames.some(frame => frame.startsWith("m,")), "absolute motion while captured");
    const dx = relative.reduce((total, frame) => total + Number(frame.split(",")[1]), 0);
    assert(dx > 500, `movement stopped at the viewport edge: ${dx}`);
    console.log("relative motion", { transports: [...transports], messages: relative.length, dx, last: relative.slice(-3) });
    await page.screenshot({ path: path.join(out, "after-turn.png") });
    async function release() {
      if (!await page.evaluate(() => window.webrtcInput.gamingMode || !!document.pointerLockElement)) return;
      await page.evaluate(() => document.exitPointerLock());
      await page.waitForFunction(() => !document.pointerLockElement && !document.fullscreenElement);
    }
    // Back-to-back synthetic Tab events can land in one game tick and
    // leave the native inventory open for the next controller.
    await page.keyboard.press("Tab", {delay: 60});
    await wait(350);
    assert(await page.evaluate(() => document.pointerLockElement === window.webrtcInput.element), "inventory released browser capture");
    await page.keyboard.press("Tab", {delay: 60});
    await wait(350);
    assert(await page.evaluate(() => document.pointerLockElement === window.webrtcInput.element), "inventory close lost capture");
    console.log("inventory Tab cycle: browser capture retained");
    await release();
    await page.waitForFunction(() => !document.pointerLockElement && !document.fullscreenElement);
    await page.waitForFunction(() => !document.querySelector("#ld-controls-hint button").hidden);
    frames = [];
    await page.mouse.move(300, 400);
    await page.mouse.move(450, 430);
    await wait(300);
    assert(frames.some(frame => frame.startsWith("m,")), "absolute pointer did not return");
    console.log("release: OK; absolute pointer restored");
    // The first gesture aimed at the image captures the mouse by itself.
    frames = [];
    await page.mouse.click(640, 360);
    await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element, { timeout: 10000 });
    assert(!frames.some(frame => Number(frame.split(",")[3]) !== 0), "image capture click leaked a button into the game");
    console.log("image click capture: OK; no game click");
    await release();
    // A game key press does the same without consuming the key.
    await page.evaluate(() => window.webrtcInput.element.focus());
    frames = [];
    await page.keyboard.press("w");
    await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element, { timeout: 10000 });
    console.log("key capture: OK");
    await release();
    await page.click("#ld-controls-hint button");
    await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element);
    console.log("recapture: OK");
    await release();
    // A refused browser capture must never claim that the mouse is captured.
    await page.evaluate(() => { window.webrtcInput.element.requestPointerLock = () => {}; });
    await page.click("#ld-controls-hint button");
    await page.waitForFunction(() => document.getElementById("ld-controls-hint").textContent.includes("No se pudo capturar"));
    console.log("refused capture feedback: OK");
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
