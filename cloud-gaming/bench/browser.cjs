// A private Chrome per stream. Only the browser clock measures the round trip;
// neither the server's wall time nor the HTTP status RTT participates.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { chromium } = require("playwright");
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));

function instrument({h264_only, check_backlog}) {
  const peers = new Set();
  let videoPeer, pairId;
  window.visibleVideo = () => [...document.querySelectorAll("video")].find(v =>
    v.getClientRects().length && v.readyState >= 2 && v.videoWidth);
  window.RTCPeerConnection = new Proxy(window.RTCPeerConnection, {
    construct(target, args) {
      const pc = new target(...args);
      peers.add(pc);
      if (check_backlog) {
        // Selkies requests a maximum playout delay of zero on every packet.
        // Simulate a receiver without that optional extension: otherwise
        // Chrome accepts jitterBufferTarget but never builds the test queue.
        const setRemote = pc.setRemoteDescription.bind(pc);
        pc.setRemoteDescription = desc => setRemote({type: desc.type,
          sdp: desc.sdp.replace(/^a=extmap:.*\/playout-delay.*\r?\n/gm, "")});
      }
      if (h264_only) {
        const answer = pc.createAnswer.bind(pc);
        // Keep the evidence free of SDP addresses, ICE data and credentials.
        const codecs = sdp => [...new Set([...sdp.matchAll(/^a=rtpmap:\d+ (\w+)\/90000/gmi)].map(m => m[1]))];
        pc.createAnswer = async options => {
          const h264 = RTCRtpReceiver.getCapabilities("video").codecs.filter(c => c.mimeType.toLowerCase() === "video/h264");
          const probe = {offer: codecs(pc.remoteDescription.sdp), h264: h264.length, directions: []};
          window.codecProbe = probe;
          try {
            if (!h264.length) throw Error("Receiver does not support H.264");
            for (const transceiver of pc.getTransceivers()) {
              if (transceiver.receiver.track.kind !== "video") continue;
              probe.directions.push(transceiver.direction);
              transceiver.setCodecPreferences(h264);
            }
            const local = await answer(options);
            probe.answer = codecs(local.sdp);
            return local;
          } catch (error) {
            probe.error = error.name;
            throw error;
          }
        };
        pc.addEventListener("connectionstatechange", () => {
          if (window.codecProbe) window.codecProbe.state = pc.connectionState;
        });
      }
      return pc;
    }
  });
  window.sample = async () => {
    for (const pc of peers) {
      if (pc.connectionState !== "connected") continue;
      let report, v, selected;
      for (let i = 0; i < 3; i++) {
        report = await pc.getStats();
        v = [...report.values()].find(s => s.type === "inbound-rtp" && s.kind === "video" && s.framesDecoded);
        if (!v) break;
        selected = report.get(report.get(v.transportId)?.selectedCandidatePairId);
        if (!selected) break;
        if (videoPeer && (pc !== videoPeer || pairId !== selected.id)) throw Error("Video ICE pair changed");
        videoPeer = pc;
        pairId = selected.id;
        // Chrome can briefly report the selected pair as in-progress during
        // a check. Reread the whole report, never borrow a previous RTT.
        if (selected.state !== "in-progress" || i === 2) break;
        await new Promise(resolve => setTimeout(resolve, 60));
      }
      if (!v) continue;
      if (check_backlog) window.videoReceiver = pc.getReceivers().find(r => r.track.id === v.trackIdentifier);
      const pair = selected?.state === "succeeded" ? selected : undefined;
      const local = report.get(pair?.localCandidateId), remote = report.get(pair?.remoteCandidateId);
      const stats = window.stream_stats?.latest;
      return {
        ms: performance.now(), codec: report.get(v.codecId)?.mimeType, decoder: v.decoderImplementation,
        decoder_type: window.stream_client?.decoder, decoder_evidence: window.stream_client?.decoder_evidence,
        efficient_decoder: v.powerEfficientDecoder,
        protocol: local?.protocol, local: local?.candidateType, remote: remote?.candidateType,
        rtt: pair?.currentRoundTripTime * 1000, jitter: v.jitter * 1000,
        width: v.frameWidth, height: v.frameHeight, fps: v.framesPerSecond,
        received: v.framesReceived, decoded: v.framesDecoded, dropped: v.framesDropped, lost: v.packetsLost, bytes: v.bytesReceived,
        retransmitted: v.retransmittedBytesReceived, headers: v.headerBytesReceived, keyframes: v.keyFramesDecoded,
        decode: v.totalDecodeTime, buffer: v.jitterBufferDelay, emitted: v.jitterBufferEmittedCount,
        processing: v.totalProcessingDelay, freezes: v.freezeCount, freezeSeconds: v.totalFreezesDuration,
        presented: window.shown, capture: window.stream_info?.capture, hardware: window.stream_info?.hardware,
        zero_copy: window.stream_info?.zero_copy, encoder: window.stream_info?.encoder,
        target_mbps: stats?.target_mbps, video_mbps: stats?.video_mbps, peak_mbps: stats?.peak_mbps,
        encoded_fps: stats?.encoded_fps, pipeline_ms: stats?.pipeline_ms, encode_ms: stats?.encode_ms, send_ms: stats?.send_ms
      };
    }
    throw Error("No active WebRTC video");
  };
}

