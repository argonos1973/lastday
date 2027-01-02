// Run with Playwright on NODE_PATH and CHROME_BIN pointing at Chrome.
// All admission, video and end-session requests stay in a browser fixture.
const assert = require("node:assert/strict");
const path = require("node:path");
const { chromium } = require("playwright");

const web = path.join(__dirname, "../web");
const origin = "http://localhost:31904";
const body = `<!doctype html><style>*{margin:0}canvas,#overlayInput{position:absolute;inset:0;width:100vw;height:100vh;display:block}input{opacity:0;border:0;padding:0}#ld-controls-hint{position:fixed;top:0;left:0;z-index:2}</style>
<canvas id="videoCanvas"></canvas><video id="stream" hidden></video><input id="keyboard-input-assist" type="search"><input id="overlayInput" type="search" inputmode="none"><button data-virtual-keyboard-button>Keyboard</button><div id="ld-controls-hint"><button>Activar ratón para jugar</button></div><script>
window.events=[]; const canvas=document.querySelector('canvas'), overlay=document.querySelector('#overlayInput');
window.webrtcInput={element:overlay,inputAttached:true,keyboardInputAssist:document.querySelector('#keyboard-input-assist'),
  enterGamingMode(){events.push(['gaming']);document.documentElement.requestFullscreen()},
  _sendKeyEvent:(k,id,down)=>events.push(['key',k,down]),_sendMomentaryKey:k=>events.push(['tap',k]),
  _calculateTouchCoordinates(e){this.x=Math.round(e.clientX*canvas.width/innerWidth);this.y=Math.round(e.clientY*canvas.height/innerHeight)},
  _sendPointer:fields=>events.push(fields)};
for(const type of ['touchstart','touchmove','touchend','pointerdown','pointerup','mousedown','mouseup'])
  overlay.addEventListener(type,e=>{if(e.pointerType!=='mouse' && !type.startsWith('mouse')) events.push(['duplicate',type])});
document.querySelector('#ld-controls-hint button').onclick=()=>window.webrtcInput.enterGamingMode();
window.inventoryVisible=false;
addEventListener('keydown', e=>{if(e.key==='Tab' && !e.repeat){inventoryVisible=!inventoryVisible;e.preventDefault()}},true);
window.fps=30;
window.stream_client={transport:'websockets',codec:'h264',resolution:'1280x720',connection:'ok'};
window.stream_stats={open:false, latest:null};
// Playwright advances virtual clocks frame by frame. Deliver fake media
// on the controller's clock so a long step cannot starve its sampler.
const reports=parent.setInterval(()=>{
  if(stream_stats.open && window.bufferMs !== undefined)
    stream_stats.latest={t:parent.Date.now(),jitter_buffer_ms:bufferMs,fps:window.fps};
},1000);
window.videoDelay=0;window.videoDecode=0;
const video=document.querySelector('video'), callbacks=new Map();
window.resizes=[];window.refreshes=0;
window.pendingFrames=()=>callbacks.size;
Object.defineProperties(video,{videoWidth:{get:()=>canvas.width},videoHeight:{get:()=>canvas.height}});
let callbackId=0;
video.requestVideoFrameCallback=callback=>{callbacks.set(++callbackId,callback);return callbackId};
video.cancelVideoFrameCallback=id=>callbacks.delete(id);
const pictures=parent.setInterval(()=>{
  if(window.pausedFrames || !callbacks.size) return;
  const pending=[...callbacks.values()];callbacks.clear();
  const now=parent.performance.now();
  for(const callback of pending)callback(now,{receiveTime:now-videoDelay,
    expectedDisplayTime:now,presentationTime:now,processingDuration:videoDecode/1000});
},33);
addEventListener('pagehide',()=>{parent.clearInterval(pictures);parent.clearInterval(reports)});
onmessage=e=>{
  if(e.data.type==='statsOpen') stream_stats={open:e.data.open,latest:null};
  if(e.data.type==='pipelineControl' && e.data.pipeline==='video' && e.data.enabled){
    window.refreshes++;
    if(window.catchUp) window.videoDelay=40;
  }
  if(e.data.type==='setManualResolution'){
  resizes.push(e.data.height);
  canvas.width=e.data.width;canvas.height=e.data.height;
  if(stream_client.transport==='webrtc') window.manualResolution=true;
  else window.manual_resolution=true;
  stream_client.resolution=canvas.width+'x'+canvas.height;}}
</script>`;

