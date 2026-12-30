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
  hostile.road_decision = {vehicle_id:"<img>",reason:"fuel",fuel:0.5,fuel_needed:22};
  assert(!render(hostile,lang).includes("<img"), "escaped telemetry");
  assert(render(hostile,lang).includes(lang==="es"?"Falta combustible para volver":"Not enough return fuel"));
  const driver = {...carlos(states[0]),flight_journey:{road:[[1,2],[4,5]],aircraft_id:"senda_2",returning:true}};
  assert(render(driver,lang).includes(lang==="es"?"senda_2 · Vuelta":"senda_2 · Return"), "restored driver without decision history");
  const html = fs.readFileSync(`tools/web/bot_monitor${lang==="en"?"_en":""}.html`,"utf8");
  for (const match of html.matchAll(/<script>([\s\S]*?)<\/script>/g)) new vm.Script(match[1]);
  assert(html.includes('setInterval(pollStatus, 2000)'));
  assert(html.includes('coast_map_features.js') && html.includes('coast_map_overlay.js'), 'coastal map scripts loaded');
  assert(html.includes('id="mapBeach"') && html.includes('id="mapSouth"'), 'separate south coast and farm views');
  assert(html.includes('id="mapNorth"') && html.includes('data-region="norte"'), 'north valley shortcut present');
  assert(html.includes('data-region="cordillera"') && html.includes('data-region="minas"'), 'range and mine shortcuts present');
  assert(html.includes('data-region="lince"') && html.includes('drawLinceVehicles'), 'Lince shortcut and vehicle telemetry');
  for (const name of ["observatorio","llanuras","tejeras","ferrera","aeropuerto","pantano","salinas","archipielago"])
    assert(html.includes(`data-region="${name}"`), lang+" "+name+" shortcut");
  assert(html.includes('id="mapIsland"'), "individual island selector");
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
assert.deepEqual(north.bounds, [-5760, -2432, 840, -640], "full northwestern survey");
assert.deepEqual(north.valley_bounds, [-896, -1408, 840, -640], "keep the close valley view");
assert.deepEqual(north.trail[0], [-155, -248], "northern trail starts on the Summit road");
assert.deepEqual(north.trail.at(-1), north.refuge, "northern trail reaches the refuge");
assert.deepEqual(north.pass[0], north.refuge, "western pass continues without a gap");
assert.deepEqual(north.pass.at(-1), [-3681,420], "pass reaches the road across the dam");
assert.deepEqual(north.mine.landing, [-2176,-964], "mine landing pad");
const base = north.airbase;
assert(base.pads.length===4 && base.hangars.length===3 && base.parking.length===2);
assert(base.gates.every(g=>north.pass.some(p=>p[0]===g[0] && p[1]===g[1])), "both access roads start on the pass");
assert.deepEqual([base.roads[0][0],base.roads[0].at(-1)],base.gates);
const mine = north.mine;
assert.deepEqual(mine.access.at(-1), mine.landing);
assert.deepEqual(mine.site, [-2152,-1032], "La Veta entrance");
assert.deepEqual(mine.approach.at(-1), mine.site);
assert.deepEqual(mine.galleries[0], mine.site);
for (const approach of [mine.approach,mine.access]) {
  assert(north.pass.some(p=>p.join()===approach[0].join()), "entrance and pad join the surface trail");
}
assert.deepEqual(mine.levels.map(p=>p[2]),[-20,-40,-60]);
assert.equal(mine.headings.length, mine.levels.length);
mine.headings.forEach((drive,i)=>{
  assert.deepEqual(drive[0],mine.levels[i].slice(0,2));
  assert(mine.galleries.some(p=>p.join()===drive[0].join()),"side drive joins the decline");
});
const drives = [...mine.headings,mine.galleries];
assert.equal(new Set(drives.map(d=>d.at(-1).join())).size,4,"four distinct working faces");
assert.deepEqual(drives.flat().filter(p=>p[1]>=mine.site[1]),[mine.site],"no second exit onto the bench");
assert.equal(north.pumps.length,4,"all mountain water stops mapped");
assert(north.lake.length >= 64 && north.ridges.every(rings => rings.length), "northern lake and relief contours");
assert(north.landing[0] === -486 && north.landing[1] === -1246, "northern helicopter clearing marked");
assert(north.river.length > 100 && north.river[0][0] === -476 && north.river.at(-1).join() === "526,-235",
  "northern outflow continues to the existing river mouth");
