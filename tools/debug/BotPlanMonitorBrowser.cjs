/* Optional browser integration, using the same real Godot regression snapshots.
   PLAYWRIGHT_MODULE points at an installed Playwright package. No production writes. */
const fs = require("fs"), path = require("path"), http = require("http"), assert = require("assert");
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || "playwright");
const snapshots = JSON.parse(fs.readFileSync("build/tmp/phase1-monitor-states.json", "utf8"));
const coastPois = [
  {kind:"military",pos:[773,4.2,675]},{kind:"military",pos:[795,4.2,675]},
  {kind:"military",pos:[930,3.2,525]},{kind:"military",pos:[950,3.2,525]}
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
      for(const state of snapshots.slice(1)) {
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
      await page.locator("#mapCanvas").screenshot({path:`outputs/coast/preview-monitor-${lang}.png`});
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
    console.log("BotPlanMonitorBrowser errors=0 (both languages, real polling, all 5 states)");
  } finally {await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1;});
