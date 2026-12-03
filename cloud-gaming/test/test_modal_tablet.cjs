// Run with Playwright on NODE_PATH and CHROME_BIN pointing at Chrome.
// All admission, video and end-session requests stay in a browser fixture.
const assert = require("node:assert/strict");
const path = require("node:path");
const { chromium } = require("playwright");

const web = path.join(__dirname, "../web");
const origin = "http://localhost:31904";
const body = `<!doctype html><style>*{margin:0}canvas{width:100vw;height:100vh;display:block}#ld-controls-hint{position:fixed;top:0;left:0;z-index:2}</style>
<canvas id="videoCanvas" tabindex="0"></canvas><div id="ld-controls-hint"><button>Activar ratón para jugar</button></div><script>
window.events=[]; const canvas=document.querySelector('canvas');
window.webrtcInput={element:canvas,inputAttached:true,
  enterGamingMode(){events.push(['gaming']);document.documentElement.requestFullscreen()},
  _sendKeyEvent:(k,id,down)=>events.push(['key',k,down]),_sendMomentaryKey:k=>events.push(['tap',k]),
  _calculateTouchCoordinates(e){this.x=e.clientX;this.y=e.clientY},
  _sendPointer:fields=>events.push(fields)};
document.querySelector('#ld-controls-hint button').onclick=()=>window.webrtcInput.enterGamingMode();
window.inventoryVisible=false;
addEventListener('keydown', e=>{if(e.key==='Tab' && !e.repeat){inventoryVisible=!inventoryVisible;e.preventDefault()}},true);
onmessage=e=>{if(e.data.type==='setManualResolution'){
  canvas.width=e.data.width;canvas.height=e.data.height;window.manual_resolution=true;}}
</script>`;

async function exercise(browser, opts, profile, expected, hybrid = false) {
  const page = await browser.newPage({ ...opts, locale: "es-ES" });
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  if (hybrid) await page.addInitScript(() => Object.defineProperty(navigator, "maxTouchPoints", {get: () => 5}));
  const sid = "aa00ff22", url = `/api/session/${sid}`;
  const session = { id: sid, state: "running", control_url: url };
  let creates = 0, ends = 0, probes = 0;
  await page.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{scoped_sessions:true, public_access:true, sessions_available:2, max_sessions:2}});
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

(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROME_BIN});
  try {
    await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","medio");
    await exercise(browser,{viewport:{width:390,height:844},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","bajo");
    await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:1},"auto","bajo",true);
    await exercise(browser,{viewport:{width:1160,height:720},deviceScaleFactor:1},"alto","alto");
  } finally { await browser.close(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