for (let i = 1; i < north.river.length; ++i) {
  const dx = north.river[i][0]-north.river[i-1][0], dz = north.river[i][1]-north.river[i-1][1];
  assert(dx*dx+dz*dz < 18*18, "continuous northern outflow polyline");
}
assert(north.river_banks.length>100 && !west.channels.north_river, "one surveyed water ribbon including both banks");
for (const side of [-1,1]) {
  assert(north.river_banks.some(([x,z])=>Math.abs(z+239)<.5 && Math.abs(x-437-side*5.3)<.2),
    "each bank reaches the historic outlet");
}
assert(Math.hypot(north.ford[0]+110,north.ford[1]+638)<2, "trail crosses the outflow at the ford");
const r=north.relief;
assert.deepEqual(r.origin,north.bounds.slice(0,2));
assert.equal((r.heights[0].length-1)*r.step,north.bounds[2]-north.bounds[0],"relief covers range, valley and coast");
assert.equal(r.heights[(-1008-r.origin[1])/r.step][(-2176-r.origin[0])/r.step],76,"mine yard elevation matches the pass");
assert(r.forest.some(row=>row.slice(0,100).some(Boolean)), "western forest not lost when shifting the survey");
assert.equal(north.coast_trails.length,2,"separate beach and collado branches");
assert.deepEqual(north.coast_trails[0][0],[-114.5,-661],"coastal trail starts on the existing lake trail");
assert.deepEqual(north.coast_trails[0].at(-1),[532,-680],"coastal trail reaches the northern beach");
assert.deepEqual(north.coast_trails[1].at(-1),[500,-1200],"collado trail reaches the high vegetated flank");
const high = north.high;
assert.deepEqual(high.trails[0][0], north.coast_trails[1].at(-1), "high route begins on the coastal saddle");
assert.deepEqual(high.trails[0].at(-1), high.observatory, "high route reaches the station");
assert.equal(high.huts.length,3);
for (const line of high.trails.slice(1,4)) {
  assert(north.pass.some(p=>p.join()===line[0].join()), "high approach starts on the pass");
  assert(high.trails[0].some(p=>p.join()===line.at(-1).join()), "high approach meets ridge");
}
for (const point of [...high.huts,high.lookout])
  assert(high.trails.some(line=>line.at(-1).join()===point.join()), "hut or lookout joined by a path");
assert.equal(west.houses.length,17,"San Miguel houses");
assert.equal(west.streams.length,3,"western tributaries");
assert.deepEqual(west.trail.at(-1),west.road[0],"Summit trail meets the western road");
const pass = west.channels.west_pass;
for (const [x,z] of [pass[0],pass.at(-1)]) {
  assert(west.river.some(([rx,rz])=>rx===x && rz===z),"the western river and Summit reach share both banks");
}
assert.deepEqual(coastFeatures.islands.map(i => i.id), ["cay", "salt", "north", "faro", "aguja",
  "brezo","alisos","vigia","junco","arco","horizonte"], "island IDs in game order");
assert(coastFeatures.islands.every(i => i.points.length >= 20), "real island coast contours");
function onLand(island,[x,z]) {
  let inside = false;
  island.points.forEach(([ax,az],i) => {
    const [bx,bz] = island.points.at(i-1);
    if ((az>z)!==(bz>z) && x<ax+(bx-ax)*(z-az)/(bz-az)) inside = !inside;
  });
  return inside;
}
const alisos = coastFeatures.islands.find(i=>i.id==="alisos");
assert(onLand(alisos,[2718,550]) && !onLand(alisos,[2718,610.5]) && onLand(alisos,[2718,650]),
  "both headlands and the open 75 m inlet at Alisos");
