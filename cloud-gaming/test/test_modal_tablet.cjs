// Run with Playwright on NODE_PATH and CHROME_BIN pointing at Chrome.
// All admission, video and end-session requests stay in a browser fixture.
const assert = require("node:assert/strict");
const path = require("node:path");
const { chromium } = require("playwright");

const web = path.join(__dirname, "../web");
const origin = "http://localhost:31904";
const body = `<!doctype html><style>*{margin:0}canvas{width:100vw;height:100vh;display:block}#ld-controls-hint{position:fixed;top:0;left:0;z-index:2}</style>
<canvas id="videoCanvas" tabindex="0"></canvas><video id="stream" hidden></video><div id="ld-controls-hint"><button>Activar ratón para jugar</button></div><script>
window.events=[]; const canvas=document.querySelector('canvas');
window.webrtcInput={element:canvas,inputAttached:true,
  enterGamingMode(){events.push(['gaming']);document.documentElement.requestFullscreen()},
  _sendKeyEvent:(k,id,down)=>events.push(['key',k,down]),_sendMomentaryKey:k=>events.push(['tap',k]),
  _calculateTouchCoordinates(e){this.x=e.clientX;this.y=e.clientY},
  _sendPointer:fields=>events.push(fields)};
document.querySelector('#ld-controls-hint button').onclick=()=>window.webrtcInput.enterGamingMode();
window.inventoryVisible=false;
addEventListener('keydown', e=>{if(e.key==='Tab' && !e.repeat){inventoryVisible=!inventoryVisible;e.preventDefault()}},true);
window.fps=30;
window.stream_client={transport:'websockets',codec:'h264',resolution:'1280x720',connection:'ok'};
window.videoDelay=0;window.videoDecode=0;
const video=document.querySelector('video'), callbacks=new Map();
window.resizes=[];
window.pendingFrames=()=>callbacks.size;
Object.defineProperties(video,{videoWidth:{get:()=>canvas.width},videoHeight:{get:()=>canvas.height}});
let callbackId=0;
video.requestVideoFrameCallback=callback=>{callbacks.set(++callbackId,callback);return callbackId};
video.cancelVideoFrameCallback=id=>callbacks.delete(id);
setInterval(()=>{
  if(window.pausedFrames || !callbacks.size) return;
  const pending=[...callbacks.values()];callbacks.clear();
  const now=performance.now();
  for(const callback of pending)callback(now,{receiveTime:now-videoDelay,
    expectedDisplayTime:now,presentationTime:now,processingDuration:videoDecode/1000});
},33);
onmessage=e=>{if(e.data.type==='setManualResolution'){
  resizes.push(e.data.height);
  canvas.width=e.data.width;canvas.height=e.data.height;
  if(stream_client.transport==='webrtc') window.manualResolution=true;
  else window.manual_resolution=true;
  stream_client.resolution=canvas.width+'x'+canvas.height;}}
</script>`;