function observe(checkHud) {
  window.postMessage({type: "statsOpen", open: true}, location.origin);
  const video = window.visibleVideo();
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 1;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  window.delays = [];
  window.displayDelays = [];
  window.gaps = [];
  window.shown = 0;
  let previous = 0;
  addEventListener("keydown", event => {
    if (event.code === "KeyQ" && !event.repeat) window.sent = performance.now();
  }, true);
  function frame(now, metadata) {
    window.shown = metadata.presentedFrames;
    if (window.started) {
      const time = metadata.expectedDisplayTime;
      if (previous && time > previous) window.gaps.push(time - previous);
      if (metadata.receiveTime > 0 && time >= metadata.receiveTime)
        window.displayDelays.push(time - metadata.receiveTime);
      previous = time;
    }
    if (!window.started || window.sent) {
      ctx.drawImage(video, 40, 40, 1, 1, 0, 0, 1, 1);
      const [r, g, b] = ctx.getImageData(0, 0, 1, 1).data;
      if (checkHud) window.hudColor = [r, g, b].map(x => x > 175 ? "1" : x < 65 ? "0" : "?").join("");
      if (b > 175 && r < 65 && g < 65) window.armed = true;
      const red = r > 175 && g < 65 && b < 65;
      const green = g > 175 && r < 65 && b < 65;
      if (window.armed && red && !window.started) window.started = now;
      if (window.sent && (window.delays.length % 2 ? red : green)) {
        window.delays.push(Math.max(now, metadata.expectedDisplayTime) - window.sent);
        window.sent = 0;
      }
    }
    video.requestVideoFrameCallback(frame);
  }
  video.requestVideoFrameCallback(frame);
}

async function exerciseHud(page) {
  // Every acknowledgement comes back in the video after the game state
  // changes. Tab count alone says nothing about the native cursor.
  const waitFor = (color, timeout = 5000) =>
    page.waitForFunction(expected => window.hudColor === expected, color, {timeout});
  const locked = () => page.evaluate(() => document.pointerLockElement === window.webrtcInput.element);
  await waitFor("011", 540000);
  await page.keyboard.press("Tab", {delay: 50});
  await waitFor("101");
  assert(await locked(), "Browser released the inventory cursor");
  await page.mouse.move(400, 350, {steps: 5});
  await page.keyboard.press("Tab", {delay: 50});
  await waitFor("110");
  assert(await locked(), "Browser lost capture on inventory close");
  await page.mouse.move(480, 350, {steps: 8});
  await page.keyboard.down("ArrowUp");
  await page.keyboard.down("Shift");
  await waitFor("111");
  await page.keyboard.up("Shift");
  await page.keyboard.up("ArrowUp");
}

