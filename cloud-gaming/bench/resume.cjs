// Two clean browser contexts share an account created only in the private fixture.
const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { randomUUID } = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { chromium } = require("playwright");
const { instrument } = require("./browser.cjs");
const options = JSON.parse(fs.readFileSync(0, "utf8"));
const origin = `http://127.0.0.1:${options.slots[0].port}`;
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

async function waitFor(context, phase) {
  const until = performance.now() + (["ready", "serving"].includes(phase) ? 400000 : 45000);
  while (!(await (await context.request.get("/qa/ready")).json())[phase]) {
    assert(performance.now() < until, `Timed out waiting for ${phase}`);
    await sleep(1000);
  }
}

function findSurface() {
  window.gameSurface = () => [...document.querySelectorAll("video, #videoWorkerCanvas, #videoCanvas")].find(v =>
    v.getClientRects().length && getComputedStyle(v).visibility === "visible" && (v instanceof HTMLVideoElement
      ? v.readyState >= 2 && v.videoWidth === 1280 && v.videoHeight === 720
      : v.width === 1280 && v.height === 720));
}

// Wait for the actual 720p controls, not a browser overlay or a server tick.
function nativeScreen(phase) {
  const surface = gameSurface();
  if (!surface) return false;
  const canvas = document.createElement("canvas");
  canvas.width = 1280;
  canvas.height = 720;
  const ctx = canvas.getContext("2d", {willReadFrequently: true});
  ctx.drawImage(surface, 0, 0);
  function bright(x, y, width, height) {
    const data = ctx.getImageData(x, y, width, height).data;
    let count = 0;
    for (let i = 0; i < data.length; i += 4)
      if (data[i] > 155 && data[i+1] > 155 && data[i+2] > 155) count++;
    return count;
  }
  if (phase === "leaving" || phase === "cancelled") {
    // The yellow Godot countdown, not the browser's pointer-lock overlay.
    const data = ctx.getImageData(390, 130, 500, 50).data;
    let yellow = 0;
    for (let i = 0; i < data.length; i += 4)
      if (data[i] > 190 && data[i+1] > 155 && data[i+2] < 135) yellow++;
    return (yellow > 300) === (phase === "leaving") && bright(22, 666, 693, 38) > 300;
  }
  if (phase === "world" || phase === "inventory" || phase === "construction") {
    // At night the inventory and the landscape are both dark. Look for the
    // three column headings and the blank strip below the equipment heading.
    const inventory = bright(30, 125, 250, 26) > 150 && bright(343, 125, 302, 26) > 400
      && bright(690, 125, 293, 26) > 300 && bright(343, 149, 301, 25) < 50;
    // Both the field manual and the world show the status strip. Look for
    // the title, empty space to its right and row of six section tabs.
    const manual = bright(185, 108, 235, 29) > 300 && bright(440, 102, 420, 30) < 60
      && bright(187, 152, 902, 31) > 400;
    if (inventory !== (phase === "inventory") || manual !== (phase === "construction")
        || bright(22, 666, 693, 38) < 300) return false;
    return surface instanceof HTMLVideoElement ? "video" : surface.id;
  }
  // The focused text field has two long, light horizontal edges.
  const prompt = bright(500, 314, 280, 24) > 220 && bright(500, 356, 280, 20) > 220;
  if (phase === "name") return prompt;
  if (phase === "confirmed") return !prompt;
  return !prompt && bright(85, 40, 312, 72) > 1200 && bright(174, 562, 155, 42) > 130;
}

async function landing(context, checkBacklog = false) {
  const page = await context.newPage();
  // The SSH bootstrap ships text only. Serve the unmodified artwork locally.
  await page.route("**/assets/lastday-splash.png*", route =>
    route.fulfill({path: path.join(__dirname, "../web/assets/lastday-splash.png")}));
  if (options.reconnect === "webrtc")
    await page.addInitScript(instrument, {h264_only: options.h264_only, check_backlog: checkBacklog});
  await page.goto("/");
  return page;
}