async function exercise(browser, opts, profile, expected, hybrid = false) {
  const page = await browser.newPage({ ...opts, locale: "es-ES" });
  const errors = [];
  if (hybrid) await page.clock.install();
  page.on("pageerror", e => errors.push(e.message));
  if (hybrid) await page.addInitScript(() => Object.defineProperty(navigator, "maxTouchPoints", {get: () => 5}));
  const sid = "aa00ff22", url = `/api/session/${sid}`;
  const session = { id: sid, state: "running", control_url: url };
  let creates = 0, ends = 0, probes = 0;
  await page.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{scoped_sessions:true, public_access:true, sessions_available:2, max_sessions:2, account:{username:"testplayer"}}});
    if (pathname === "/api/session" && req.method() === "POST") {
      creates++;
      session.profile = req.postDataJSON().profile;
      return route.fulfill({json:{session}});
    }
    if (pathname === url) {
      if (req.method() === "DELETE") ends++;
      return route.fulfill({json:{session}});
    }
    if (pathname === `/s/${sid}/`) {
      if (probes++ === 0) return route.fulfill({status:502, body:"starting"});
      return route.fulfill({contentType:"text/html", body});
    }
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    if (profile !== "auto") await page.selectOption("#stream-profile", profile);
    await page.click("#play");
    await page.waitForSelector("#player-modal:modal");
    const finger = opts.hasTouch || hybrid;
    assert.equal(await page.locator("#touch-deck").isVisible(), finger);
    assert.equal(await page.evaluate(() => !!document.fullscreenElement), false);
    assert.equal(session.profile, expected);
    const height = {alto:1080, medio:900, bajo:720}[expected];
    const pixels = () => page.waitForFunction(h => {
      const c = document.querySelector("#stream").contentDocument.querySelector("canvas");
      return c?.height === h && c.width === h * 16 / 9;
    }, height);
    await pixels();
    if (hybrid && profile === "auto") {
      const child = page.frames().find(f => f.url().endsWith(`/s/${sid}/`));
      await child.evaluate(() => { stream_client.connection = "poor"; });
      await page.clock.runFor(19000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "sustained poor websockets must lower automatic resolution to 480p");
      await child.evaluate(() => { stream_client.connection = "ok"; });
      await page.clock.runFor(30000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "brief good samples must not oscillate the decoder");
      await page.clock.runFor(35000);
      await pixels();
      assert.equal(await child.evaluate(() => pendingFrames()), 0);
      await child.evaluate(() => {
        stream_client.transport = "webrtc";
        stream_client.decoder = "software";
        window.manual_resolution = false;
        window.manualResolution = true;
        resizes.length = 0;
        window.videoDecode = 3;
        window.videoDelay = 500;
      });
      await page.clock.runFor(7000);
      assert.equal(await child.evaluate(() => pendingFrames()), 1);
      await child.evaluate(() => { window.videoDelay = 40; });
      await page.clock.runFor(6000);
      assert.deepEqual(await child.evaluate(() => resizes), [], "a transient delay must not reset the decoder");
      await child.evaluate(() => { window.videoDelay = 500; });
      await page.clock.runFor(22000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "delayed WebRTC must lower automatic resolution even at 30 FPS and a healthy connection");
      assert.deepEqual(await child.evaluate(() => resizes), [480], "WebRTC must confirm the new size without retrying");
      assert.match(await page.textContent("#stream-status"), /vídeo ≈ 500 ms/);
      await child.evaluate(() => { window.videoDelay = 40; window.videoDecode = 14; });
      await page.clock.runFor(65000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "automatic quality must retain decoding headroom before increasing resolution");
      await child.evaluate(() => { window.videoDecode = 3; window.pausedFrames = true; });
      await page.clock.runFor(65000);
      assert.deepEqual(await child.evaluate(() => resizes), [480], "stale FPS during a freeze cannot justify an upgrade");
      await child.evaluate(() => { window.pausedFrames = false; });
      await page.clock.runFor(65000);
      await pixels();
      assert.deepEqual(await child.evaluate(() => resizes), [480, 720]);
      await child.evaluate(() => { window.videoDelay = 500; webrtcInput.inputAttached = false; });
      await page.clock.runFor(4000);
      assert.equal(await child.evaluate(() => pendingFrames()), 0, "detach callback on disconnect");
      await child.evaluate(() => { webrtcInput.inputAttached = true; window.videoDelay = NaN; });
      await page.clock.runFor(16000);
      assert.deepEqual(await child.evaluate(() => resizes), [480, 720], "missing timings are not evidence of delay");
      await child.evaluate(() => { webrtcInput.inputAttached = false; });
      await page.clock.runFor(4000);
      await child.evaluate(() => {
        video.requestVideoFrameCallback = undefined;
        webrtcInput.inputAttached = true;
        window.fps = 15;
      });
      await page.clock.runFor(12000);
      assert.deepEqual(await child.evaluate(() => resizes), [480, 720, 480], "low FPS still works without frame timing");
      await child.evaluate(() => { window.fps = 30; });
      await page.clock.runFor(65000);
      await pixels();
    }
    const remote = page.frameLocator("#stream").locator("canvas");
    assert.equal(await remote.evaluate(() => document.fullscreenEnabled), false);
    const events = () => remote.evaluate(() => window.events);
    if (!finger) {
      await page.waitForFunction(() => document.querySelector("#stream").contentWindow.webrtcInput.ldWindowedCapture);
      await page.frameLocator("#stream").locator("#ld-controls-hint button").click();
      await page.waitForFunction(() => {
        const stream = document.querySelector("#stream"), input = stream.contentWindow.webrtcInput;
        return stream.contentDocument.pointerLockElement === input.element;
      });
      assert.equal(await page.evaluate(() => !!document.fullscreenElement), false);
      assert.equal(await remote.evaluate(() => !!document.fullscreenElement), false);
      // Native Godot cursor modes must not release browser pointer lock.
      for (let cycle = 0; cycle < 2; cycle++) {
        await page.keyboard.press("Tab");
        assert(await remote.evaluate(() => window.inventoryVisible && document.pointerLockElement === window.webrtcInput.element));
        await page.keyboard.press("Tab");
        assert(await remote.evaluate(() => !window.inventoryVisible && document.pointerLockElement === window.webrtcInput.element));
      }
      assert(!(await events()).some(e => e[0] === "gaming"));
      assert.equal(await page.evaluate(() => !!document.fullscreenElement), false);
      assert.equal(await remote.evaluate(() => !!document.fullscreenElement), false);
      await page.evaluate(() => document.querySelector("#stream").contentDocument.exitPointerLock());
      await page.waitForFunction(() => !document.querySelector("#stream").contentDocument.pointerLockElement);
      // The first gesture aimed at the game captures the mouse by itself and
      // is swallowed so it never reaches the game as a stray shot.
      const before = (await events()).length;
      await remote.click();
      await page.waitForFunction(() => {
        const stream = document.querySelector("#stream");
        return stream.contentDocument.pointerLockElement === stream.contentWindow.webrtcInput.element;
      });
      assert.deepEqual((await events()).slice(before), [], "capture click leaked into the game");
      await page.evaluate(() => document.querySelector("#stream").contentDocument.exitPointerLock());
      await page.waitForFunction(() => !document.querySelector("#stream").contentDocument.pointerLockElement);
      await remote.press("w");
      await page.waitForFunction(() => {
        const stream = document.querySelector("#stream");
        return stream.contentDocument.pointerLockElement === stream.contentWindow.webrtcInput.element;
      });
      await page.evaluate(() => document.querySelector("#stream").contentDocument.exitPointerLock());
      await page.waitForFunction(() => !document.querySelector("#stream").contentDocument.pointerLockElement);
      await page.click("#touch-mode");
    }
    await page.waitForSelector("[data-action=jump]:enabled");
    if (opts.hasTouch) {
      await page.click("[data-action=sprint]");
      assert.equal(await page.locator("[data-action=sprint]").getAttribute("aria-pressed"), "true");
      const cdp = await page.context().newCDPSession(page);
      const send = (type, touchPoints) => cdp.send("Input.dispatchTouchEvent", {type, touchPoints});
      const move = await page.locator("#move-pad").boundingBox(), look = await page.locator("#look-pad").boundingBox();
      const walk = { x:move.x + move.width / 2, y:move.y + 3, id:1 };
      const aim = { x:look.x + 8, y:look.y + 15, id:2 };
      await send("touchStart", [walk]); await send("touchStart", [walk, aim]);
      await send("touchMove", [walk, {...aim,x:aim.x+26}]);
      await send("touchCancel", []);
      const sent = await events();
      for (const k of [65362,65505]) assert.deepEqual(sent.filter(e=>e[0]==="key" && e[1]===k).map(e=>e[2]),[true,false]);
      assert(sent.some(e=>e[0]==="m2" && e[1]>0));
      assert(!sent.some(e=>e[0]==="m"));
      await remote.tap();
      assert.deepEqual((await events()).filter(e=>e[0]==="m").map(e=>e[3]), [1,0]);
      const image = await remote.boundingBox(), beforeDrag = (await events()).length;
      const finger = {x:image.x+image.width*.2,y:image.y+image.height*.4,id:3};
      await send("touchStart", [finger]);
      await send("touchMove", [{...finger,x:finger.x+48,y:finger.y+18}]);
      await send("touchEnd", []);
      const drag = (await events()).slice(beforeDrag);
      assert.deepEqual(drag.filter(e=>e[0]==="m").map(e=>e[3]),[1,1,0]);
      assert(!drag.some(e=>e[0]==="key" || e[0]==="m2"), "inventory drag must not move the player/camera");
    }
    for (const action of ["jump","interact","attack","inventory"]) await page.click(`[data-action=${action}]`);
    assert.deepEqual((await events()).filter(e=>e[0]==="tap").map(e=>e[1]), [32,102,65289]);
    assert((await events()).some(e=>e[0]==="m2" && e[3]===1));
    assert.equal(await page.locator("[data-action=sprint]").getAttribute("aria-pressed"), "false");
    if (hybrid) {
      await remote.click();
      assert(await page.locator("#touch-deck").isVisible());
    }
    if (!opts.isMobile) {
      // A mouse click on the game image captures the pointer; release it
      // before reaching the page controls, as a player does with Esc.
      await page.evaluate(() => document.querySelector("#stream").contentDocument?.exitPointerLock());
      await page.click("#fullscreen");
      await page.waitForFunction(()=>document.fullscreenElement?.id==="player");
      assert(await page.locator("#touch-deck").isVisible());
    }
    await page.click("#hide-player");
    await page.waitForSelector("#resume:visible");
    assert.equal(await page.locator("#stream").getAttribute("src"),null);
    assert.equal(ends,0);
    await page.setViewportSize({width:760,height:690});
    await page.click("#resume");
    await pixels();
    assert.equal(creates,1);
    await page.click("#options summary"); page.once("dialog", d=>d.accept()); await page.click("#end");
    await page.waitForSelector("#play:visible"); assert.equal(ends,1);
    assert.deepEqual(errors, []);
    console.log("PASS", opts.viewport, hybrid ? "trackpad + touch" : finger ? "touch" : "desktop", session.profile);
  } finally { await page.close(); }
}

