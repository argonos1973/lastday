/* Run after BotPlanContinuityRegression.gd: use actual serialized telemetry. */
const fs = require("fs");
const assert = require("assert");
const vm = require("vm");
const {render} = require("../web/bot_plans.js");
const states = JSON.parse(fs.readFileSync("build/tmp/phase1-monitor-states.json", "utf8"));
const carlos = state => state.bots.find(b => b.bot_id === 902);
for (const lang of ["es", "en"]) {
  for (const state of states) {
    const b = carlos(state), html = render(b, lang);
    assert(html.includes("plan-panel"));
    assert(!html.includes("undefined") && !html.includes("NaN"), `${lang} ${state.test_label}`);
    if (b.planning.plan.id) assert(html.includes(`data-plan-state="${b.planning.plan.state}"`));
  }
  assert(render(carlos(states.find(s=>s.test_label==="sleeping")),lang).includes("SUSPENDED"));
  assert(render(carlos(states.find(s=>s.test_label==="resumed")),lang).includes(lang==="es"?"Plan reanudado":"Plan resumed"));
  const legacy = {...carlos(states[0])}; delete legacy.planning;
  assert(render(legacy,lang).includes("plan-legacy"));
  const hostile = JSON.parse(JSON.stringify(carlos(states[0])));
  hostile.planning.plan.goal = '<img src=x onerror="alert(1)">';
  assert(!render(hostile,lang).includes("<img"), "escaped telemetry");
  const html = fs.readFileSync(`tools/web/bot_monitor${lang==="en"?"_en":""}.html`,"utf8");
  for (const match of html.matchAll(/<script>([\s\S]*?)<\/script>/g)) new vm.Script(match[1]);
  assert(html.includes('setInterval(pollStatus, 2000)'));
  assert(html.includes('coast_map_features.js') && html.includes('coast_map_overlay.js'), 'coastal map scripts loaded');
  assert(html.includes('id="mapBeach"') && html.includes('id="mapSouth"'), 'separate south coast and farm views');
  assert(html.includes('id="mapNorth"') && html.includes('data-region="norte"'), 'north valley shortcut present');
  assert(html.includes('drawCoastMapLayer(ctx, toScreen, mapView.halfSpan)'), 'coastal layer rendered under grid');
  for (const section of ["renderMap", "renderChat", "renderBots", "food_eaten", "relationships", "inventory", "ai_stats", "renderHeader"]) assert(html.includes(section), section);
}
const sleeping = carlos(states.find(s=>s.test_label==="sleeping"));
const resumed = carlos(states.find(s=>s.test_label==="resumed"));
assert.equal(sleeping.planning.plan.id,resumed.planning.plan.id);
assert.equal(sleeping.planning.plan.step,resumed.planning.plan.step);
assert(sleeping.planning.plan.suspended_seconds>=8*3600);
assert(sleeping.planning.plan.active_seconds<2);
const all = states.flatMap(s=>carlos(s).planning.history);
for(const type of ["plan_started","plan_suspended","plan_resumed","step_completed","plan_completed","plan_failed","plan_cancelled","loot_result"]) assert(all.some(e=>e.type===type),type);
for (const file of ["coast_map_overlay.js", "coast_map_features.js"]) new vm.Script(fs.readFileSync(`tools/web/${file}`, "utf8"));
const featureContext = {window:{}};
vm.createContext(featureContext);
vm.runInContext(fs.readFileSync("tools/web/coast_map_features.js", "utf8"), featureContext);
const coastFeatures = featureContext.window.COAST_MAP_FEATURES;
const west = coastFeatures.west;
const north = coastFeatures.north;
assert(north, "northern valley survey embedded");
assert.deepEqual(north.bounds, [-896, -1408, 840, -640], "northern valley and coastal mountain bounds");
assert.deepEqual(north.trail[0], [-127, -493], "northern trail starts in the Summit forest");
assert.deepEqual(north.trail.at(-1), north.refuge, "northern trail reaches the refuge");
assert(north.lake.length >= 64 && north.ridges.every(rings => rings.length), "northern lake and relief contours");
assert(north.landing[0] === -486 && north.landing[1] === -1246, "northern helicopter clearing marked");
assert(north.river.length > 100 && north.river[0][0] === -476 && north.river.at(-1).join() === "526,-235",
  "northern outflow continues to the existing river mouth");
for (let i = 1; i < north.river.length; ++i) {
  const dx = north.river[i][0]-north.river[i-1][0], dz = north.river[i][1]-north.river[i-1][1];
  assert(dx*dx+dz*dz < 18*18, "continuous northern outflow polyline");
}
assert(north.relief.heights[0].length > 100, "coastal mountain relief embedded");
assert.equal(north.coast_trails.length,2,"separate beach and collado branches");
assert.deepEqual(north.coast_trails[0][0],[-114.5,-661],"coastal trail starts on the existing lake trail");
assert.deepEqual(north.coast_trails[0].at(-1),[532,-680],"coastal trail reaches the northern beach");
assert.deepEqual(north.coast_trails[1].at(-1),[500,-1200],"collado trail reaches the high vegetated flank");
assert.equal(west.houses.length,17,"San Miguel houses");
assert.equal(west.streams.length,3,"western tributaries");
assert.deepEqual(west.trail.at(-1),west.road[0],"Summit trail meets the western road");
const pass = west.channels.west_pass;
for (const [x,z] of [pass[0],pass.at(-1)]) {
  assert(west.river.some(([rx,rz])=>rx===x && rz===z),"the western river and Summit reach share both banks");
}
assert.deepEqual(coastFeatures.islands.map(i => i.id), ["cay", "salt", "north", "faro", "aguja"], "all five island coast contours");
assert(coastFeatures.islands.every(i => i.points.length >= 20), "real island coast contours");
const {sea,south,shore,beach,beach_width} = coastFeatures;
assert.deepEqual(sea, [500, -1408, 2250, 1180], "sea covers the northern coast and expanded valley");
assert.equal(sea[3], south.bounds[3]);
assert.equal(shore[0][1], sea[1]);
assert.equal(shore.at(-1)[1], sea[3]);
assert.equal(beach[3], sea[3]);
assert.equal(beach_width,11);
assert(shore.some(([,z])=>Math.abs(z-south.bounds[1])<=4),"shore sampling crosses the former southern edge without a gap");
assert(shore.every(([x,z],i)=> !i || (z>shore[i-1][1] && z-shore[i-1][1]<=8)), "ordered shore with no duplicate or missing section");
// Reference samples of EastCoast.shore_x before, across and after the old limit.
for (const [z,x] of [[-1408,802.28],[-1200,768.49],[-640,528.7],[696,501.3],[904,501.29],[1016,502.12],[1180,509.25]]) {
  const sample = shore.find(p=>p[1]===z);
  assert(sample && Math.abs(sample[0]-x)<.01, "coast position at z="+z);
}
assert(coastFeatures.military_sites.length === 2 && coastFeatures.station && coastFeatures.pier, "coastal landmarks present");
console.log("BotPlanMonitorRegression errors=0 (ES/EN, real Godot telemetry)");