// The stream sits between the banks in landscape and above them in portrait.
// Recheck geometry on rotation, not just that elements are in the DOM.
async function touchLayout(page) {
  for (const [width,height] of [[320,568],[360,640],[390,844],[568,320],[640,360],[844,390],
                              [768,1024],[1024,768],[1366,1024]]) {
    await page.setViewportSize({width,height});
    const bounds = await page.evaluate(() => {
      const video = document.querySelector('#stream').getBoundingClientRect();
      const bad = [...document.querySelectorAll('#touch-deck button,.touch-pad,#touch-tools button:not([hidden])')].filter(el => {
        const r = el.getBoundingClientRect();
        return r.width < 40 || r.height < 40 || r.left < 0 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1 ||
          (r.right > video.left + 1 && r.left < video.right - 1 && r.top < video.bottom - 1 && r.bottom > video.top + 1) ||
          !el.contains(document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2));
      }).map(el => el.id || el.dataset.action);
      return {width:video.width, height:video.height, bad, overflow:document.querySelector('#player').scrollWidth-innerWidth};
    });
    assert.deepEqual(bounds.bad, [], `unreachable controls at ${width}x${height}`);
    assert(bounds.overflow <= 1 && bounds.width >= width * (width > height ? .57 : .9),
      `small or clipped player ${width}x${height}: ${JSON.stringify(bounds)}`);
    assert(Math.abs(bounds.width - bounds.height * 16/9) <= 2, 'video aspect ratio');
  }
}