// Change only the first receiver. Do not clear the target from the test or
// synthesize timestamps: success requires actual low-delay frames at 720p.
async function checkBacklog(page, frame, sid) {
  const check = async late => {
    const handle = await frame.waitForFunction(delayed => {
      const video = window.visibleVideo?.();
      if (!video || video.videoHeight !== 720) return;
      if (window.observedVideo !== video) {
        window.observedVideo = video;
        window.lag = [];
        video.requestVideoFrameCallback(function sample(_now, meta) {
          if (window.observedVideo !== video) return;
          if (meta.receiveTime > 0) {
            window.lag.push(meta.expectedDisplayTime - meta.receiveTime);
            if (window.lag.length > 15) window.lag.shift();
          }
          video.requestVideoFrameCallback(sample);
        });
      }
      if (window.lag.length < 15) return;
      const ms = [...window.lag].sort((a,b) => a-b)[7];
      if (delayed ? ms > 750 : ms >= 0 && ms < 100) return ms;
    }, late, {timeout:20000}).catch(() => {
      throw Error(late ? "No measured backlog on the receiver" : "Video did not catch up");
    });
    return handle.jsonValue();
  };
  await frame.evaluate(() => {
    const send = RTCDataChannel.prototype.send;
    RTCDataChannel.prototype.send = function(data) {
      const result = send.call(this, data);
      if (data === "START_VIDEO") {
        window.refreshSent = true;
        RTCDataChannel.prototype.send = send;
      }
      return result;
    };
    if (!window.videoReceiver || !("jitterBufferTarget" in videoReceiver)) throw Error("No controllable video receiver");
    videoReceiver.jitterBufferTarget = 1100;
  });
  const lateMs = await check(true);
  const start = performance.now();
  const before = await frame.evaluate(async () => (await sample()).keyframes);
  await frame.waitForFunction(() => window.refreshSent, null, {timeout: 8000});
  const requestMs = performance.now() - start;
  await frame.waitForFunction(async n => (await sample()).keyframes > n, before, {polling: 100, timeout: 2800});
  const keyframeMs = performance.now() - start;
  const liveMs = await check(false);
  const recoveryMs = performance.now() - start;
  const saved = await page.evaluate(() => JSON.parse(sessionStorage.getItem("ldcloud-session")));
  assert(saved.id === sid && !saved.auto && saved.height === 720);
  await page.waitForFunction(() => document.querySelector("#stream").contentWindow.webrtcInput?.inputAttached);
  const recovered = await frame.evaluate(() => sample());
  assert.equal(recovered.height, 720);
  assert.deepEqual([recovered.local, recovered.protocol, recovered.remote], ["host", "udp", "host"]);
  return {lateMs, requestMs, keyframeMs, liveMs, recoveryMs};
}

