// Offline print edition of the monitor map. Run after generate_coast_map_features.py.
const path = require("node:path");
const {chromium} = require(process.env.PLAYWRIGHT_MODULE || "playwright");

function drawPlan() {
  const {north:n, west:w, plains:p, islands, pier, salinas, sea} = window.COAST_MAP_FEATURES;
  const water = "#a2ebf3", trail = "#ffde95", ink = "#f4f0da";
  function panel(id, left, top, span) {
    const canvas = document.getElementById(id);
    const scale = canvas.width / span;
    const xy = (x,z) => [(x-left)*scale,(z-top)*scale];
    const ctx = canvas.getContext("2d");
    drawCoastMapLayer(ctx,xy,canvas.height/(2*scale),false);
    ctx.lineJoin = ctx.lineCap = "round";
    const label = (p, text, dx, dy, color=ink, size=16) => {
      const [x,y] = xy(...p);
      ctx.font = `bold ${size}px "Trebuchet MS",sans-serif`;
      ctx.textAlign = "center";
      ctx.lineWidth = 4;
      ctx.strokeStyle = "#071814";
      const pad = ctx.measureText(text).width/2+8;
      const tx = Math.max(pad,Math.min(canvas.width-pad,x+dx));
      ctx.strokeText(text,tx,y+dy);
      ctx.fillStyle = color;
      ctx.fillText(text,tx,y+dy);
    };
    const line = (points,width,color) => {
      ctx.beginPath();
      for (const p of points) ctx.lineTo(...xy(...p));
      ctx.strokeStyle = color;
      ctx.lineWidth = width;
      ctx.stroke();
    };
    // Highlight the complete shared outlet without inventing a second mouth.
    line(n.river, Math.max(2,scale*4), "#66cde1");
    function compass(x,y,metres,text) {
      ctx.save();
      ctx.translate(x,y);
      ctx.fillStyle = "rgba(7,24,20,.8)";
      ctx.fillRect(-87,-21,174,154);
      ctx.textAlign = "center";
      ctx.fillStyle = ink;
      ctx.font = 'bold 16px "Trebuchet MS",sans-serif';
      ctx.fillText("N",0,3);
      ctx.beginPath();
      for (const pt of [[0,12],[14,55],[0,44],[-14,55]]) ctx.lineTo(...pt);
      ctx.fill();
      const length = scale*metres;
      ctx.fillRect(-length/2,80,length,4);
      for (const dx of [-length/2,0,length/2]) ctx.fillRect(dx,76,1,12);
      ctx.fillText(text,0,111);
      ctx.restore();
    }
    return {ctx,scale,xy,label,line,compass};
  }

  const world = panel("world",n.bounds[0]-300,sea[1]-240,sea[2]-n.bounds[0]+600);
  world.compass(1370,93,1000,"1 km");
  world.label(n.high.observatory,"Observatorio",13,24,trail);
  world.label(n.high.lookout,"Pe\u00f1a Alta",0,-10);
  n.high.huts.forEach((pt,i)=>world.label(pt,`Refugio 0${i+1}`,0,24));
  world.label(n.airbase.site,"Base Lince",-15,27,trail);
  world.label(n.mine.site,"La Veta",15,-14,trail);
  world.label(n.lake_center,"Lago norte",-14,25,water);
  world.label(n.coast_trails[1].at(-1),"Collado verde",36,-12);
  world.label(n.trail[0],"Cima",-36,0);
  world.label(w.dam,"Presa",36,1,trail);
  world.label(w.village,"San Miguel",0,27);
  world.label(w.mill,"Aserradero",0,29);
  world.label(w.falls[1],"Valdebruma",-52,-36,"#c1d6b8",21);
  world.label(pier.pos,"Muelle Este",-57,-8,water);
  world.label(salinas.pos,salinas.name_es,84,-8,water);
  world.label(p.roads[3][0],"Granjas",-34,26);
  world.label(p.tejeras.pos,"Las Tejeras",56,3,trail);
  world.label(p.town,"La Ferrera",0,-26,trail,21);
  world.label(p.airport,"Aeropuerto La Vega",0,-25,ink,18);
  world.label(p.stops[3],"Pantano de Junquera",6,-22,water,18);
  ["El Puerto","Ventorro","Los Llanos","","El Canal","La Sauceda","Salinas","El Encinar"].forEach((text,i)=>{
    if (text) world.label(p.stops[i],text,i===0 ? -50 : 0,i===0 ? 5 : 24,trail);
  });
  world.label([3830,-990],"ARCHIPI\u00c9LAGO",0,0,"#7cbbca",22);
  for (const island of islands) {
    const [x,z] = island.center;
    const name = island.name_es.replace(/^Isla (del |de los |de la )?/, "");
    const south = ["cay","alisos","arco","junco","horizonte"].includes(island.id);
    const edge = south ? island.bounds[3] : island.bounds[1];
    world.label([x,edge],name,island.id==="salt" ? 12 : 0,south ? 20 : -9,ink);
  }

  // Keep the close 2C cut at the former north line, not at the new observatory.
  const main = panel("range",-4830,n.valley_bounds[1],5740);
  const {ctx,scale,xy,label,line} = main;
  line(n.trail,2.7,"#ffca72");
  line(n.pass.slice(0,-1),2.7,"#ffca72");
  for (const p of n.pumps) {
    ctx.beginPath();
    ctx.arc(...xy(...p),4,0,2*Math.PI);
    ctx.lineWidth = 1.5;
    ctx.strokeStyle = "#0a2429";
    ctx.fillStyle = "#74e8f8";
    ctx.fill();
    ctx.stroke();
  }
  label(w.village,"Embalse",0,-87,water);
  label(w.village,"San Miguel",0,26);
  label(w.dam,"Presa",-43,1,trail);
  label(w.power,"Central",32,19);
  label(w.mill,"Aserradero",0,30);
  label(w.falls[1],"Cascadas",-37,-10,water);
  label(w.ford,"Vado",-8,24,water);
  label(n.pass.at(-1),"Valdebruma",287,-157,"#aac4a3",23);
  label(n.pumps[3],"Bajada a la presa",-87,-5,trail);
  label(n.pumps[2],"Collado",0,26,trail);
  label(n.mine.site,"La Veta",0,-28,trail);
  label(n.airbase.site,"Base Lince",0,34,trail);
  label(n.pumps[0],"Pinar",0,26,trail);
  label(n.refuge,"Refugio",0,-17,trail);
  label(n.lake_center,"Lago norte",-67,7,water);
  label(n.ford,"Vado de Cima",-73,10,water);
  label(n.trail[0],"Cruce de Cima",-38,21,trail);
  label(n.coast_trails[0].at(-1),"Playa norte",6,-15,trail);
  label(n.coast_trails[1].at(-1),"Collado verde",-24,-16);
  label(n.river.at(-1),"Estuario",16,26,water);
  main.compass(106,34,500,"500 m");

  const delta = panel("mouth",-307,-748,985);
  delta.label(n.ford,"Vado de Cima",-26,-25,water);
  delta.label(n.coast_trails[0].at(-1),"Playa norte",13,-14,trail);
  delta.label(n.trail[0],"A Cima",0,28,trail);
  delta.label(w.lake,"Lago de la llanura",-60,-33,water);
  delta.label(n.river.at(-1),"Estuario",37,-12,water);
  const mine = panel("mine",-2630,-1360,760);
  mine.label(n.mine.site,"La Veta",43,5,trail);
  mine.label(n.pumps[1],"Bomba",-39,-7,water);
  mine.label(n.mine.landing,"Helipuerto",0,25,water);
  mine.label(n.airbase.site,"Base Lince",0,55,trail);
  mine.label(n.mine.approach[0],"Al lago",112,-15,trail);
  mine.label(n.airbase.gates[1],"A la presa",-20,-18,trail);
  n.mine.levels.forEach(([x,z,depth],i) =>
    mine.label([x,z],`${depth} m`,i ? 32 : 0,i===2 ? 5 : -12));
  [...n.mine.headings,n.mine.galleries].forEach((drive,i) => {
    const face = drive.at(-1);
    mine.label(face,`Frente 0${i+1}`,Math.sign(face[0]-drive.at(-2)[0])*49,5,"#ffb892");
  });
}