async function touchGestures(page, remote, send, events) {
  const clear = () => remote.evaluate(() => { window.events.length = 0; });
  async function point(selector, id, u=.5, v=.5) {
    const r = await page.locator(selector).boundingBox();
    return {x:Math.round(r.x + r.width*u), y:Math.round(r.y + r.height*v), id};
  }
  const tap = action => page.tap(`[data-action=${action}]`);
  const walk = await point('#move-pad',1,.5,.12), aim = await point('[data-action=aim]',2);
  const fire = await point('[data-action=attack]',3), use = await point('[data-action=interact]',4);
  assert.equal(await page.frameLocator('#stream').locator('[data-virtual-keyboard-button]').isVisible(),false);
  await clear();
  await send('touchStart',[walk]);
  await send('touchStart',[walk,aim]);
  await send('touchStart',[walk,aim,fire]);
  await send('touchMove',[walk,aim,{...fire,x:fire.x-29}]);
  const held = await events();
  assert(held.some(e=>e[0]==='m2' && e[1]<0 && e[3]===5), 'turn while aiming and holding fire');
  assert(!held.some(e=>e[0]==='m' || e[0]==='m2' && e[3]===0), 'no phantom release or absolute mouse');
  await send('touchCancel',[]);
  const released = await events();
  assert.equal(released.filter(e=>e[0]==='m2').at(-1)[3],0);
  assert.deepEqual(released.filter(e=>e[1]===65362).map(e=>e[2]),[true,false]);
  await clear();
  await send('touchStart',[use]);
  await send('touchStart',[use,walk]);
  await send('touchMove',[use,{...walk,x:walk.x+35}]);
  await page.waitForTimeout(350);
  assert.deepEqual((await events()).filter(e=>e[1]===102),[['key',102,true]], 'F stays down while steering');
  await page.evaluate(()=>window.dispatchEvent(new Event('resize')));
  await send('touchEnd',[]);
  assert.deepEqual((await events()).filter(e=>e[1]===102).map(e=>e[2]),[true,false]);
  assert(!await page.locator('.held').count());
  const finger = await point('#stream',5,.3,.65), second = {...finger,x:finger.x+40,id:6};
  await clear();
  await send('touchStart',[finger]);
  await page.waitForTimeout(600);
  await send('touchEnd',[]);
  const menu = await events();
  assert.deepEqual(menu.map(e=>[e[0],e[3]]),[['m',4],['m',0]], 'context click without preceding left click');
  assert(Math.abs(menu[0][1]-1280*.3)<8 && Math.abs(menu[0][2]-720*.65)<8, 'use scaled remote coordinates');
  await clear();
  await send('touchStart',[finger]);
  await send('touchStart',[finger,second]);
  await send('touchMove',[{...finger,y:finger.y-46},{...second,y:second.y-46}]);
  await send('touchEnd',[]);
  assert.deepEqual((await events()).map(e=>[e[0],e[3]]),[['m',0],['m2',8],['m2',0]], 'single wheel pulse, no drag');
  await clear();
  await send('touchStart',[finger]);
  await send('touchCancel',[]);
  await page.waitForTimeout(550);
  assert.deepEqual(await events(),[], 'cancel cannot deliver a delayed context click');
  await remote.tap(); await remote.tap();
  assert.deepEqual((await events()).map(e=>e[3]),[1,0,1,0]);
  await clear();
  await tap('keyboard');
  const hasKeyboard = () => remote.evaluate(()=>document.activeElement.id==='keyboard-input-assist' && !document.pointerLockElement);
  assert(await hasKeyboard(), 'select the real keyboard relay without requesting pointer lock');
  await remote.tap();
  assert(!await hasKeyboard());
  await page.tap('#more-actions'); await tap('chat');
  assert(await hasKeyboard());
  assert.deepEqual((await events()).at(-1), ['tap',65293]);
  await page.tap('#more-actions');
  await page.locator('#look-speed').evaluate(s=>{s.value='6';s.dispatchEvent(new Event('change'))});
  assert.equal(await page.evaluate(()=>localStorage.getItem('ldcloud-look-speed')), '6');
  await page.selectOption('#touch-layout','boat');
  await clear(); await tap('sails');
  assert.deepEqual(await events(),[['key',65505,true],['tap',114],['key',65505,false]]);
  await clear();
  for (const action of ['bridgeLight','cabinLight']) {
    await page.tap('#more-actions'); await tap(action);
  }
  assert.deepEqual(await events(),[['tap',108],['key',65505,true],['tap',108],['key',65505,false]],
    'independent bridge and cabin switches');
  await page.tap('#more-actions'); await page.selectOption('#touch-layout','flight');
  await clear(); await tap('rise'); await tap('descend');
  assert.deepEqual(await events(),[['key',32,true],['key',32,false],['key',65507,true],['key',65507,false]]);
  await clear(); await page.tap('#more-actions'); await tap('searchlight');
  const sight = await point('[data-action=aim]',2);
  await send('touchStart',[sight]);
  await send('touchMove',[{...sight,x:sight.x-24,y:sight.y+15}]);
  await send('touchEnd',[]);
  const sweep = await events();
  assert.deepEqual(sweep[0],['tap',108]);
  assert(sweep.some(e=>e[0]==='m2' && e[1]<0 && e[2]>0 && e[3]===4), 'aim the light without firing');
  assert.deepEqual(sweep.at(-1),['m2',0,0,0,0]);
  await page.tap('#more-actions'); await page.selectOption('#touch-layout','road');
  assert(!await page.locator('[data-action=build]').isVisible(), 'Q is a gear control on the road');
  await clear();
  for (const action of ['brake','handbrake','headlights','trunk','seats','camper','bed','interact']) await tap(action);
  assert.deepEqual(await events(),[
    ['key',32,true],['key',32,false],['key',65505,true],['key',65505,false],
    ['tap',108],['tap',107],['tap',103],['tap',99],['tap',98],['key',102,true],['key',102,false]
  ], 'brakes, lights, trunk, seat transfer, stove, bed and slider');
  await clear();
  for (const action of ['fuel','view3','view4']) {
    await page.tap('#more-actions'); await tap(action);
  }
  assert.deepEqual(await events(),[['tap',114],['tap',51],['tap',52]]);
  await page.tap('#more-actions'); await page.selectOption('#touch-layout','walk');
  await clear(); await tap('build');
  assert.deepEqual(await events(), [['tap',113]], 'one toolbar tap opens construction without K or Escape');
  await clear();
  for (const action of ['take','crouch','reload']) await tap(action);
  for (const action of ['craft','stow','shoulder','eat','sleep','flashlight','camouflage','confirm','cancel']) {
    await page.tap('#more-actions'); await tap(action);
  }
  assert.deepEqual((await events()).map(e=>e[1]),[99,97,114,107,104,106,109,100,108,101,65293,65307]);
  await clear();
  await page.tap('#more-actions'); await tap('drink');
  assert.deepEqual(await events(),[['m2',0,0,4,0],['m2',0,0,0,0]]);
  await clear();
  await page.tap('#more-actions');
  const drop = await point('[data-action=drop]',7);
  await send('touchStart',[drop]);
  assert.deepEqual(await events(),[['key',103,true]]);
  await send('touchEnd',[]);
  assert.deepEqual((await events()).at(-1),['key',103,false]);
  await clear();
  const camera = await point('#look-pad',1);
  await send('touchStart',[camera]);
  await send('touchMove',[{...camera,x:camera.x-25}]);
  await send('touchEnd',[]);
  assert.equal((await events()).filter(e=>e[0]==='m2').reduce((n,e)=>n+e[1],0),-150);
  await clear();
  await send('touchStart',[finger]);
  await send('touchMove',[{...finger,x:finger.x+35}]);
  await page.evaluate(()=>window.dispatchEvent(new Event('pagehide')));
  await send('touchEnd',[]);
  assert.deepEqual((await events()).map(e=>e[3]),[1,1,0], 'backgrounding releases a drag once');
  await clear();
  await send('touchStart',[walk]);
  await send('touchStart',[walk,fire]);
  await page.evaluate(()=>document.querySelector('[data-action=inventory]').click());
  await send('touchEnd',[]);
  assert.deepEqual((await events()).slice(-3),[['key',65362,false],['m2',0,0,0,0],['tap',65289]],
    'inventory releases movement and attack before Tab');
  await clear();
  await send('touchStart',[fire]);
  await remote.evaluate(()=>{ webrtcInput.inputAttached=false; });
  await page.waitForSelector('[data-action=attack]:disabled');
  assert.deepEqual((await events()).map(e=>e[3]),[1,0], 'release old stream before rebinding');
  await send('touchEnd',[]);
  await remote.evaluate(()=>{ window.webrtcInput={...webrtcInput,inputAttached:true}; });
  await page.waitForSelector('[data-action=attack]:enabled');
  await clear(); await tap('attack');
  assert.deepEqual((await events()).map(e=>e[3]),[1,0], 'a single gesture after rebind');
  await touchLayout(page);
  await clear();
}

