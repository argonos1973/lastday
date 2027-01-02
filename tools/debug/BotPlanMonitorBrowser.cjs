/* Optional browser integration, using the same real Godot regression snapshots.
   PLAYWRIGHT_MODULE points at an installed Playwright package. No production writes. */
const fs = require("fs"), path = require("path"), http = require("http"), assert = require("assert");
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || "playwright");
const mapOnly = process.argv.includes("--map-only");
// Output of RefugeMapRegression -- --conditions --preview-output=...
const survey = process.env.BUILDING_STATUS && JSON.parse(fs.readFileSync(process.env.BUILDING_STATUS,"utf8"));
const output = process.env.MAP_OUTPUT || "build/tmp/monitor";
fs.mkdirSync(output, {recursive:true});
const snapshots = JSON.parse(fs.readFileSync("build/tmp/phase1-monitor-states.json", "utf8"));
const coastPois = [
  {kind:"military",pos:[773,4.2,675]},{kind:"military",pos:[795,4.2,675]},
  {kind:"military",pos:[930,3.2,525]},{kind:"military",pos:[950,3.2,525]},
  // The live exploration feed also marks the four airfield tents as military POIs.
  {kind:"military",pos:[-2466,94,-992]},{kind:"military",pos:[-2444,94,-992]},
  {kind:"military",pos:[-4162,24,3752]},{kind:"military",pos:[-4184,24,3752]},
  // These two barns are reported as houses by the live exploration feed.
  {kind:"house",pos:[-68,0,950]},{kind:"house",pos:[87,0,1024]}
];
const withCoast = state => ({...state,pois:[...(state.pois || []),...coastPois]});
let current = snapshots[0], polls = 0;
const server = http.createServer((req,res)=>{
  const name = new URL(req.url,"http://localhost").pathname;
  if(name === "/status.json") {
    polls++;
    res.setHeader("Content-Type","application/json");
    return res.end(JSON.stringify(withCoast(current)));
  }
  const file = {"/": "bot_monitor.html", "/index_en.html":"bot_monitor_en.html", "/bot_plans.js":"bot_plans.js", "/coast_map_features.js":"coast_map_features.js", "/coast_map_overlay.js":"coast_map_overlay.js"}[name];
  if(!file) {res.statusCode=404;return res.end();}
  res.setHeader("Content-Type",file.endsWith(".js")?"text/javascript":"text/html");
  res.end(fs.readFileSync(path.join("tools/web",file)));
});
(async()=>{
  await new Promise(resolve=>server.listen(0,"127.0.0.1",resolve));
  const browser = await chromium.launch({headless:true, executablePath:process.env.CHROME_PATH || "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"});
  try {
    const errors=[];
    const page=await browser.newPage({viewport:{width:1440,height:1100}});
    page.on("pageerror",e=>errors.push(e.message));
    for(const [lang,url] of [["es","/"],["en","/index_en.html"]]) {
      current=snapshots[0];
      await page.goto(`http://127.0.0.1:${server.address().port}${url}`);
      await page.waitForSelector('.plan-panel [data-plan-state="RUNNING"]');
      for(const state of mapOnly ? [] : snapshots.slice(1)) {
        const before=polls; current=state;
        const b=current.bots.find(b=>b.bot_id===902);
        const status=b.planning.plan.state || b.planning.last_result.state;
        await page.waitForFunction(s=>Array.from(document.querySelectorAll(".plan-panel [data-plan-state]")).some(e=>e.dataset.planState===s),status);
        await page.waitForTimeout(2200); // actual interval, never invoking render manually
        assert(polls>before,"automatic refresh");
        if(state.test_label==="sleeping" || state.test_label==="resumed") {
          const panel = page.locator(".plan-panel").nth(1);
          await panel.scrollIntoViewIfNeeded();
          await panel.screenshot({path:`build/tmp/phase1-monitor-${lang}-${state.test_label}.png`});
        }
      }
      assert(await page.locator("#mapCanvas").count(),"tactical map preserved");
      const boatLabels = await page.evaluate(() => {
        const canvas = document.createElement("canvas");
        canvas.width = 640;
        canvas.height = 400;
        const ctx = canvas.getContext("2d"), labels = [];
        ctx.fillText = text => labels.push(text);
        const boat = (kind,x,z) => ({kind,pos:[x,.065,z],rot:Math.PI/2});
        drawBoats(ctx,(x,z)=>[(x-500)*8,(z-4690)*8],{
          eastfish:boat("fishing",542,4718.6),eastfishtender:boat("row",519.7,4713.4)
        });
        drawBoats(ctx,(x,z)=>[(x-500)*8,(z-670)*8],{
          eastlarge:boat("cruiser",524.2,694.2),easttender:boat("row",518.6,689.3),eastsail:boat("sail",514,680)
        });
        drawBoats(ctx,(x,z)=>[(x-500)*8,(z-4690)*8],{
          eastfish:{...boat("fishing",542,4718.6),destroyed:true}
        });
        return labels;
      });
      assert.deepStrictEqual(boatLabels,["Gelliswick",lang==="es"?"Auxiliar Gelliswick":"Gelliswick tender",
        "Aurora",lang==="es"?"Auxiliar Aurora":"Aurora tender","Esperanza",lang==="es"?"Pecio: Gelliswick":"Wreck: Gelliswick"]);
      const coastProbe = await page.evaluate(() => {
        const c = document.querySelector("#mapCanvas"), ctx = c.getContext("2d"), mv = mapView;
        const project = makeMapToScreen(c.width,c.height);
        const sample = (x,z) => {
          const [sx,sz] = project(x,z);
          return Array.from(ctx.getImageData(Math.round(sx), Math.round(sz), 1, 1).data);
        };
        return {halfSpan:mv.halfSpan,sea:sample(700,500),island:sample(850,640),beach:sample(498,500),
          reservoir:sample(-4300,200),bank:sample(-4300,770),
          northSea:sample(700,-200),northBeach:sample(498,-200)};
      });
      assert(coastProbe.halfSpan >= 1000, "coastal POIs expand the tactical map extent");
      assert(coastProbe.sea[2] > coastProbe.sea[0] && coastProbe.sea[1] > coastProbe.sea[0], "sea layer visible");
      assert(coastProbe.island[1] > coastProbe.island[0] && coastProbe.island[1] > coastProbe.island[2], "island layer visible");
      assert(coastProbe.beach[0] > coastProbe.beach[2], "beach layer visible");
      assert(coastProbe.northSea[2]>coastProbe.northSea[0] && coastProbe.northSea[1]>coastProbe.northSea[0], "north sea visible");
      assert(coastProbe.northBeach[0]>coastProbe.northBeach[2], "north beach visible");
      assert(coastProbe.reservoir[2]>coastProbe.reservoir[1] && coastProbe.bank[1]>coastProbe.bank[2],
        "world view draws the flooded valley and its dry bank before any western POI arrives");
      const card = page.locator("#mapCard");
      await card.screenshot({path:`${output}/world-${lang}.png`});
      await page.locator("#mapAutoChk").check();
      await page.goto(`http://127.0.0.1:${server.address().port}${url}?map#valdebruma`);
      await page.waitForFunction(()=>mapView.region==="valdebruma" && !mapAuto && !!lastMapData);
      const west = await page.evaluate(() => {
        const project = makeMapToScreen(mapCanvas.width,mapCanvas.height), ctx = mapCanvas.getContext("2d");
        const read = (x,z) => Array.from(ctx.getImageData(...project(x,z).map(Math.floor),1,1).data);
        return {river:read(-3056,33), road:read(-2512,370), ford:read(-466,-39), mill:read(-1840,184),
          visible:mapCanvas.getBoundingClientRect().bottom<=innerHeight};
      });
      assert(west.visible && west.river[2]>west.river[1] && west.road[0]>west.road[1] && west.ford[2]>west.ford[0],
        "Valdebruma link overrides actor focus and shows both routes back to the ford");
      assert(west.mill[0]>west.mill[2], "the helipad does not hide the sawmill");
      await card.screenshot({path:`${output}/west-${lang}.png`});
      await page.goto(`http://127.0.0.1:${server.address().port}${url}?map#norte`);
      await page.waitForFunction(()=>mapView.region==="norte" && !mapAuto && !!lastMapData);
      const northProbe = await page.evaluate(() => {
        const c = document.querySelector("#mapCanvas"), ctx = c.getContext("2d");
        const project = makeMapToScreen(c.width,c.height), north = window.COAST_MAP_FEATURES.north;
        const read = (x,z) => Array.from(ctx.getImageData(...project(x,z).map(Math.floor),1,1).data);
        const inside = ([x,z]) => {
          const [sx,sy] = project(x,z);
          return sx>0 && sx<c.width && sy>0 && sy<c.height;
        };
        return {
          framed:north.trail.every(inside) && north.coast_trails.every(line=>line.every(inside)) && north.lake.every(inside)
            && north.river_banks.every(inside) && north.river.every(inside),
          lake:read(-552,-1135),
          trail:read(-248,-900),
          rim:read(-875,-750),
          floor:read(-330,-1000),
          mountain:read(510,-1050),
          northSea:read(700,-1000),
          coastTrail:read(300,-660),
          detail:c.classList.contains("north-detail"),
          heightSynced:c.height===c.clientHeight,
          view:mapView,
        };
      });
      assert(northProbe.detail && northProbe.heightSynced, "north detail uses the tall synchronized canvas");
      assert(northProbe.floor[1]>northProbe.floor[0] && northProbe.floor[1]>northProbe.floor[2], "northern forest relief visible");
      assert(northProbe.framed, "north shortcut frames the whole walking route and lake");
      assert(northProbe.lake[2]>northProbe.lake[1] && northProbe.lake[1]>northProbe.lake[0], "northern lake water visible");
      assert(northProbe.trail[0]>northProbe.trail[1] && northProbe.trail[1]>northProbe.trail[2], "northern trail visible");
      assert(northProbe.rim[0]<160 && northProbe.rim[1]<160 && northProbe.rim[2]<135, "vegetated northern rim visible");
      assert(northProbe.northSea[2]>northProbe.northSea[0], "northern expanded sea visible");
      assert(northProbe.mountain[1]>northProbe.mountain[2], "vegetated coastal mountains visible");
      assert(northProbe.coastTrail[0]>northProbe.coastTrail[1] && northProbe.coastTrail[1]>northProbe.coastTrail[2], "coastal footpath visible");
      await card.screenshot({path:`${output}/north-${lang}.png`});
      async function checkRange(suffix) {
        await page.locator("#mapRange").click();
        const range = await page.evaluate(() => {
          const n = COAST_MAP_FEATURES.north, c = mapCanvas, ctx = c.getContext("2d");
          const project = makeMapToScreen(c.width,c.height);
          const inside = p => {
            const [x,y] = project(...p);
            return x>0 && y>0 && x<c.width && y<c.height;
          };
          const read = p => Array.from(ctx.getImageData(...project(...p).map(Math.floor),1,1).data);
          return {framed:[...n.pass,...n.pumps,...n.trail,...n.mine.galleries,...n.mine.headings.flat(),n.mine.landing].every(inside),
            mine:read(n.mine.site), wood:read([-2600,-960]), detail:c.classList.contains("north-detail")};
        });
        assert(range.framed && range.detail && range.wood[1]>range.wood[2], "forested pass and both ends fit");
        assert(range.mine[0]>range.mine[2], "mine marker on the crossing");
        await card.screenshot({path:`${output}/range${suffix}-${lang}.png`});
        await page.locator("#mapMine").click();
        const detail = await page.evaluate(() => {
          const n = COAST_MAP_FEATURES.north, c = mapCanvas, ctx = c.getContext("2d");
          const project = makeMapToScreen(c.width,c.height);
          const read = p => Array.from(ctx.getImageData(...project(...p).map(Math.floor),1,1).data);
          const m = n.mine;
          return {mouth:read(m.site), closed:read([-2200,-1032]), pump:read(n.pumps[1]),
            faces:[...m.headings,m.galleries].map(d=>read(d.at(-1))),
            descent:project(...m.site)[1]-project(...m.levels[2])[1],
            selected:document.querySelector("#mapMine").getAttribute("aria-pressed")};
        });
        assert(detail.selected==="true" && detail.descent>110 && detail.mouth[0]>200 && detail.closed[0]<180,
          "only La Veta opens onto the bench");
        assert(detail.faces.every(([r,g,b])=>r>205 && r-g>65 && g>b), "all four blind ends are marked even on a phone");
        assert(detail.pump[2]>detail.pump[0] && detail.pump[1]>detail.pump[0],"water pump visible by the mine");
        await card.screenshot({path:`${output}/mine${suffix}-${lang}.png`});
        await page.locator("#mapLince").click();
        // Supply vehicles through status.json, not by painting over the page.
        const base = await page.evaluate(() => COAST_MAP_FEATURES.north.airbase);
        const fleet = (kind,points) => Object.fromEntries(points.map(([x,z],i) =>
          [`${kind}_${i+1}`,{kind,pos:[x,94,z],rot:0,landed:true}]));
        const prior = current;
        current = {...prior,
          helicopters:{...prior.helicopters,...fleet("apache",base.pads.slice(1))},
          ground_vehicles:{...prior.ground_vehicles,...fleet("humvee",base.parking)}};
        await page.waitForFunction(() => lastMapData?.helicopters?.apache_3 && lastMapData.ground_vehicles?.humvee_2);
        const lince = await page.evaluate(() => {
          const b = COAST_MAP_FEATURES.north.airbase, c = mapCanvas;
          const project = makeMapToScreen(c.width,c.height);
          const inside = p => {
            const [x,y] = project(...p);
            return x>0 && y>0 && x<c.width && y<c.height;
          };
          const ctx = c.getContext("2d");
          const read = p => Array.from(ctx.getImageData(...project(...p).map(Math.floor),1,1).data);
          return {fit:[...b.corners,...b.gates,...b.parking,...b.pads,...b.tents,b.tower].every(inside),
            gunships:b.pads.slice(1).map(read), trucks:b.parking.map(read), tents:b.tents.map(read)};
        });
        assert(lince.fit && lince.gunships.every(([r,g,b])=>r>g && g>b) &&
          lince.trucks.every(([r,g,b])=>g>r && g>b), "Lince: access, three Apaches and two Humvees");
        assert(lince.tents.every(([r,g,b])=>g>r && r>b && r>145),"both Lince tents visible");
        await card.screenshot({path:`${output}/lince${suffix}-${lang}.png`});
        current = prior;
      }
      async function checkFrontier(suffix) {
        const beforeJeep = current;
        current = {...current,ruins:["tejeras_horno"],boats:{...current.boats,
          eastfish:{kind:"fishing",pos:[542,.065,4718.6],rot:Math.PI/2},
          eastfishtender:{kind:"row",pos:[519.7,.065,4713.4],rot:Math.PI/2},east6:{kind:"row",pos:[509,.065,4696]}},
          ground_vehicles:{...current.ground_vehicles,
          jeep_1:{kind:"jeep",pos:[-4126,38,2472],rot:0,landed:true,fuel:57}}};
        await page.waitForFunction(() => lastMapData?.ground_vehicles?.jeep_1?.kind==="jeep" && lastMapData.boats?.eastfish);
        for (const region of ["observatorio","llanuras","tejeras","ferrera","aeropuerto","pantano","salinas","archipielago"]) {
          await page.locator(`[data-region="${region}"]`).click();
          const probe = await page.evaluate(region => {
            const {north:n,plains:p,islands,shore,pier,salinas} = COAST_MAP_FEATURES;
            const c=mapCanvas, ctx=c.getContext("2d"), screen=makeMapToScreen(c.width,c.height);
            function inside(point) {
              const [x,y]=screen(...point);
              return x>0 && y>0 && x<c.width && y<c.height;
            }
            function read(point) {
              return Array.from(ctx.getImageData(...screen(...point).map(Math.floor),1,1).data);
            }
            const [x,z,w,h]=p.runway;
            const points = {
              observatorio:[...n.high.trails.flat(),...n.high.huts,n.high.pad],
              llanuras:[...p.roads.flat(),...p.tracks.flat(),...shore.filter(([,z])=>z>=pier.pos[1])],
              tejeras:[p.tejeras.turn,p.tejeras.pump,...p.tejeras.houses.flatMap(h=>h.outline)],
              ferrera:[...p.blocks,...p.bays,p.pads[0]],
              aeropuerto:[...p.hangars,p.tower,...p.tents,p.terminal,[x-w,z-h],[x+w,z+h]],
              pantano:[...p.banks,...p.tracks[1]],
              salinas:[...salinas.road,salinas.head.slice(2),[542,4718.6]],
              archipielago:[pier.pos,salinas.pos,...islands.flatMap(i=>i.points)]
            }[region];
            const colors = {
              observatorio:[n.high.observatory], llanuras:[p.stops[6]], ferrera:[p.fuel[0],p.pumps[0],[-4126,2472]],
              aeropuerto:[[x-210,z],[x+245,z],p.tower,...p.tents], pantano:[[-1300,3900],[-2000,4032]],
              tejeras:[p.tejeras.pump,[243.4,1951],[215,1993.3]],
              salinas:[[548,4708],[531,4718.6],[519.7,4713.4],[509,4696]],
              archipielago:islands.slice(5).map(i=>i.center)
            }[region].map(read);
            return {framed:mapView.region===region && c.height===c.clientHeight && points.every(inside), colors};
          },region);
          assert(probe.framed,`${region} fits ${lang}${suffix}`);
          if (region==="observatorio") assert(probe.colors[0][0]>probe.colors[0][2],"station marker");
          if (region==="tejeras") {
            const [pump,inn,kiln]=probe.colors;
            assert(pump[2]>pump[0] && inn[0]>180 && kiln[0]<120,"village pump, intact inn and ruined kiln");
          }
          if (region==="ferrera") assert(probe.colors[0][0]>probe.colors[0][2] && probe.colors[1][2]>probe.colors[1][0],"fuel and water");
          if (region==="ferrera") assert(probe.colors[2][1]>200 && probe.colors[2][2]>175 && probe.colors[2][0]<160,"civilian Jeep by the pump");
          if (region==="aeropuerto") {
            assert(probe.colors.slice(0,2).every(([r,g,b])=>r>55 && b>55 && Math.abs(g-b)<35),"runway on both sides");
            assert(probe.colors[2][0]>190 && probe.colors[2][1]>probe.colors[2][2],"control tower");
            assert(probe.colors.slice(3).every(([r,g,b])=>g>r && r>b && r>125),"both La Vega tents visible");
          }
          if (region==="pantano") assert(probe.colors.every(([r,g,b])=>b>g && g>r),"marsh channels");
          if (region==="salinas") {
            const [[r,g,b],...boats]=probe.colors;
            assert(r>g && g>b && boats.every(([r,g,b])=>b>g && g>r && b>140),"quay, Gelliswick stern, tender and beach rowboat");
          }
          if (region==="archipielago") assert(probe.colors.every(([r,g,b])=>g>r && g>b),"outer island interiors");
          await card.screenshot({path:`${output}/${region}${suffix}-${lang}.png`});
        }
        current = beforeJeep;
        const select = page.locator("#mapIsland");
        const options = await select.locator("option").allTextContents();
        assert.equal(options.length,12);
        assert.equal(options.at(-1),lang==="es"?"Isla del Horizonte":"Horizon Isle");
        await select.selectOption("isla-alisos");
        const sampleInlet = () => page.evaluate(() => {
          const c=mapCanvas, ctx=c.getContext("2d"), project=makeMapToScreen(c.width,c.height);
          const read=(x,z)=>Array.from(ctx.getImageData(...project(x,z).map(Math.floor),1,1).data);
          return {sea:read(2718,610.5),tips:[read(2718,550),read(2718,650)],berth:read(2698,610)};
        });
        const before = await sampleInlet();
        const prior = current;
        current = {...prior,boats:{...prior.boats,eastlarge:{kind:"cruiser",pos:[2698,.265,610],rot:0}}};
        await page.waitForFunction(() => lastMapData?.boats?.eastlarge?.pos[0]===2698);
        const inlet = await sampleInlet();
        assert(inlet.sea[2]>inlet.sea[0] && inlet.tips.every(([r,g,b])=>g>b),"Alisos cove is open to the sea");
        assert(inlet.berth[2]-before.berth[2]>100,"live cruiser in front of the inlet");
        await card.screenshot({path:`${output}/alisos${suffix}-${lang}.png`});
        current = prior;
        await select.selectOption("isla-horizonte");
        const close = await page.evaluate(() => {
          const island = COAST_MAP_FEATURES.islands.at(-1), c=mapCanvas, ctx=c.getContext("2d");
          const project=makeMapToScreen(c.width,c.height);
          const [r,g,b]=ctx.getImageData(...project(...island.pump).map(Math.floor),1,1).data;
          return mapView.region==="isla-horizonte" && mapView.halfSpan<200 && b>r && g>r &&
            [...island.points,island.pad,island.hut,island.pump].every(p=>{
              const [x,y]=project(...p);
              return x>0 && y>0 && x<c.width && y<c.height;
            });
        });
        assert(close, "island, landing and potable water visible");
        await card.screenshot({path:`${output}/horizonte${suffix}-${lang}.png`});
        const zoom = await page.evaluate(() => {
          const c=mapCanvas, rect=c.getBoundingClientRect();
          const x=c.width*.38, y=c.height*.72;
          const before=_screenToWorld(x,y), span=mapView.halfSpan;
          c.dispatchEvent(new WheelEvent("wheel",{clientX:rect.left+rect.width*.38,clientY:rect.top+rect.height*.72,deltaY:-1}));
          const after=_screenToWorld(x,y);
          return !mapView.region && mapView.halfSpan<span && Math.hypot(before[0]-after[0],before[1]-after[1])<1;
        });
        assert(zoom,"manual zoom keeps the island point under the cursor");
      }
      await checkRange("");
      await checkFrontier("");
      await page.locator("#mapSouth").click();
      const valley = await page.evaluate(() => {
        const c = document.querySelector("#mapCanvas"), ctx = c.getContext("2d");
        const screen = makeMapToScreen(c.width,c.height), south = window.COAST_MAP_FEATURES.south;
        const read = p => {
          const [sx,sy] = screen(...p);
          return Array.from(ctx.getImageData(Math.round(sx),Math.round(sy),1,1).data);
        };
        const inside = p => {
          const [sx,sy] = screen(...p);
          return sx>0 && sx<c.width && sy>0 && sy<c.height;
        };
        return {
          all:south.road.every(inside) && inside([0,south.bounds[3]]),
          houses:south.farms.map(f=>read(f.house)),
          barns:south.farms.map(f=>read(f.barn)),
          groves:south.groves.map(read),
          loop:read([16,1110]),
          northDetail:c.classList.contains("north-detail"),
          saved:JSON.parse(localStorage.getItem("botMapView"))
        };
      });
      assert(!valley.northDetail, "leaving the north restores the standard canvas height");
      assert(valley.all && valley.saved.cz>900 && valley.saved.halfSpan<340, "south shortcut frames the whole route and southern edge");
      assert(valley.houses.length===2 && valley.houses.every(([r,g,b])=>b>g && g>r), "both homes visible in blue");
      assert(valley.barns.length===2 && valley.barns.every(([r,g,b])=>r>g && g>b), "both barns visible in ochre");
      assert(valley.groves.length===2 && valley.groves.every(([r,g,b])=>g>r && g>b), "both orchards visible");
      assert(valley.loop[0]>130 && valley.loop[0]>valley.loop[2], "southern road continues past the old boundary");
      await card.screenshot({path:`${output}/south-${lang}.png`});
      await page.reload();
      await page.waitForFunction(()=>!!lastMapData);
      assert.deepEqual(await page.evaluate(()=>mapView),valley.saved,"manual valley view survives polling and reload");
      await page.setViewportSize({width:390,height:844});
      await page.waitForFunction(()=>mapCanvas.width===mapCanvas.clientWidth);
      const mobile = await card.boundingBox();
      assert(mobile.x>=0 && mobile.x + mobile.width<=390, "mobile map and controls fit the viewport");
      await card.screenshot({path:`${output}/south-mobile-${lang}.png`});
      await page.locator("#mapNorth").click();
      await card.screenshot({path:`${output}/north-mobile-${lang}.png`});
      await checkRange("-mobile");
      await checkFrontier("-mobile");
      await page.locator("#mapDam").click();
      const dam = await page.evaluate(() => {
        const project = makeMapToScreen(mapCanvas.width,mapCanvas.height), ctx = mapCanvas.getContext("2d");
        const read = (x,z) => Array.from(ctx.getImageData(...project(x,z).map(Math.floor),1,1).data);
        return {lock:read(-3656,112), wall:read(-3680,184), village:read(-4476,354)};
      });
      assert(dam.lock[2]>dam.lock[0] && dam.wall[0]>dam.wall[2] && dam.village[0]>dam.village[2],
        "mobile detail shows both sides of the lock and the flooded village");
      await card.screenshot({path:`${output}/reservoir-mobile-${lang}.png`});
      await page.locator("#mapRiver").click();
      const falls = await page.evaluate(() => {
        const project = makeMapToScreen(mapCanvas.width,mapCanvas.height), ctx = mapCanvas.getContext("2d");
        return COAST_MAP_FEATURES.west.falls.map(p=>Array.from(ctx.getImageData(...project(...p).map(Math.floor),1,1).data));
      });
      assert(falls.length===5 && falls.every(([r,g,b])=>b>r && g>190), "all five waterfall markers in the mobile view");
      await page.locator("#mapBeach").click();
      await card.screenshot({path:`${output}/beach-mobile-${lang}.png`});
      await page.setViewportSize({width:1440,height:1100});
      await page.waitForFunction(()=>mapCanvas.width===mapCanvas.clientWidth);
      const beach = await page.evaluate(() => {
        const c = document.querySelector("#mapCanvas"), ctx = c.getContext("2d");
        const {south,shore,pier,beach_width} = window.COAST_MAP_FEATURES;
        const screen = makeMapToScreen(c.width,c.height);
        const inside = p => {
          const [sx,sy]=screen(...p);
          return sx>0 && sx<c.width && sy>0 && sy<c.height;
        };
        const read = (x,z) => {
          const [sx,sy]=screen(x,z);
          return Array.from(ctx.getImageData(Math.round(sx),Math.round(sy),1,1).data);
        };
        return {
          framed:inside(pier.pos) && shore.filter(([,z])=>z>=pier.pos[1] && z<=south.bounds[3]).every(inside)
            && south.road.every(inside),
          // Read the water just beyond the strand, clear of the offshore name.
          coast:shore.filter(([,z])=>z>=860 && z<=1172).map(([x,z])=>({
            z,sand:read(x-beach_width/2,z),sea:read(x+14,z),land:read(x-55,z)
          }))
        };
      });
      assert(beach.framed && beach.coast.length>=38, "valley detail includes pier, road and the full farm beach");
      for (const {z,sand,sea,land} of beach.coast) {
        assert(sand[0]>sand[2] && sand[0]>30, "continuous dry sand at "+z);
        assert(sea[2]>sea[0] && sea[1]>sea[0], "continuous sea at "+z);
        assert(land[2]<=land[1], "the valley stays dry at "+z);
      }
      await card.screenshot({path:`${output}/beach-${lang}.png`});
      await page.locator("#mapFit").click();
      if (survey) {
        const prior = current;
        current = {...current, buildings:survey.buildings, ruins:survey.ruins, pois:survey.pois};
        const legend = page.locator("#buildingLegend");
        await legend.waitFor({state:"visible"});
        assert.equal(await legend.getAttribute("data-counts"),"103,1,1,1,1");
        assert((await legend.innerText()).includes(lang==="es"?"2 Andamios":"2 Scaffolding"));
        for (const width of [390,1440]) {
          await page.setViewportSize({width,height:width===390?844:1100});
          await page.waitForFunction(()=>mapCanvas.width===mapCanvas.clientWidth);
          const colors = await page.evaluate(()=>{
            mapAuto = false;
            mapView = {cx:41,cz:695,halfSpan:95};
            _mapRedraw();
            const ctx=mapCanvas.getContext("2d"), project=makeMapToScreen(mapCanvas.width,mapCanvas.height);
            return ["city_02","city_03","city_05","city_04","city_06"].map(id=>{
              const [,x,z]=lastMapData.buildings.find(lot=>lot[0]===id);
              const [u,v]=project(x,z);
              // Leave the central number on the scaffold marker alone.
              return Array.from(ctx.getImageData(Math.round(u)-4,Math.round(v),1,1).data).slice(0,3);
            });
          });
          assert.deepStrictEqual(colors,[[69,219,131],[255,220,72],[255,139,50],[255,80,81],[83,180,255]]);
          const box = await legend.boundingBox();
          assert(box.x>=0 && box.x+box.width<=width,"building key fits");
          await card.screenshot({path:`${output}/buildings-${lang}-${width}.png`});
        }
        current = prior;
        await legend.waitFor({state:"hidden"});
        await page.locator("#mapFit").click();
      }
      if (mapOnly) continue;
      assert(await page.locator(".plan-panel").count()===4,"all four NPC cards preserved");
      const recent = Array.from({length:8}, (_,i)=>({provider:"groq",model:`model-${i}`,http:200,started:1}));
      current={...current,timestamp:current.timestamp+1,groq:{...current.groq,recent_calls:recent}};
      await page.locator("#callOlder summary").click();
      current={...current,timestamp:current.timestamp+1,groq:{...current.groq,recent_calls:recent.slice(1)}};
      await page.waitForFunction(()=>document.querySelector("#callOlder summary").textContent.includes("(1)"));
      assert(await page.locator("#callOlder").evaluate(el=>el.open),"refresh preserves the expanded call history");
      current={...current,groq:{...current.groq,recent_calls:recent.slice(2)}};
      await page.waitForFunction(()=>document.querySelector("#callOlder").hidden);
      assert(!(await page.locator("#callOlder").evaluate(el=>el.open || el.lastElementChild.textContent.length)),
        "no stale expanded history when only six calls remain");
      current={...current,groq:{...current.groq,recent_calls:recent}};
      await page.waitForFunction(()=>!document.querySelector("#callOlder").hidden);
      assert(!(await page.locator("#callOlder").evaluate(el=>el.open)),"new history starts collapsed");
    }
    assert.deepEqual(errors,[],"no browser JavaScript errors");
    console.log("BotPlanMonitorBrowser errors=0", mapOnly ? "(ES/EN tactical map, desktop and mobile)" : "(both languages, real polling, all 5 states)");
  } finally {await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