async function play(context, data) {
  const page = await landing(context, options.check_backlog);
  let creates = 0;
  page.on("request", r => { if (r.url() === origin + "/api/session" && r.method() === "POST") creates++; });
  await page.click("#account-switch");
  await page.fill("#account-username", data.username);
  await page.fill("#account-password", data.password);
  await page.click("#account-submit");
  await page.waitForSelector("#play:visible");
  const profile = options.fps === 30 ? "bajo" : `fluido${options.fps}`;
  await page.selectOption("#stream-profile", profile);
  const created = page.waitForResponse(r => r.url() === origin + "/api/session" && r.request().method() === "POST");
  const webPlay = performance.now();
  await page.click("#play");
  const {session} = await (await created).json();
  assert.equal(session?.profile, profile);
  assert.equal(session.fps, options.fps);
  await page.waitForFunction(mode => {
    const child = document.querySelector("#stream").contentWindow;
    return child.stream_client?.transport === mode && child.webrtcInput?.inputAttached;
  }, options.reconnect, {timeout: 60000});
  await waitFor(context, "serving");
  const frame = await (await page.waitForSelector("#stream")).contentFrame();
  const tap = async (u, v) => {
    const box = await page.locator("#stream").boundingBox();
    await page.touchscreen.tap(box.x + box.width * u, box.y + box.height * v);
  };
  async function screen(phase) {
    await frame.waitForFunction(nativeScreen, phase, {timeout: 20000, polling: 150})
      .catch(() => { throw Error(`Native screen timeout: ${phase}`); });
  }
  let startPlay, nameMs;
  try {
    await screen("play");
    startPlay = performance.now();
    await tap(.2, .8);
    await screen("name");
    nameMs = performance.now() - startPlay;
    await tap(.45, .55);
    await screen("confirmed");
    await waitFor(context, "ready");
  } catch (error) {
    if (process.env.LD_QA_FAILURE_IMAGE) {
      const png = await page.locator("#stream").screenshot({timeout: 2500});
      fs.writeFileSync(process.env.LD_QA_FAILURE_IMAGE, png, {mode: 0o600, flag: "wx"});
    }
    throw error;
  }
  const control = performance.now();
  const entry = {nameMs, playToControlMs: control - startPlay, webPlayToControlMs: control - webPlay};
  const move = await page.locator("#move-pad").boundingBox();
  const cdp = await context.newCDPSession(page);
  await page.tap("[data-action=sprint]");
  await cdp.send("Input.dispatchTouchEvent", {type: "touchStart",
    touchPoints: [{x: move.x + move.width / 2, y: move.y + move.height * .12}]});
  await sleep(1500);
  await cdp.send("Input.dispatchTouchEvent", {type: "touchEnd", touchPoints: []});
  await screen("world");
  await page.tap("[data-action=build]");
  await screen("construction");
  await page.tap("[data-action=build]");
  await screen("world");
  if (options.reconnect === "websockets") {
    const status = await page.textContent("#stream-status");
    assert(status.includes("WebSocket"));
    return {session, status, entry};
  }
  await frame.evaluate(() => {
    const video = visibleVideo();
    function count(now, metadata) {
      window.shown = metadata.presentedFrames;
      video.requestVideoFrameCallback(count);
    }
    video.requestVideoFrameCallback(count);
  });
  await frame.waitForFunction(() => window.shown > 0);
  const start = await frame.evaluate(() => sample());
  await sleep(20000);
  const end = await frame.evaluate(() => sample());
  const status = await page.textContent("#stream-status");
  assert(status.includes("WebRTC") && /\d+ FPS/.test(status));
  for (const sample of [start, end])
    assert.deepEqual([sample.local, sample.protocol, sample.remote], ["host", "udp", "host"]);
  assert(end.presented > start.presented && end.decoded > start.decoded && end.codec === start.codec);
  assert.equal(end.width, 1280);
  assert.equal(end.height, 720);
  if (options.h264_only) assert.equal(end.codec.toLowerCase(), "video/h264");
  const negotiation = options.h264_only ? await frame.evaluate(() => window.codecProbe) : undefined;
  const backlog = options.check_backlog ? await checkBacklog(page, frame, session.id) : undefined;
  assert.equal(creates, 1, "video recovery must not request another game");
  return {session, status, entry, video: {backlog, negotiation, codec: end.codec, decoder: end.decoder_type, encoder: end.encoder,
    decoded_fps: 1000 * (end.decoded - start.decoded) / (end.ms - start.ms),
    presented_fps: 1000 * (end.presented - start.presented) / (end.ms - start.ms),
    drops: end.dropped - start.dropped, freezes: end.freezes - start.freezes}};
}