async function exercise(browser, opts, profile, expected, {hybrid = false, occupied = 0} = {}) {
  const page = await browser.newPage({ ...opts, locale: "es-ES" });
  const errors = [];
  const testDelay = expected === "medio" && !opts.isMobile;
  if (hybrid || testDelay) await page.clock.install();
  page.on("pageerror", e => errors.push(e.message));
  if (hybrid) await page.addInitScript(() => Object.defineProperty(navigator, "maxTouchPoints", {get: () => 5}));
  const smallPhone = opts.viewport.width === 390;
  if (smallPhone) await page.addInitScript(() => {
    Object.defineProperty(AbortSignal, 'timeout', {value:undefined});
    Object.defineProperty(document, 'fullscreenEnabled', {value:false});
    Object.defineProperty(Element.prototype, 'requestPointerLock', {value:undefined});
  });
  const sid = "aa00ff22", url = `/api/session/${sid}`;
  const session = { id: sid, state: smallPhone ? "creating" : "running", control_url: url, shared_gpu: occupied > 0 };
  let creates = 0, ends = 0, probes = 0;
  await page.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{scoped_sessions:true, public_access:true, sessions_active:occupied, sessions_available:2-occupied, max_sessions:2,
      profiles:profile === "fluido45" ? ["fluido45","fluido60"] : [], account:{username:"testplayer"}}});
    if (pathname === "/api/session" && req.method() === "POST") {
      creates++;
      session.profile = req.postDataJSON().profile;
      if (profile === "fluido45") Object.assign(session, {fps:45, width:1280, height:720});
      return route.fulfill({json:{session}});
    }
    if (pathname === url) {
      if (req.method() === "DELETE") ends++;
      return route.fulfill({json:{session}});
    }
    if (pathname === `/s/${sid}/`) {
      if (probes++ === 0) return route.fulfill({status:smallPhone ? 404 : 502, body:"starting"});
      session.state = "running";
      return route.fulfill({contentType:"text/html", body});
    }
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    if (profile !== "auto") await page.selectOption("#stream-profile", profile);
    await page.click("#play");
    await page.waitForSelector("#player-modal:modal #stream[src]");
    const finger = opts.hasTouch || hybrid;
    assert.equal(await page.locator("#touch-deck").isVisible(), finger);
    assert.equal(await page.evaluate(() => !!document.fullscreenElement), false);
    assert.equal(session.profile, expected);
    let height = {alto:1080, medio:900, bajo:720, fluido45:720}[expected];
    assert.equal(await page.locator("#stream-profile [value^=fluido]").count(), profile === "fluido45" ? 2 : 0);
    assert.equal(await page.evaluate(() => JSON.parse(sessionStorage.getItem("ldcloud-session")).fps),
      profile === "fluido45" ? 45 : 30);
    const pixels = () => page.waitForFunction(h => {
      const c = document.querySelector("#stream").contentDocument.querySelector("canvas");
      return c?.height === h && c.width === h * 16 / 9;
    }, height);
    await pixels();
    if (testDelay) {
      const child = page.frames().find(f => f.url().endsWith(`/s/${sid}/`));
      const before = probes;
      await child.evaluate(() => {
        Object.assign(stream_client, {transport:"webrtc", codec:"AV1", connection:"ok"});
        window.manualResolution = true;
        window.fps = 25;
        window.videoDelay = 40;
        resizes.length = 0;
      });
      await page.clock.runFor(5500);
      await child.evaluate(() => { window.videoDelay = 3771; });
      if (profile === "auto") {
        await page.clock.runFor(5000);
        assert.deepEqual(await child.evaluate(() => resizes), [720],
          "a multisecond video queue must not wait for the normal 15s cooldown at 25 FPS");
        session.shared_gpu = true;
        await child.evaluate(() => { window.videoDelay = 40; window.fps = 30; });
        await page.clock.runFor(68000);
        assert.deepEqual(await child.evaluate(() => resizes), [720], "do not promote either shared slot above 720p");
        session.shared_gpu = false;
        await page.clock.runFor(35000);
        assert.deepEqual(await child.evaluate(() => resizes), [720], "require healthy video after the other player leaves");
        await page.clock.runFor(34000);
        assert.deepEqual(await child.evaluate(() => resizes), [720, 900]);
        await child.evaluate(() => { webrtcInput.displayId = "display2"; });
        session.shared_gpu = true;
        await page.clock.runFor(7000);
        await child.evaluate(() => { webrtcInput.displayId = "primary"; webrtcInput.isSharedMode = true; });
        await page.clock.runFor(3000);
        assert.deepEqual(await child.evaluate(() => resizes), [720, 900], "leave other displays and viewers alone");
        await child.evaluate(() => { webrtcInput.isSharedMode = false; });
        await page.clock.runFor(3000);
        assert.deepEqual(await child.evaluate(() => resizes), [720, 900, 720],
          "the first automatic session adapts when a second game starts drawing");
      } else {
        await child.evaluate(() => { window.catchUp = true; });
        await page.clock.runFor(6000);
        assert.equal(await child.evaluate(() => refreshes), 1, "ask for a fresh picture on manual profiles");
        await page.clock.runFor(12000);
        assert.deepEqual(await child.evaluate(() => resizes), [], "never override a manual profile");
        await page.click("#options summary");
        await page.selectOption("#live-resolution", "720");
        assert.equal(await page.evaluate(() => localStorage.getItem("ldcloud-quality")), "medio");
      }
      height = 720;
      await pixels();
      assert.equal(probes, before, "lower resolution without reloading the stream");
      if (profile === "medio") {
        const recover = async () => {
          const old = await page.locator("#stream").evaluateHandle(f => f.contentDocument);
          await child.evaluate(() => { window.catchUp = false; window.videoDelay = 1500; });
          await page.clock.runFor(10000);
          await page.waitForFunction(doc => document.querySelector("#stream").contentDocument !== doc, old, {timeout:3000});
          await old.dispose();
          await pixels();
        };
        await recover();
        const recovered = await page.evaluate(() => JSON.parse(sessionStorage.getItem("ldcloud-session")));
        assert.equal(recovered.id, sid);
        assert.equal(recovered.auto, false);
        assert.equal(recovered.height, 720, "reconnect must preserve the in-game choice, not restore 900p");
        assert.equal(await page.inputValue("#live-resolution"), "720");
        assert.equal(creates, 1);
        assert.equal(ends, 0);
        const loads = probes;
        await child.evaluate(() => {
          Object.assign(stream_client, {transport:"webrtc", codec:"AV1"});
          window.manualResolution = true;
          window.videoDelay = 1500;
        });
        await page.clock.runFor(80000);
        assert.equal(probes, loads, "a slow receiver must not enter a reload loop");
        await child.evaluate(() => { window.videoDelay = 40; });
        await page.clock.runFor(62000);
        await recover();
        assert(probes > loads, "a new queue after a minute of live video can recover too");
      }
    }
    if (smallPhone) {
      assert(!await page.locator('#fullscreen').isVisible());
      assert(probes >= 3 && creates === 1, 'recover a cold video 404 without allocating another session');
      await page.setViewportSize({width:844,height:390});
      const original = await page.locator('#stream').boundingBox();
      await page.tap('#focus-view');
      assert((await page.locator('#stream').boundingBox()).width > original.width);
      assert(await page.locator('#move-pad').isVisible());
      await page.tap('#focus-view');
      await page.setViewportSize(opts.viewport);
      const oldFrame = await page.locator('#stream').evaluateHandle(el=>el.contentDocument);
      await page.tap('#retry-video');
      await page.waitForFunction(old=>document.querySelector('#stream').contentDocument!==old,oldFrame);
      await oldFrame.dispose();
      await pixels();
      await page.waitForFunction(()=>!document.querySelector('#retry-video').disabled);
      assert.equal(creates,1);
    }
    if (hybrid && profile === "auto") {
      const child = page.frames().find(f => f.url().endsWith(`/s/${sid}/`));
      await child.evaluate(() => { stream_client.connection = "poor"; });
      await page.clock.runFor(19000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "sustained poor websockets must lower automatic resolution to 480p");
      assert.match(await page.textContent("#stream-status"), /WebSocket · H264 · 30 FPS/);
      await child.evaluate(() => { stream_client.connection = "ok"; });
      await page.clock.runFor(30000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "brief good samples must not oscillate the decoder");
      await page.clock.runFor(35000);
      await pixels();
      assert.equal(await child.evaluate(() => pendingFrames()), 0);
      await child.evaluate(() => {
        stream_client.transport = "webrtc";
        stream_client.path = "relay udp";
        stream_client.codec = "AV1";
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
      assert.match(await page.textContent("#stream-status"), /WebRTC · TURN · AV1 · 30 FPS/);
      await child.evaluate(() => { stream_client.path = "host udp"; window.videoDelay = 40; window.videoDecode = 14; });
      await page.clock.runFor(65000);
      assert.match(await page.textContent("#stream-status"), /WebRTC · Directo · AV1 · 30 FPS/);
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
      await child.evaluate(() => { window.bufferMs = 1400; });
      await page.clock.runFor(6000);
      assert.equal(await child.locator("canvas").evaluate(c => c.height), 480,
        "use the live video jitter buffer when the browser lacks frame timestamps");
      await page.clock.runFor(3500);
      assert.equal(await child.evaluate(() => refreshes), 1, "a late stream at 480p cannot step down further");
      await child.evaluate(() => { window.bufferMs = 4; });
      await page.clock.runFor(68000);
      await pixels();
    }
    const remote = page.frameLocator("#stream").locator("#overlayInput");
    assert.equal(await remote.evaluate(() => document.fullscreenEnabled), false);
    const events = () => remote.evaluate(() => window.events);
    if (!finger) {
      // pointerLockElement can change a frame before Chrome dispatches the event.
      const unlock = () => remote.evaluate(() => new Promise(resolve => {
        document.addEventListener("pointerlockchange", () => resolve(!document.pointerLockElement), {once:true});
        document.exitPointerLock();
      }));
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
      // Simulate Esc being consumed by Chrome instead of reaching Selkies.
      await page.keyboard.press(".");
      assert(await unlock());
      assert.deepEqual(await events(), [["tap",65307]], "unlock after the period cancels logout once");
      await remote.evaluate(() => { window.events.length = 0; });
      // A Selkies reconnect can replace Input without replacing its overlay.
      // The retired window listener must not swallow the first capture click.
      await remote.evaluate(() => {
        const retired = window.webrtcInput;
        retired.inputAttached = false;
        window.webrtcInput = {...retired, inputAttached:true, ldWindowedCapture:false};
        window.captureRequests = 0;
        const request = retired.element.requestPointerLock.bind(retired.element);
        retired.element.requestPointerLock = () => { window.captureRequests++; return request(); };
      });
      await page.waitForFunction(() => document.querySelector("#stream").contentWindow.webrtcInput.ldWindowedCapture);
      // The first gesture aimed at the game captures the mouse by itself and
      // is swallowed so it never reaches the game as a stray shot.
      const before = (await events()).length;
      await remote.click();
      assert.equal(await remote.evaluate(() => window.captureRequests), 1, "exactly one request on a reused overlay");
      await page.waitForFunction(() => {
        const stream = document.querySelector("#stream");
        return stream.contentDocument.pointerLockElement === stream.contentWindow.webrtcInput.element;
      });
      assert.deepEqual((await events()).slice(before), [], "capture click leaked into the game");
      assert(await unlock());
      assert.deepEqual((await events()).slice(before), [], "ordinary unlock must not send Esc to the game");
      await remote.press("w");
      await page.waitForFunction(() => {
        const stream = document.querySelector("#stream");
        return stream.contentDocument.pointerLockElement === stream.contentWindow.webrtcInput.element;
      });
      await page.keyboard.press(".");
      await page.keyboard.press("k");
      assert(await unlock());
      assert.deepEqual((await events()).slice(before), [], "K already cancelled logout before unlocking");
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
      assert(!drag.some(e=>e[0]==='duplicate'), 'Selkies must not process a second copy');
      if (opts.viewport.width===844) await touchGestures(page, remote, send, events);
    }
    for (const action of ["jump","interact","attack","inventory"]) await page.click(`[data-action=${action}]`);
    assert.deepEqual((await events()).filter(e=>e[0]==="tap").map(e=>e[1]), [32,65289]);
    assert.deepEqual((await events()).filter(e=>e[0]==="key" && e[1]===102).map(e=>e[2]), [true,false]);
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
  const context = await browser.newContext({viewport:{width:1160,height:720}, locale:"es-ES"});
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  const sid = "1d000001", control = `/api/session/${sid}`;
  const lan = "https://127.0.0.1:31905";
  let creates = 0, bound = false, probes = 0;
  await context.route(`${lan}/api/status`, route => {
    probes++;
    if (probes === 1) return route.abort();
    return route.fulfill({json:{}});
  });
  await context.route(`${origin}/**`, async route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{
      scoped_sessions:true, public_access:true, sessions_active:0, sessions_available:2,
      lan_url:lan, player_link:bound ? "" : "/p/legacy",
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
      return route.fulfill({json:{resumed:creates > 1,session:{id:sid,state:"running",profile:req.postDataJSON().profile,control_url:control}}});
    }
    if (pathname === control) return route.fulfill({json:{session:{id:sid,state:"running",control_url:control}}});
    if (pathname === `/s/${sid}/`) return route.fulfill({contentType:"text/html",body});
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    await page.waitForSelector("#account-panel:visible");
    assert.equal(probes, 0, "opening Cloud must not contact the player's LAN");
    assert.equal(await page.locator("#lan-link").getAttribute("href"), null);
    await page.click("#lan-check", {timeout:2500});
    await page.waitForSelector("#lan-check:enabled", {timeout:3500});
    assert.equal(await page.locator("#lan-link").getAttribute("href"), null);
    assert(!await page.isVisible("#lan-banner"));
    await page.click("#lan-check", {timeout:2500});
    await page.waitForSelector("#lan-banner:visible", {timeout:2500});
    assert.equal(await page.locator("#lan-link").getAttribute("href"), lan + "/p/legacy");
    assert.equal(await page.locator("#play").isVisible(), false);
    assert.equal(creates, 0, "unauthenticated browser must not create another survivor");
    await page.click("#account-switch");
    await page.fill("#account-username", "testplayer");
    await page.fill("#account-password", "long-test-password-123");
    await page.click("#account-submit");
    await page.waitForSelector("#account-active:visible");
    assert.equal(await page.locator("#lan-link").getAttribute("href"), lan + "/");
    assert.equal(probes, 2, "reuse the reachability check, not the old player link");
    await page.click("#play");
    await page.waitForSelector("#player-modal:modal #stream[src]");
    assert.equal(creates, 1, "registered account creates exactly one active game");
    // An already running tab sees the new cookie too. It must release
    // the iframe rather than reconnect it or offer to end the other tab's game.
    const second = await context.newPage();
    await second.goto(origin);
    await second.waitForSelector("#lan-banner:visible", {timeout:2500});
    assert.equal(await second.locator("#lan-link").getAttribute("href"), lan + "/",
      "another tab can reuse reachability but never a migration link");
    await second.click("#play");
    await second.waitForSelector("#player-modal:modal #stream[src]");
    assert.equal(probes, 2, "switching tabs must not repeat a LAN check");
    await page.waitForSelector("#player-modal:not([open]) #stream:not([src])", {state:"attached",timeout:3000});
    assert(await page.isVisible("#play"));
    assert.equal(await page.evaluate(() => sessionStorage.getItem("ldcloud-session")), null);
    assert.equal(await second.locator("#player-modal").evaluate(el => el.open), true);
    assert.equal(creates, 2);
    assert.deepEqual(errors,[]);
    console.log("PASS account identity guard and live tab handoff");
  } finally { await context.close(); }
}

async function exerciseQueue(browser) {
  const page = await browser.newPage({locale:"es-ES"});
  await page.clock.install();
  await page.addInitScript(() => Object.defineProperty(navigator, "mediaCapabilities", {value:undefined}));
  const posts = [];
  let available = 0;
  await page.route(`${origin}/**`, route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{
      scoped_sessions:true, public_access:true, sessions_active:2-available, sessions_available:available,
      max_sessions:2, queue:2, account:{username:"waitingplayer"}
    }});
    if (pathname === "/api/session") {
      posts.push(req.postDataJSON());
      return route.fulfill({json:available ? {cancelled:true} : {queued:true, queue_id:"ticket", position:3}});
    }
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    await page.waitForSelector("#play:visible");
    assert(!/cola/.test(await page.textContent("#message")), "the total queue is not this player's position");
    await page.selectOption("#stream-profile", "bajo");
    await page.click("#play");
    await page.waitForFunction(() => document.querySelector("#message").textContent.includes("Esperando"));
    assert(await page.isDisabled("#play"));
    await page.clock.runFor(10000);
    assert.deepEqual(posts, [{profile:"bajo"}]);
    available = 1;
    await page.clock.runFor(10000);
    await page.waitForSelector("#play:visible:enabled");
    assert.deepEqual(posts[1], {profile:"bajo", queue_id:"ticket"});
    await page.clock.runFor(15000);
    assert.equal(posts.length, 2, "a cancelled ticket must not try to take over the session again");
  } finally { await page.close(); }
  console.log("PASS queue retry and cancellation");
}