async function exerciseSessionEnd(browser, { scoped = true, status = 200, hidden = false, duringConnect = false } = {}) {
  const page = await browser.newPage({viewport:{width:1160,height:720}, locale:"es-ES"});
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  let session = null, terminal = false, unavailable = false, creates = 0, deletes = 0, checks = 0;
  let holdCheck = false, releaseHeld, sawHeld;
  const held = new Promise(resolve => { sawHeld = resolve; });
  await page.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{
      scoped_sessions:scoped, public_access:true, sessions_active:terminal ? 0 : Number(!!session),
      sessions_available:2, max_sessions:2, queue:0, account:{username:"testplayer"}
    }});
    if (pathname === "/api/session" && req.method() === "POST") {
      creates++;
      session = {id:creates === 1 ? "aa00ff22" : "bb11ee33", state:"running", profile:req.postDataJSON().profile};
      if (scoped) session.control_url = `/api/session/${session.id}`;
      terminal = duringConnect && creates === 1;
      return route.fulfill({json:{session}});
    }
    if (pathname.startsWith("/api/session/") || pathname === "/api/my-session") {
      checks++;
      if (req.method() === "DELETE") deletes++;
      if (!session) return route.fulfill({status:401,json:{authenticated:false}});
      if (holdCheck) {
        holdCheck = false;
        await new Promise(resolve => { releaseHeld = resolve; sawHeld(); });
        return route.fulfill({status:401,json:{authenticated:false}});
      }
      if (unavailable) return route.fulfill({status:503,json:{error:"temporary outage"}});
      if (terminal && status !== 200) return route.fulfill({status,json:{authenticated:false}});
      return route.fulfill({json:{session:{...session,state:terminal ? "ended" : "running"}}});
    }
    if (pathname.startsWith("/s/")) {
      return route.fulfill(terminal ? {status:404,body:"404: Not Found"} : {contentType:"text/html",body});
    }
    return route.fulfill({path:path.join(web,pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    await page.selectOption("#stream-profile","medio");
    await page.click("#play");
    if (!duringConnect) {
      await page.waitForFunction(() => document.querySelector("#stream").contentDocument?.querySelector("canvas")?.height === 900);
      if (hidden) {
        await page.click("#hide-player");
        await page.waitForSelector("#resume:visible");
      } else {
        await page.waitForFunction(() => document.querySelector("#stream").contentWindow.webrtcInput.ldWindowedCapture);
        await page.click("#fullscreen");
        await page.waitForFunction(() => document.fullscreenElement);
        await page.frameLocator("#stream").locator("#ld-controls-hint button").click();
        await page.waitForFunction(() => document.querySelector("#stream").contentDocument.pointerLockElement);
      }
      if (scoped && status === 200 && !hidden) {
        holdCheck = true;
        await held;
      }
      terminal = true; // The real death reaper retires the slot independently of the web page.
    }
    await page.waitForFunction(() => !document.querySelector("#player-modal").open &&
      !document.querySelector("#play").hidden && !document.querySelector("#play").disabled &&
      sessionStorage.getItem("ldcloud-session") === null, null, {timeout:14000});
    await page.waitForFunction(() => !document.fullscreenElement);
    assert.equal(await page.locator("#stream").getAttribute("src"),null);
    assert.equal(await page.locator("#resume").isVisible(),false);
    assert.equal(await page.locator("#stream-profile").isEnabled(),true);
    assert.equal(await page.locator("#stream-profile").inputValue(),"medio");
    assert.equal(creates,1,"returning home must not allocate a new cloud slot");
    assert.equal(deletes,0,"only the server retires the dead session; other slots remain untouched");
    assert.match(await page.locator("#message").textContent(),/finalizado/);
    await page.click("#play");
    await page.waitForFunction(() => document.querySelector("#stream").getAttribute("src") === "/s/bb11ee33/");
    assert.equal(creates,2,"the user can explicitly start a fresh game");
    if (releaseHeld) {
      releaseHeld();
      await page.waitForTimeout(200);
      assert.equal(await page.locator("#player-modal").evaluate(el=>el.open),true,
        "a late response from the ended session must not close the new game");
      assert.equal(await page.evaluate(() => JSON.parse(sessionStorage.getItem("ldcloud-session")).id),"bb11ee33");
    }
    const before = checks;
    unavailable = true;
    await page.waitForFunction(() => document.querySelector("#stream-status").textContent.includes("Reintentando"), null, {timeout:14000});
    assert(checks > before);
    assert.equal(await page.locator("#player-modal").evaluate(el=>el.open),true);
    assert.equal(await page.locator("#stream").getAttribute("src"),"/s/bb11ee33/");
    assert.equal(await page.evaluate(() => JSON.parse(sessionStorage.getItem("ldcloud-session")).id),"bb11ee33");
    unavailable = false;
    await page.waitForFunction(() => document.querySelector("#stream-status").textContent.includes("Sesión lista"), null, {timeout:14000});
    assert.deepEqual(errors,[]);
    console.log("PASS session end", {scoped,status,hidden,duringConnect});
  } finally { releaseHeld?.(); await page.close(); }
}

async function exerciseIdentityGuard(browser) {
  const page = await browser.newPage({viewport:{width:1160,height:720}, locale:"es-ES"});
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  const sid = "1d000001", control = `/api/session/${sid}`;
  let creates = 0, bound = false;
  await page.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{
      scoped_sessions:true, public_access:true, sessions_active:0, sessions_available:2,
      max_sessions:2, queue:0, identity_bound:bound, account:bound ? {username:"testplayer"} : null
    }});
    if (pathname === "/api/account/register" && req.method() === "POST") {
      const body = req.postDataJSON();
      assert.equal(body.username,"testplayer");
      assert(body.password.length >= 12);
      bound = true;
      return route.fulfill({json:{account:{username:"testplayer"}}});
    }
    if (pathname === "/api/session" && req.method() === "POST") {
      creates++;
      assert(bound, "a game must never be created before account registration");
      return route.fulfill({json:{session:{id:sid,state:"running",profile:req.postDataJSON().profile,control_url:control}}});
    }
    if (pathname === control) return route.fulfill({json:{session:{id:sid,state:"running",control_url:control}}});
    if (pathname === `/s/${sid}/`) return route.fulfill({contentType:"text/html",body});
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    await page.waitForSelector("#account-panel:visible");
    assert.equal(await page.locator("#play").isVisible(), false);
    assert.equal(creates, 0, "unauthenticated browser must not create another survivor");
    await page.click("#account-switch");
    await page.fill("#account-username", "testplayer");
    await page.fill("#account-password", "long-test-password-123");
    await page.click("#account-submit");
    await page.waitForSelector("#account-active:visible");
    await page.click("#play");
    await page.waitForSelector("#player-modal:modal");
    assert.equal(creates, 1, "registered account creates exactly one active game");
    assert.deepEqual(errors,[]);
    console.log("PASS account identity guard");
  } finally { await page.close(); }
}

(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROME_BIN});
  try {
    if (!process.argv.includes("--lifecycle-only")) {
      await exerciseIdentityGuard(browser);
      await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","medio");
      await exercise(browser,{viewport:{width:390,height:844},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","bajo");
      await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:1},"auto","bajo",true);
      await exercise(browser,{viewport:{width:1160,height:720},deviceScaleFactor:1},"alto","alto");
    }
    await exerciseSessionEnd(browser);
    await exerciseSessionEnd(browser,{status:401,hidden:true});
    await exerciseSessionEnd(browser,{scoped:false,status:404});
    await exerciseSessionEnd(browser,{status:404,duringConnect:true});
  } finally { await browser.close(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