(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROME_PATH});
  try {
    const page = await browser.newPage({viewport:{width:1600,height:1220},deviceScaleFactor:1.5});
    await page.setContent(`<!doctype html><html lang="es"><meta charset="utf-8">
      <style>
      body { margin:0; background:#0e201b; color:#f6f2da; font:18px/1.35 "Trebuchet MS",sans-serif }
      main { padding:32px 40px 28px }
      canvas { display:block; background:#081512; outline:1px solid #577164 }
      header,section,aside { display:flex; align-items:center; justify-content:space-between }
      small { display:block; font:bold 15px monospace; letter-spacing:2px; color:#ffca72 }
      h1,h2 { margin:0; font: bold 48px "Gill Sans","Trebuchet MS",sans-serif }
      h2 { font-size:26px; margin-bottom:14px }
      header { margin-bottom:22px }
      header b { font-size:26px }
      aside { padding:19px 0 21px; border-bottom:1px solid #577164; margin-bottom:22px }
      section { align-items:start }
      i { display:inline-block; width:36px; height:4px; vertical-align:middle; margin-right:9px }
      strong { color:#a2ebf3 }
      article { width:362px }
      p { margin:10px 0 18px; color:#c6d7c9 }
      </style><main>
      <header><div><small>LAST DAY &nbsp; / &nbsp; CARTOGRAF&Iacute;A &nbsp; / &nbsp; FASES 1 &ndash; 5</small>
        <h1>De Valdebruma al archipi&eacute;lago</h1></div>
        <div><small>EXTENSI&Oacute;N DEL PLANO</small><b>12 &times; 8 km</b></div>
        <div><small>ISLAS DEL ESTE</small><b>11 destinos</b></div></header>
      <canvas id="world" width="1520" height="1024"></canvas>
      <aside><span><strong>Norte</strong> &nbsp; Del collado costero al observatorio</span>
        <span><strong>Sur</strong> &nbsp; Del embalse a La Vega y vuelta por las granjas</span>
        <span><strong>Este</strong> &nbsp; Dos muelles y once islas</span></aside>
      <header><div><small>DETALLE &nbsp; / &nbsp; FASE 2C</small>
        <h1>Cordillera verde del norte</h1></div>
        <div><small>REFUGIO &ndash; PRESA</small><b>4,66 km a pie</b></div>
        <div><small>COTA DE LA SENDA</small><b>Hasta 108 m</b></div>
        <div><small>EXTENSI&Oacute;N OESTE</small><b>3.072 m</b></div></header>
      <canvas id="range" width="1520" height="520"></canvas>
      <aside><span><i style="background:#ffca72"></i>Senda de monta&ntilde;a</span>
        <span><i style="background:#dab47a"></i>Carretera del valle</span>
        <span><i style="background:#66cde1"></i>Desag&uuml;e del lago</span>
        <span><strong>&#9679;</strong> &nbsp;Bomba de agua</span>
        <span><strong>&#9405;</strong> &nbsp;Helipuerto</span>
        <span><i style="height:0;border-top:4px dashed #ffd8a0"></i>Galer&iacute;a</span></aside>
      <section>
        <div><h2>Del vado al estuario</h2><canvas id="mouth" width="588" height="338"></canvas></div>
        <div><h2>La Veta: descenso de 60 m</h2><canvas id="mine" width="504" height="338"></canvas></div>
        <article><h2>Gu&iacute;a de ruta</h2>
          <small>01 &nbsp; DESDE CIMA</small><p>Cruza el vado y sigue la senda del lago hasta el refugio. El ramal del este baja a la playa.</p>
          <small>02 &nbsp; HACIA EL OESTE</small><p>Vuelve por la misma bocamina. Sigue la senda de superficie hacia Lince y la presa.</p>
          <small>03 &nbsp; REGRESO</small><p>Al sur de la presa, toma la carretera hacia el aserradero y el vado de Valdebruma.</p>
        </article>
      </section></main></html>`);
    for (const file of ["coast_map_features.js","coast_map_overlay.js"])
      await page.addScriptTag({path:path.join(__dirname,file)});
    await page.evaluate(drawPlan);
    await page.locator("main").screenshot({path:path.join(__dirname,"../../docs/AMPLIACION_MAPA.jpg"),quality:94});
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