// The scripted camera turns continuously, unlike a stationary survivor.
function movingPicture() {
  const surface = gameSurface();
  if (!surface) return false;
  const sample = document.createElement("canvas");
  sample.width = 32;
  sample.height = 18;
  const ctx = sample.getContext("2d", {willReadFrequently: true});
  ctx.drawImage(surface, 0, 0, sample.width, sample.height);
  const bytes = ctx.getImageData(0, 0, sample.width, sample.height).data;
  if (!bytes.some((v, i) => i % 4 !== 3 && v > 50)) return false;
  if (window.firstImage?.surface !== surface) window.firstImage = {surface, bytes};
  if (!bytes.some((v, i) => Math.abs(v - window.firstImage.bytes[i]) > 12)) return false;
  return surface instanceof HTMLVideoElement ? "video" : surface.id;
}

async function open(context, survivor) {
  const start = performance.now();
  const response = await context.request.post("/api/session", {data: {profile: "bajo"}});
  assert(response.ok(), `Session HTTP ${response.status()}`);
  const {session, resumed} = await response.json();
  if (survivor) {
    assert(resumed);
    assert.equal(session.id, survivor.id);
    assert.equal(session.player_id, survivor.player_id);
    assert.equal(session.fps, survivor.fps);
  }
  const page = await context.newPage();
  await page.goto(`/s/${session.id}/`, {waitUntil: "domcontentloaded", timeout: 48000});
  await page.waitForFunction(mode => window.stream_client?.transport === mode &&
    window.webrtcInput?.inputAttached, options.reconnect, {timeout: 45000});
  const inputMs = performance.now() - start;
  let firstFrameMs, videoMs, sink;
  async function waitPicture(phase) {
    try {
      const timeout = phase === "leaving" || phase === "cancelled" ? 2000 : 30000;
      const handle = await page.waitForFunction(options.world ? nativeScreen : movingPicture, phase, {timeout});
      return await handle.jsonValue();
    } catch (error) {
      console.error("No picture:", phase, await page.evaluate(() => ({
        fps: window.fps, codec: window.stream_client?.codec, attached: window.webrtcInput?.inputAttached,
        surfaces: [...document.querySelectorAll("video, #videoWorkerCanvas, #videoCanvas")].map(v =>
          [v.tagName, v.videoWidth ?? v.width, v.videoHeight ?? v.height, v.getClientRects().length])
      })));
      if (process.env.LD_QA_FAILURE_IMAGE)
        fs.writeFileSync(process.env.LD_QA_FAILURE_IMAGE, await page.screenshot(), {mode: 0o600, flag: "wx"});
      throw error;
    }
  }
  if (survivor) {
    sink = await waitPicture(options.world ? "world" : "turn");
    if (options.world) firstFrameMs = performance.now() - start;
    else videoMs = performance.now() - start;
  }
  await page.click("#ld-controls-hint button:enabled");
  await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element);
  const lockMs = performance.now() - start;
  if (survivor && options.world) {
    // A first picture alone may just be the desktop left behind at disconnect.
    await page.keyboard.press("Tab", {delay: 50});
    await waitPicture("inventory");
    videoMs = performance.now() - start;
    await page.keyboard.press("Tab", {delay: 50});
    await waitPicture("world");
    await page.keyboard.press(".", {delay: 50});
    await waitPicture("leaving");
    // Simulate Chrome consuming Esc. No other key may reach the game until
    // we see the countdown disappear, well before it would have expired.
    await page.evaluate(() => document.exitPointerLock());
    await waitPicture("cancelled");
    await page.keyboard.press("Shift+q", {delay: 50});
    await waitPicture("construction");
    await page.keyboard.press("k", {delay: 50});
    await waitPicture("world");
    assert(await page.evaluate(() => document.pointerLockElement === window.webrtcInput.element));
  }
  return {session, inputMs, firstFrameMs, videoMs, sink, lockMs};
}