async function measure({port, password}, options) {
  const browser = await chromium.launch({executablePath: process.env.CHROME_BIN,
    args: ["--autoplay-policy=no-user-gesture-required", "--disable-background-networking"]});
  try {
    const page = await browser.newPage({viewport: {width: options.width, height: options.height},
      httpCredentials: {username: "ubuntu", password}});
    const errors = [];
    page.on("pageerror", error => errors.push(error.name));
    await page.addInitScript(instrument, {h264_only: options.h264_only});
    await page.goto(`http://127.0.0.1:${port}/`, {waitUntil: "domcontentloaded"});
    try {
      await page.waitForFunction(w => window.webrtcInput?.inputAttached &&
        window.visibleVideo()?.videoWidth === w, options.width, {timeout: 45000});
    } finally {
      if (options.h264_only) console.error("Codec probe:", await page.evaluate(() => window.codecProbe));
    }
    for (const script of ["tablet.js", "game-controls.js"])
      await page.addScriptTag({path: path.join(__dirname, "../web/assets", script)});
    await page.click("#ld-controls-hint button:enabled");
    await page.waitForFunction(() => document.pointerLockElement === window.webrtcInput.element);
    await page.evaluate(observe, options.check_hud);
    if (options.check_hud) await exerciseHud(page);
    await page.waitForFunction(() => window.started, null, {timeout: 540000});
    const samples = [await page.evaluate(() => sample())];
    const end = Date.now() + (options.seconds - 3) * 1000;
    for (let i = 1; Date.now() < end; ++i) {
      await page.keyboard.press("q", {delay: 25});
      await page.waitForFunction(n => window.delays.length === n, i, {timeout: 3500});
      await sleep(470);
      samples.push(await page.evaluate(() => sample()));
    }
    const {delays, displayDelays, gaps} = await page.evaluate(() => ({
      delays: window.delays, displayDelays: window.displayDelays, gaps: window.gaps
    }));
    const p95 = list => list.length ? list.sort((x,y) => x-y)[Math.ceil(list.length * .95) - 1] : null;
    const sorted = [...delays].sort((a,b) => a-b);
    const pct = f => sorted[Math.ceil(sorted.length * f) - 1];
    const a = samples[0], b = samples.at(-1), diff = key => b[key] - a[key];
    assert(delays.length >= 10 && samples.every(s => s.width === options.width && s.height === options.height));
    assert(b.codec && samples.every(s => s.codec === b.codec), "Video codec changed during measurement");
    assert(b.local && b.remote && b.protocol &&
      samples.every(s => s.local === b.local && s.remote === b.remote && s.protocol === b.protocol),
      "Missing or changing video ICE path during measurement");
    assert(diff("presented") > 0 && diff("decoded") > 0 && diff("received") > 0 && diff("emitted") > 0);
    const negotiation = options.h264_only ? await page.evaluate(() => window.codecProbe) : undefined;
    assert.deepEqual(errors, [], "Uncaught error in the camera page");
    return {version: browser.version(), negotiation, samples, delays, result: {
      count: delays.length, input_p50: pct(.5), input_p95: pct(.95), input_max: pct(1),
      display_p95: p95(displayDelays), callback_gap_p95: p95(gaps), callback_gap_max: gaps.at(-1),
      received_fps: 1000 * diff("received") / diff("ms"), decoded_fps: 1000 * diff("decoded") / diff("ms"),
      presented_fps: 1000 * diff("presented") / diff("ms"), bitrate_mbps: .008 * diff("bytes") / diff("ms"),
      decode_ms: 1000 * diff("decode") / diff("decoded"), buffer_ms: 1000 * diff("buffer") / diff("emitted"),
      dropped: diff("dropped"), lost: diff("lost"), freezes: diff("freezes"), codec: b.codec,
      path: [b.local, b.protocol, b.remote]
    }};
  } finally { await browser.close(); }
}

module.exports = { instrument };
if (require.main === module) {
  const options = JSON.parse(fs.readFileSync(0, "utf8"));
  Promise.all(options.slots.map(slot => measure(slot, options))).then(data => console.log(JSON.stringify(data))).catch(e => {
    console.error(e.message.split("\n")[0]);
    process.exitCode = 1;
  });
}
