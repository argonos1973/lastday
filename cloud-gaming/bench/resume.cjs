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

// Wait for the actual 720p controls. Server ticks, input attachment and
// fixed sleeps don't tell us whether the native name prompt has opened.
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
  // The focused text field has two long, light horizontal edges.
  const prompt = bright(500, 314, 280, 24) > 220 && bright(500, 356, 280, 20) > 220;
  if (phase === "name") return prompt;
  if (phase === "confirmed") return !prompt;
  return !prompt && bright(85, 40, 312, 72) > 1200 && bright(174, 562, 155, 42) > 130;
}

async function landing(context) {
  const page = await context.newPage();
  // The SSH bootstrap ships text only. Serve the unmodified artwork locally.
  await page.route("**/assets/lastday-splash.png*", route =>
    route.fulfill({path: path.join(__dirname, "../web/assets/lastday-splash.png")}));
  if (options.reconnect === "webrtc") await page.addInitScript(instrument, options.h264_only);
  await page.goto("/");
  return page;
}

async function play(context, data) {
  const page = await landing(context);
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
  assert(end.presented > start.presented && end.decoded > start.decoded && end.codec === start.codec);
  assert.equal(end.width, 1280);
  assert.equal(end.height, 720);
  if (options.h264_only) assert.equal(end.codec.toLowerCase(), "video/h264");
  const negotiation = options.h264_only ? await frame.evaluate(() => window.codecProbe) : undefined;
  return {session, status, entry, video: {negotiation, codec: end.codec, decoder: end.decoder_type, encoder: end.encoder,
    decoded_fps: 1000 * (end.decoded - start.decoded) / (end.ms - start.ms),
    presented_fps: 1000 * (end.presented - start.presented) / (end.ms - start.ms),
    drops: end.dropped - start.dropped, freezes: end.freezes - start.freezes}};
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
  let videoMs = null, sink;
  if (survivor) {
    // The first frame can be the desktop left behind at disconnect. Wait for
    // real changes on the game surface, not an attached input or a UI banner.
    const visible = await page.waitForFunction(() => {
      // WebSockets can present to a video track or a worker canvas while
      // videoCanvas retains the first frame but is no longer on screen.
      const surface = gameSurface();
      if (!surface) return false;
      const sample = document.createElement("canvas");
      sample.width = 32;
      sample.height = 18;
      const ctx = sample.getContext("2d", {willReadFrequently: true});
      ctx.drawImage(surface, 0, 0, 32, 18);
      const bytes = ctx.getImageData(0, 0, 32, 18).data;
      if (!bytes.some((v, i) => i % 4 !== 3 && v > 50)) return false;
      const last = window.lastImage;
      window.lastImage = {surface, bytes};
      if (last?.surface !== surface || !bytes.some((v, i) => Math.abs(v - last.bytes[i]) > 12)) return false;
      return surface instanceof HTMLVideoElement ? "video" : surface.id;
    }, null, {timeout: 30000}).catch(async error => {
      console.error("No moving image:", await page.evaluate(() => ({
        fps: window.fps, codec: window.stream_client?.codec, attached: window.webrtcInput?.inputAttached,
        surfaces: [...document.querySelectorAll("video, #videoWorkerCanvas, #videoCanvas")].map(v =>
          [v.tagName, v.videoWidth ?? v.width, v.videoHeight ?? v.height, v.getClientRects().length])
      })));
      throw error;
    });
    videoMs = performance.now() - start;
    sink = await visible.jsonValue();
  }
  await page.click("#ld-controls-hint button:enabled");
  await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element);
  return {session, inputMs, videoMs, sink, lockMs: performance.now() - start};
}

async function measure() {
  const browser = await chromium.launch({executablePath: process.env.CHROME_BIN,
    args: ["--autoplay-policy=no-user-gesture-required", "--disable-background-networking"]});
  const settings = {baseURL: origin, viewport: {width: 1280, height: 720}};
  const data = {username: "qa-survivor", password: randomUUID()};
  try {
    const first = await browser.newContext(options.world
      ? {baseURL: origin, viewport: {width: 1600, height: 1100}, hasTouch: true} : settings);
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
    await second.addInitScript(findSurface);
    assert((await second.request.post("/api/account/login", {data})).ok());
    const {session, status, video, entry} = initial;
    const {inputMs, videoMs, lockMs, sink} = await open(second, session);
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
      assert.equal((await (await second.request.get("/api/status")).json()).sessions_active, 0);
    } else {
      assert((await second.request.delete(session.control_url)).ok());
    }
    return {version: browser.version(), transport: options.reconnect, sink, inputMs, videoMs, lockMs, controls, status, video, entry};
  } finally { await browser.close(); }
}

measure().then(result => console.log(JSON.stringify(result))).catch(error => {
  // The request context's call log can contain private fixture cookies.
  console.error(error.message.split("\n")[0], error.stack?.split("\n").find(s => s.includes("resume.cjs:"))?.trim());
  process.exitCode = 1;
});