async function exerciseCodecs(browser) {
  const page = await browser.newPage();
  const requests = [];
  await page.route(`${origin}/**`, route => {
    const req = route.request(), pathname = new URL(req.url()).pathname;
    if (pathname === "/api/status") return route.fulfill({json:{public_access:true, scoped_sessions:true,
      sessions_active:0, max_sessions:2, sessions_available:2, account:{username:"testplayer"}}});
    if (pathname === "/api/session") {
      requests.push(req.postDataJSON());
      return route.fulfill({json:{cancelled:true}});
    }
    return route.fulfill({path:path.join(web, pathname === "/" ? "index.html" : pathname)});
  });
  try {
    await page.goto(origin);
    await page.selectOption("#stream-profile", "medio");
    for (const test of ["h264", "both", "neither", "missing", "partial", "failed", "hung"]) {
      await page.evaluate(mode => {
        Object.defineProperty(navigator, "mediaCapabilities", {configurable:true, value:{
          async decodingInfo({type, video}) {
            if (mode === "failed") throw Error("unavailable");
            if (mode === "hung") return new Promise(() => {});
            if (mode === "missing") return {supported:true};
            if (mode === "partial" && video.contentType === "video/AV1") return {powerEfficient:false};
            const hardware = mode === "both" || (["h264", "partial"].includes(mode) && video.contentType === "video/H264");
            return {supported:type === "webrtc" && video.height === 900 && video.width === 1600
                && video.bitrate === 16000000 && video.framerate === 30,
              powerEfficient:hardware, smooth:true};
          }
        }});
      }, test);
      const response = page.waitForResponse(r => r.url() === origin+"/api/session", {timeout:2500});
      await page.click("#play");
      await response;
      assert.equal(requests.at(-1).prefer_h264 === true, test === "h264", test);
      assert.equal(requests.at(-1).profile, "medio");
      await page.waitForSelector("#play:visible:enabled");
    }
  } finally { await page.close(); }
  console.log("PASS WebRTC decoder preference and time-bounded fallback");
}