async function measure() {
  const browser = await chromium.launch({executablePath: process.env.CHROME_BIN,
    args: ["--autoplay-policy=no-user-gesture-required", "--disable-background-networking"]});
  const settings = {baseURL: origin, viewport: {width: 1280, height: 720}};
  const data = {username: "qa-survivor", password: randomUUID()};
  const errors = [];
  const onError = event => errors.push(event.error().name);
  try {
    const first = await browser.newContext(options.world
      ? {baseURL: origin, viewport: {width: 1600, height: 1100}, hasTouch: true} : settings);
    first.on("weberror", onError);
    let initial;
    if (options.world) {
      await first.addInitScript(findSurface);
      initial = await play(first, data);
    } else {
      await first.request.get("/api/status");
      assert((await first.request.post("/api/account/register", {data})).ok());
      initial = await open(first);
      await waitFor(first, "ready");
    }
    // Close the page, not just the video element. Keep only the HTTP context
    // until the host has actually sampled the disconnected game after grace.
    await waitFor(first, "connected");
    await first.pages()[0].close();
    await waitFor(first, "standby");
    await first.close();
    const second = await browser.newContext(settings);
    second.on("weberror", onError);
    await second.addInitScript(findSurface);
    assert((await second.request.post("/api/account/login", {data})).ok());
    const {session, status, video, entry} = initial;
    const {inputMs, firstFrameMs, videoMs, lockMs, sink} = await open(second, session);
    await waitFor(second, "resumed");
    const cookies = path.join(options.scratch, "test.json");
    fs.writeFileSync(cookies, JSON.stringify(await second.cookies()), {mode: 0o600, flag: "wx"});
    await second.pages()[0].close();
    const controls = execFileSync(process.execPath, [path.join(__dirname, "../test/test_game_controls.cjs")], {
      timeout: 90000, encoding: "utf8",
      env: {...process.env, CLOUD_PLAY_URL: `${origin}/s/${session.id}/`, CLOUD_TEST_DIR: options.scratch,
        CLOUD_COOKIES_FILE: cookies, CLOUD_LOCAL_CONTROLS: "1", CHROME_PATH: process.env.CHROME_BIN}
    });
    assert(controls.includes(options.reconnect === "webrtc" ? "'webrtc'" : "'websocket'"));
    if (options.check_death) {
      const page = await landing(second);
      await page.selectOption("#stream-profile", "bajo");
      await page.click("#play");
      await page.waitForFunction(id => {
        const frame = document.querySelector("#stream");
        return frame.src.includes(`/s/${id}/`) && frame.contentWindow.webrtcInput?.inputAttached;
      }, session.id);
      assert((await second.request.post("/qa/finish")).ok());
      await page.waitForFunction(() => !document.querySelector("#player-modal").open &&
        !sessionStorage.getItem("ldcloud-session") && !document.querySelector("#play").hidden, null, {timeout: 40000});
      assert.equal(await page.inputValue("#stream-profile"), "bajo");
      // The modal closes at "stopping", but the slot stays occupied until
      // the reaper finishes archiving the session and removing its container.
      const deadline = performance.now() + 12000;
      for (;;) {
        const response = await second.request.get("/api/status", {timeout: 3000});
        assert(response.ok(), `Status HTTP ${response.status()}`);
        const {sessions_active, sessions_available} = await response.json();
        if (sessions_active === 0) {
          assert.equal(sessions_available, 1);
          break;
        }
        assert.equal(sessions_active, 1);
        assert(performance.now() < deadline, "Player death did not release the cloud slot");
        await sleep(250);
      }
    } else {
      assert((await second.request.delete(session.control_url)).ok());
    }
    assert.deepEqual(errors, [], "Uncaught error during handoff");
    return {version: browser.version(), transport: options.reconnect, sink, inputMs, firstFrameMs, videoMs, lockMs,
      controls, status, video, entry};
  } finally { await browser.close(); }
}

measure().then(result => console.log(JSON.stringify(result))).catch(error => {
  // The request context's call log can contain private fixture cookies.
  console.error(error.message.split("\n")[0], error.stack?.split("\n").find(s => s.includes("resume.cjs:"))?.trim());
  process.exitCode = 1;
});
