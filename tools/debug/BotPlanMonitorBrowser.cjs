/* Optional browser integration, using the same real Godot regression snapshots.
   PLAYWRIGHT_MODULE points at an installed Playwright package. No production writes. */
const fs = require("fs"), path = require("path"), http = require("http"), assert = require("assert");
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || "playwright");
const mapOnly = process.argv.includes("--map-only");
const output = process.env.MAP_OUTPUT || "build/tmp/monitor";
fs.mkdirSync(output, {recursive:true});
const snapshots = JSON.parse(fs.readFileSync("build/tmp/phase1-monitor-states.json", "utf8"));
const coastPois = [
  {kind:"military",pos:[773,4.2,675]},{kind:"military",pos:[795,4.2,675]},
  {kind:"military",pos:[930,3.2,525]},{kind:"military",pos:[950,3.2,525]},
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
      const coastProbe = await page.evaluate(() => {
        const c = document.querySelector("#mapCanvas"), ctx = c.getContext("2d"), mv = eval("mapView");
        const sample = (x,z) => {
          const sx = ((x - mv.cx) / mv.halfSpan * 0.5 + 0.5) * (c.width - 24) + 12;
          const sz = ((z - mv.cz) / mv.halfSpan * 0.5 + 0.5) * (c.height - 24) + 12;
          return Array.from(ctx.getImageData(Math.round(sx), Math.round(sz), 1, 1).data);
        };
        return {halfSpan:mv.halfSpan,sea:sample(700,500),island:sample(850,640),beach:sample(498,500),
          northSea:sample(700,-200),northBeach:sample(498,-200)};
      });
      assert(coastProbe.halfSpan >= 1000, "coastal POIs expand the tactical map extent");
      assert(coastProbe.sea[2] > coastProbe.sea[0] && coastProbe.sea[1] > coastProbe.sea[0], "sea layer visible");
      assert(coastProbe.island[1] > coastProbe.island[0] && coastProbe.island[1] > coastProbe.island[2], "island layer visible");
      assert(coastProbe.beach[0] > coastProbe.beach[2], "beach layer visible");
      assert(coastProbe.northSea[2]>coastProbe.northSea[0] && coastProbe.northSea[1]>coastProbe.northSea[0], "north sea visible");
      assert(coastProbe.northBeach[0]>coastProbe.northBeach[2], "north beach visible");
      const card = page.locator("#mapCard");
      await card.screenshot({path:`${output}/world-${lang}.png`});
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
          saved:JSON.parse(localStorage.getItem("botMapView"))
        };
      });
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
          framed:inside(pier.pos) && inside(shore.at(-1)) && south.road.every(inside),
          // Read the water just beyond the strand, clear of the offshore name.
          coast:shore.filter(([,z])=>z>=860 && z<=1172).map(([x,z])=>({
            z,sand:read(x-beach_width/2,z),sea:read(x+14,z),land:read(x-55,z)
          }))
        };
      });
      assert(beach.framed && beach.coast.length>=40, "south coast view includes pier, road and full beach");
      for (const {z,sand,sea,land} of beach.coast) {
        assert(sand[0]>sand[2] && sand[0]>30, "continuous dry sand at "+z);
        assert(sea[2]>sea[0] && sea[1]>sea[0], "continuous sea at "+z);
        assert(land[2]<=land[1], "the valley stays dry at "+z);
      }
      await card.screenshot({path:`${output}/beach-${lang}.png`});
      await page.locator("#mapFit").click();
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