(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROME_BIN});
  try {
    if (!process.argv.includes("--lifecycle-only")) {
      await exerciseCodecs(browser);
      await exerciseIdentityGuard(browser);
      await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","medio");
      await exercise(browser,{viewport:{width:390,height:844},deviceScaleFactor:2,isMobile:true,hasTouch:true},"auto","bajo");
      await exercise(browser,{viewport:{width:844,height:390},deviceScaleFactor:2,isMobile:true,hasTouch:true},"bajo","bajo");
      await exercise(browser,{viewport:{width:1024,height:768},deviceScaleFactor:1},"auto","bajo",{hybrid:true});
      await exercise(browser,{viewport:{width:1160,height:720},deviceScaleFactor:1},"alto","alto");
      await exercise(browser,{viewport:{width:1160,height:720},deviceScaleFactor:1},"fluido45","fluido45");
      await exercise(browser,{viewport:{width:1920,height:1080},deviceScaleFactor:1},"auto","medio");
      await exercise(browser,{viewport:{width:1920,height:1080},deviceScaleFactor:1},"auto","bajo",{occupied:1});
      await exercise(browser,{viewport:{width:1920,height:1080},deviceScaleFactor:1},"medio","medio",{occupied:1});
    }
    await exerciseQueue(browser);
    await exerciseSessionEnd(browser);
    await exerciseSessionEnd(browser,{status:401,hidden:true});
    await exerciseSessionEnd(browser,{scoped:false,status:404});
    await exerciseSessionEnd(browser,{status:404,duringConnect:true});
  } finally { await browser.close(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