for (const [index,island] of coastFeatures.islands.entries()) {
  const {rod,pump,hut,pad} = island;
  assert(island.contours.length>=3 && island.trees.length>0 && island.trees.every(p=>onLand(island,p)),
    island.id+" relief and dry woodland");
  for (const point of index<5 ? [rod,pump] : [rod,pump,hut,pad])
    assert(onLand(island,point), island.id+" supplies and landing on the same island");
}
assert.equal(coastFeatures.buoys.length,36);
const {sea,south,plains,shore,beach,beach_width} = coastFeatures;
assert.deepEqual(sea, [500, -2432, 6240, 5568], "sea reaches the outer islands, southern plains and north coast");
assert.equal(sea[3], plains.bounds[3]);
assert.equal(sea[1], north.bounds[1]);
assert.deepEqual(plains.bounds,[-5760,1260,500,5568]);
assert.equal(plains.bounds[1],coastFeatures.mainland[3]);
const valley = west.relief;
assert.deepEqual(valley.origin,coastFeatures.mainland.slice(0,2));
assert.equal(valley.origin[0]+(valley.heights[0].length-1)*valley.step,west.road[0][0]);
assert(valley.forest.some(row=>row.some(Boolean)), "surveyed forest in Valdebruma");
for (const [edge,neighbor,row] of [[valley.heights[0],r,-1],[valley.heights.at(-1),plains.relief,0]]) {
  assert(edge.every((h,i)=>{
    const x=valley.origin[0]+i*valley.step;
    return h===neighbor.heights.at(row)[(x-neighbor.origin[0])/neighbor.step];
  }), "western relief meets the neighboring survey at the same height");
}
const [reservoir,airport,east,farms,ring] = plains.roads;
assert(south.road.some(p=>p.join()===farms[0].join()), "farm spur on the valley loop");
assert.deepEqual(reservoir.at(-1),plains.town);
assert.deepEqual(airport[0],plains.town);
assert.deepEqual(airport.at(-1),plains.airport);
assert.deepEqual(ring[0],plains.airport);
assert.deepEqual(ring.at(-1),farms.at(-1));
assert.deepEqual(east.at(-1),farms.at(-1));
assert.equal(plains.runway[2]*2,1200);
assert.equal(plains.hangars.length,5);
for (const airfield of [base,plains]) {
  assert.equal(airfield.tents.length,2);
  assert.equal(new Set([airfield.tower,...airfield.tents].map(pt=>pt.join())).size,3,"tower and two supply tents");
}
assert.equal(plains.fuel.length,5,"Ferrera, La Vega and three roadside fuel stops");
assert.equal(new Set([...coastFeatures.fuel,...plains.fuel].map(p=>p.join())).size,9,"nine distinct fuel sites");
assert.equal(plains.pumps.length,11);
const village = plains.tejeras;
assert.deepEqual(village.pos,[240,1972]);
assert.deepEqual(village.houses.map(h=>h.id).sort(),["tejeras_botica","tejeras_ermita","tejeras_horno","tejeras_olmo","tejeras_venta"]);
assert(plains.pumps.some(p=>p.join()===village.pump.join()),"plaza water");
assert(farms.some(p=>p.join()===village.turn.join()) && plains.tracks.some(line=>line[0].join()===village.turn.join()
  && Math.hypot(line.at(-1)[0]-village.pos[0],line.at(-1)[1]-village.pos[1])<=15),"a lane links the village to the farm road");
assert.equal(plains.banks.length,4);
const marsh = plains.marsh;
const wet = ([x,z]) => (marsh.rows[Math.floor((z-marsh.bounds[1])/marsh.step)] || [])
  .filter(edge=>edge*marsh.step<=x-marsh.bounds[0]).length%2===1;
for (const [x,z] of plains.banks) {
  assert(!wet([x,z]),"dry fishing landing");
  assert([[10,0],[-10,0],[0,10],[0,-10]].some(([a,b])=>wet([x+a,z+b])), "fishing landing touches the marsh");
}
assert.equal(shore[0][1], sea[1]);
assert.equal(shore.at(-1)[1], sea[3]);
assert.equal(beach[3], sea[3]);
assert.equal(beach_width,11);
assert(shore.some(([,z])=>Math.abs(z-south.bounds[1])<=4),"shore sampling crosses the former southern edge without a gap");
assert(shore.every(([x,z],i)=> !i || (z>shore[i-1][1] && z-shore[i-1][1]<=8)), "ordered shore with no duplicate or missing section");
// Reference samples of EastCoast.shore_x before, across and after the old limit.
for (const [z,x] of [[-2432,804.09],[-1408,802.28],[-1200,768.49],[-640,528.7],[696,501.3],[904,501.29],
    [1016,502.12],[1176,507.02],[1184,507.29],[4696,505.15],[5568,502.52]]) {
  const sample = shore.find(p=>p[1]===z);
  assert(sample && Math.abs(sample[0]-x)<.01, "coast position at z="+z);
}
assert(coastFeatures.military_sites.length === 2 && coastFeatures.station && coastFeatures.pier, "coastal landmarks present");
const {salinas, pier} = coastFeatures;
assert(salinas.pos[1]-pier.pos[1]>4000, "Salinas serves the far southern coast");
assert.deepEqual(salinas.road[0],plains.stops[6], "pier access from Salinas");
assert.equal(salinas.ramp[2],salinas.head[0], "ramp reaches the quay");
assert(salinas.ramp[0]<sea[0] && salinas.head[0]>sea[0], "pier spans the shoreline");
console.log("BotPlanMonitorRegression errors=0 (ES/EN, real Godot telemetry)");
