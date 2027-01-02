function _coastText(item) {
  return document.documentElement.lang === "en" ? item.name_en : item.name_es;
}

function _coastPath(ctx, toScreen, points) {
  ctx.beginPath();
  points.forEach((p, i) => {
    const [x, z] = toScreen(p[0], p[1]);
    if (i === 0) ctx.moveTo(x, z);
    else ctx.lineTo(x, z);
  });
  ctx.closePath();
}

function _coastRect(ctx, toScreen, cx, cz, hx, hz) {
  _coastPath(ctx, toScreen, [[cx - hx, cz - hz], [cx + hx, cz - hz], [cx + hx, cz + hz], [cx - hx, cz + hz]]);
}

function _coastLabel(ctx, toScreen, text, x, z, color, dy) {
  const [sx, sz] = toScreen(x, z);
  if (sx < 0 || sx > ctx.canvas.width || sz+dy < 0 || sz+dy > ctx.canvas.height) return;
  ctx.save();
  ctx.font = "bold 10px sans-serif";
  const pad = ctx.measureText(text).width/2 + 3;
  const tx = Math.max(pad, Math.min(ctx.canvas.width-pad, sx));
  ctx.textAlign = "center";
  ctx.lineWidth = 3;
  ctx.strokeStyle = "rgba(3,7,6,0.82)";
  const ty = Math.max(11,Math.min(ctx.canvas.height-3,sz+dy));
  ctx.strokeText(text, tx, ty);
  ctx.fillStyle = color;
  ctx.fillText(text, tx, ty);
  ctx.restore();
}

// Frame the survey even when no bot has discovered any of its destinations.
function coastMapRegion(name) {
  const {west, north, south, sea, pier, salinas, plains, islands} = window.COAST_MAP_FEATURES || {};
  switch (name) {
    case "norte": return north && [north.valley_bounds.slice(0,2), north.valley_bounds.slice(2),
      ...north.trail, ...north.coast_trails.flat(), ...north.river, ...north.lake, north.landing];
    case "cordillera": return north && [...north.pass, ...north.trail, ...north.lake];
    case "observatorio": return north?.high?.trails.flat();
    case "minas": return north && [...north.mine.galleries, ...north.mine.headings.flat(), ...north.mine.access];
    case "lince": return north?.airbase && [...north.airbase.corners, ...north.airbase.gates];
    case "valdebruma": return west && [...west.road, ...west.trail, ...west.reservoir.flat(), ...west.summitRoad];
    case "embalse": return west && [[west.village[0]-170, west.dam[1]-200], [west.hall[0]+170, west.landing[1]+60]];
    case "cascadas": return west && [...west.streams.flat(), west.mill, west.ford];
    case "sur": return south && [...south.road, [0, south.bounds[3]]];
    case "costa": return south && [...south.road, pier.pos, [sea[0] + 100, south.bounds[3]]];
    case "llanuras": return plains && [...plains.roads.flat(), ...plains.tracks.flat(), ...plains.huts,
      [salinas.head[2],sea[3]],[plains.runway[0]-plains.runway[2],plains.runway[1]]];
    case "salinas": return salinas && [...salinas.road, salinas.head.slice(2)];
    case "tejeras": return plains?.tejeras && [plains.tejeras.turn,...plains.tejeras.houses.flatMap(h=>h.outline)];
    case "ferrera": return plains && [...plains.blocks, ...plains.town_bounds];
    case "aeropuerto": {
      if (!plains) return;
      const [x,z,w,h] = plains.runway;
      return [[x-w,z+h],[x+w,z+h], ...plains.hangars, ...plains.tents, plains.tower, plains.terminal];
    }
    case "pantano": return plains && [plains.marsh.bounds.slice(0,2),plains.marsh.bounds.slice(2),
      ...plains.banks,...plains.tracks[1],plains.stops[5]];
    case "archipielago": return islands && [pier.pos, salinas.pos, ...islands.flatMap(i=>i.points)];
  }
  return islands?.find(i => name === "isla-"+i.id)?.points;
}

function setupIslandPicker() {
  const select = document.getElementById("mapIsland");
  if (!select) return;
  for (const island of window.COAST_MAP_FEATURES?.islands || []) {
    select.add(new Option(_coastText(island), "isla-"+island.id));
  }
  select.addEventListener("change", () => selectMapRegion(select.value || "archipielago"));
}
setupIslandPicker();

function followMapLink() {
  const region = location.hash.slice(1);
  if (region !== "world" && !coastMapRegion(region)) return;
  const card = document.getElementById("mapCard");
  openChats.add(card.id);
  card.open = true;
  selectMapRegion(region);
  card.scrollIntoView();
  // Subsequent manual zoom/pan must survive a reload of this tab.
  history.replaceState(null, "", "#mapCard");
}
window.addEventListener("hashchange", followMapLink);

function _drawWestTerrain(ctx, toScreen, f) {
  const w = f.west;
  const [x0, z0] = toScreen(f.mainland[0], f.mainland[1]);
  const [x1, z1] = toScreen(f.mainland[2], f.mainland[3]);
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  ctx.fillStyle = "#142a21";
  ctx.fillRect(x0, z0, x1 - x0, z1 - z0);
  const [seam] = toScreen(w.road[0][0], 0);
  if (seam > 0) {
    ctx.beginPath();
    ctx.rect(x0,z0,seam-x0,z1-z0);
    ctx.clip();
    _drawRelief(ctx,toScreen,w.relief);
    ctx.lineWidth = .7;
    ctx.strokeStyle = "rgba(167,190,134,.17)";
    for (const rings of w.ridges) {
      for (const ring of rings) {
        _coastPath(ctx,toScreen,ring);
        ctx.stroke();
      }
    }
  }
  ctx.restore();
}

function _drawWestRoutes(ctx, toScreen, w, scale) {
  const [left] = toScreen(w.road[0][0], 0);
  const [, bottom] = toScreen(0, 680);
  if (bottom < 0 || toScreen(0, -460)[1] > ctx.canvas.height) return;
  ctx.save();
  ctx.lineCap = ctx.lineJoin = "round";
  ctx.fillStyle = "#18627b";
  ctx.strokeStyle = "#59b6ca";
  ctx.lineWidth = 1.2;
  function water(points) {
    _coastPath(ctx, toScreen, points);
    ctx.fill();
    ctx.stroke();
  }
  if (left >= 0) {
    w.reservoir.forEach(water);
    water(w.river);
    w.streams.forEach(water);
  }
  if (left < ctx.canvas.width) {
    Object.values(w.channels).forEach(water);
    const [x,z,rx,rz] = w.lake;
    ctx.beginPath();
    ctx.ellipse(...toScreen(x,z), rx*scale, rz*scale, 0, 0, Math.PI*2);
    ctx.fill();
    ctx.stroke();
  }

  function road(points, metres, color) {
    ctx.beginPath();
    for (const [x,z] of points) ctx.lineTo(...toScreen(x,z));
    ctx.lineWidth = Math.max(1.25, metres*scale);
    ctx.strokeStyle = color;
    ctx.stroke();
  }
  const [dx,dz] = w.dam;
  const [upper,lockZ,lower,width] = w.lock;
  road(w.road, 7, "#dab47a");
  road(w.service, 4, "#c39963");
  road(w.summitRoad, 7, "#a0a797");
  road(w.trail, 2, "#efce90");
  road([[dx,dz+176], [dx,w.power[1]]], 7, "#dab47a");
  road([[dx,dz-176], [dx,dz+176]], 11.6, "#d2d1bc");
  road([[dx,lockZ], [lower,lockZ]], width, "#76d6e9");
  if (scale > .16) {
    for (const gate of [upper,lower]) road([[gate,lockZ-width/2], [gate,lockZ+width/2]], 2, "#ffce74");
    for (const [i,[x,z]] of w.piers.entries()) {
      const yard = [w.mill,w.hall,w.landing][i];
      road([[x,yard[1]],[x,z]], 4, "#c39963");
      road([[x,z],[x,z-(i===2 ? 34 : 16)]], 3, "#f0ce90");
    }
  }
  if (scale >= .092) {
    ctx.fillStyle = "#86e6ef";
    ctx.strokeStyle = "#0b3548";
    ctx.lineWidth = 1;
    for (const p of w.falls) {
      ctx.beginPath();
      ctx.arc(...toScreen(...p), Math.max(2.6, 5*scale), 0, 2*Math.PI);
      ctx.fill();
      ctx.stroke();
    }
  }
  if (scale > .16) {
    for (const p of w.houses) {
      _coastRect(ctx,toScreen,...p,4.5,5.5);
      ctx.fillStyle = "#b7b3a2";
      ctx.fill();
      ctx.strokeStyle = "#164858";
      ctx.lineWidth = .9;
      ctx.stroke();
    }
  }
  ctx.restore();
}

function drawWestLandmarks(ctx, toScreen) {
  const w = window.COAST_MAP_FEATURES?.west;
  if (!w || toScreen(w.ford[0],0)[0] < 0) return;
  const scale = toScreen(1,0)[0] - toScreen(0,0)[0];
  const compact = scale < .092;
  const en = document.documentElement.lang === "en";
  const W = ctx.canvas.width, H = ctx.canvas.height;
  ctx.save();
  ctx.textAlign = "center";
  ctx.lineJoin = "round";
  const water = "#95e1f0", sand = "#ffda97";
  function mark(pos, text, dy, color = sand, dx = 0) {
    const [x, y] = toScreen(...pos);
    if (x < 0 || x > W || y < 0 || y > H) return;
    ctx.font = "bold 11px sans-serif";
    const pad = ctx.measureText(text).width/2 + 5;
    const tx = Math.max(pad, Math.min(W-pad, x+dx));
    const ty = Math.max(12, Math.min(H-6, y+dy));
    ctx.strokeStyle = color;
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(x,y);
    ctx.lineTo(tx,ty-4);
    ctx.stroke();
    ctx.fillStyle = color;
    ctx.fillRect(x-2.5,y-2.5,5,5);
    ctx.strokeStyle = "#08110e";
    ctx.strokeRect(x-2.5,y-2.5,5,5);
    ctx.lineWidth = 3.5;
    ctx.strokeText(text,tx,ty);
    ctx.fillText(text,tx,ty);
  }
  const [damX,damZ] = w.dam;
  const [upper,lockZ,lower] = w.lock;
  const detail = scale > .16;
  if (scale >= .065 && scale < .32) {
    const [tx,ty] = toScreen((damX + w.mill[0])/2,-380);
    ctx.font = "bold 12px sans-serif";
    ctx.fillStyle = "#acc7a3";
    ctx.fillText("VALDEBRUMA",tx,ty);
  }
  mark(w.village, "San Miguel", compact ? 39 : detail ? -24 : 25, sand, detail ? 39 : 0);
  mark(w.dam, en ? "Dam" : "Presa", compact ? -32 : -9, sand, compact ? -17 : -34);
  mark(w.mill, en ? "Sawmill" : "Aserradero", compact ? 55 : 30, sand, detail ? -14 : 0);
  if (!compact) {
    mark([(upper+lower)/2,lockZ], en ? "Lock" : "Esclusa", -25, water, 27);
    mark(w.hall, en ? "Powerhouse" : "Central", detail ? 10 : 21, sand, detail ? 46 : 27);
    mark(w.ford, en ? "Ford" : "Vado", 23, water, -20);
    mark(w.falls[1], en ? "Waterfalls" : "Cascadas", -19, water);
    _coastLabel(ctx, toScreen, en ? "Reservoir" : "Embalse", w.village[0]-(detail ? 70 : 325), damZ, water, 0);
  }
  if (detail) {
    mark(w.piers[2], en ? "Village pier" : "Embarcadero", 17, sand, -36);
    mark(w.power, en ? "Control room" : "Control", 26, sand, -21);
  }
  // Each pad is only 20 m from its yard. Leave room for both symbols.
  if (scale >= .45) {
    for (const p of w.pads) {
      const [x,z] = toScreen(...p);
      ctx.beginPath();
      ctx.arc(x,z,6,0,Math.PI*2);
      ctx.fillStyle = "#162628";
      ctx.fill();
      ctx.strokeStyle = "#acd8df";
      ctx.lineWidth = 1;
      ctx.stroke();
      ctx.font = "bold 9px sans-serif";
      ctx.fillStyle = "#c8edf2";
      ctx.fillText("H",x,z+3);
    }
  }
  ctx.restore();
}

function _northMix(a, b, t) {
  return [a[0]+(b[0]-a[0])*t, a[1]+(b[1]-a[1])*t, a[2]+(b[2]-a[2])*t];
}

function _northElevationColor(h) {
  const stops = [
    [0,[19,45,33]], [34,[28,62,42]], [58,[43,79,49]], [92,[65,86,52]],
    [140,[83,91,68]], [180,[91,91,75]], [230,[105,100,82]],
  ];
  if (h <= stops[0][0]) return stops[0][1];
  for (let i = 1; i < stops.length; ++i) {
    if (h <= stops[i][0]) {
      const t = (h-stops[i-1][0])/(stops[i][0]-stops[i-1][0]);
      return _northMix(stops[i-1][1],stops[i][1],t);
    }
  }
  return stops[stops.length-1][1];
}

const _reliefBitmaps = new WeakMap();
function _reliefCanvas(r) {
  if (!r || !r.heights?.length) return null;
  if (_reliefBitmaps.has(r)) return _reliefBitmaps.get(r);
  const rows = r.heights.length, cols = r.heights[0].length;
  const canvas = document.createElement("canvas");
  canvas.width = cols;
  canvas.height = rows;
  const ctx = canvas.getContext("2d");
  const img = ctx.createImageData(cols,rows);
  for (let z = 0; z < rows; ++z) {
    for (let x = 0; x < cols; ++x) {
      const row = r.heights[z], h = row[x];
      const west = row[Math.max(0,x-1)], east = row[Math.min(cols-1,x+1)];
      const north = r.heights[Math.max(0,z-1)][x], south = r.heights[Math.min(rows-1,z+1)][x];
      const shade = Math.max(.58, Math.min(1.34, 1 + ((east-west)+(south-north))*.56/r.step));
      let color = _northElevationColor(h);
      // Tree counts are per cell, heights are at the shared corners.
      const cover = r.forest[z][x] + (r.forest[z][x-1] || 0)
        + (r.forest[z-1]?.[x] || 0) + (r.forest[z-1]?.[x-1] || 0);
      if (cover) color = _northMix(color,[13,45,28],Math.min(.62,cover/14*(8/r.step)**2));
      const o = (z*cols+x)*4;
      img.data[o] = Math.max(0,Math.min(255,color[0]*shade));
      img.data[o+1] = Math.max(0,Math.min(255,color[1]*shade));
      img.data[o+2] = Math.max(0,Math.min(255,color[2]*shade));
      img.data[o+3] = 255;
    }
  }
  ctx.putImageData(img,0,0);
  _reliefBitmaps.set(r,canvas);
  return canvas;
}

function _drawRelief(ctx, toScreen, grid) {
  const bitmap = _reliefCanvas(grid);
  if (!bitmap) return;
  const [x,z] = toScreen(...grid.origin);
  // Align the first and last sample centres, not the bitmap's outer edges.
  const pitch = toScreen(grid.origin[0]+grid.step,0)[0]-x;
  ctx.imageSmoothingEnabled = true;
  ctx.drawImage(bitmap,x-pitch/2,z-pitch/2,bitmap.width*pitch,bitmap.height*pitch);
}

function _drawNorthTerrain(ctx, toScreen, n, shore) {
  const [x0, z0] = toScreen(n.bounds[0], n.bounds[1]);
  const [x1, z1] = toScreen(n.bounds[2], n.bounds[3]);
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  // The rectangular survey includes the seabed beyond the curving beach.
  ctx.beginPath();
  ctx.moveTo(x0,z0);
  for (const [x,z] of shore) {
    if (z > n.bounds[3]) break;
    ctx.lineTo(...toScreen(x,z));
  }
  ctx.lineTo(x0,z1);
  ctx.closePath();
  ctx.clip();
  ctx.fillStyle = "#142a21";
  ctx.fillRect(x0, z0, x1 - x0, z1 - z0);
  _drawRelief(ctx,toScreen,n.relief);
  ctx.lineWidth = .75;
  n.ridges.forEach((rings, i) => {
    ctx.strokeStyle = `rgba(218,230,211,${.11+i*.035})`;
    for (const ring of rings) {
      _coastPath(ctx, toScreen, ring);
      ctx.stroke();
    }
  });
  ctx.restore();
}

// Keep the generic military dot at wide zooms, but never over a tent symbol.
const LINCE_DETAIL = .35, VEGA_DETAIL = .2;
function hasTentMarker(x, z, scale) {
  const f = window.COAST_MAP_FEATURES;
  const here = ([tx,tz]) => tx === x && tz === z;
  return (scale >= LINCE_DETAIL && f?.north?.airbase?.tents.some(here)) ||
    (scale >= VEGA_DETAIL && f?.plains?.tents.some(here));
}

function _drawTents(ctx, toScreen, tents, scale) {
  ctx.save();
  ctx.fillStyle = "#daec90";
  ctx.strokeStyle = "#1e2919";
  ctx.lineWidth = 1;
  const r = Math.max(2.5, 5*scale);
  for (const p of tents) {
    // On phones the tents are only five pixels apart. Keep one whole
    // canvas pixel inside each symbol rather than on its sloping edge.
    const [x,z] = toScreen(...p).map(v=>Math.floor(v)+.5);
    ctx.beginPath();
    ctx.moveTo(x-r,z+.7*r);
    ctx.lineTo(x,z-1.3*r);
    ctx.lineTo(x+r,z+.7*r);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
  }
  ctx.restore();
}

function _tentLabels(ctx, toScreen, tents, scale, en) {
  const [[ax,z],[bx]] = tents;
  if (scale < .9) {
    _coastLabel(ctx,toScreen,en ? "Tents" : "Tiendas",(ax+bx)/2-(scale<.4 ? 31/scale : 0),z,"#e2f9a4",scale<.4 ? 3 : -16);
  } else {
    const offset = Math.sign(bx-ax)*Math.max(0,33/scale-Math.abs(bx-ax)/2);
    _coastLabel(ctx,toScreen,en ? "Armoury" : "Armería",ax-offset,z,"#e2f9a4",-5-12*scale);
    _coastLabel(ctx,toScreen,en ? "Supplies" : "Intendencia",bx+offset,z,"#e2f9a4",-5-12*scale);
  }
}

function _drawNorthRoutes(ctx, toScreen, n, scale) {
  const [x0, z0] = toScreen(n.bounds[0], n.bounds[1]);
  const [x1, z1] = toScreen(n.bounds[2], n.pass.at(-1)[1]);
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  ctx.lineCap = ctx.lineJoin = "round";
  const r = n.relief;
  if (r && scale >= .16) {
    const radius = Math.max(1.2,r.step*scale*.42);
    for (let z = r.heights.length-1; z < r.forest.length; ++z) {
      const wz = r.origin[1]+z*r.step;
      for (let x = 0; x < r.forest[z].length; ++x) {
        const cover = r.forest[z][x];
        if (!cover) continue;
        const wx = r.origin[0]+x*r.step+r.step/2;
        const [sx,sz] = toScreen(wx,wz+r.step/2);
        if (sx < -radius || sx > ctx.canvas.width+radius || sz < -radius || sz > ctx.canvas.height+radius) continue;
        ctx.beginPath();
        ctx.arc(sx,sz,radius*(.55+Math.min(.45,cover/18)),0,Math.PI*2);
        ctx.fillStyle = `rgba(18,61,35,${Math.min(.5,.12+cover*.025)})`;
        ctx.fill();
      }
    }
  }
  ctx.fillStyle = "#1f7187";
  ctx.strokeStyle = "#72c9d8";
  ctx.lineWidth = 1.1;
  for (const water of [n.river_banks,n.lake]) {
    _coastPath(ctx, toScreen, water);
    ctx.fill();
    ctx.stroke();
  }
  if (scale >= .16) {
    for (const [cx,cz] of [n.refuge,n.landing]) {
      const [mx,mz] = toScreen(cx,cz);
      ctx.beginPath();
      ctx.arc(mx,mz,28*scale,0,Math.PI*2);
      ctx.fillStyle = "rgba(105,122,69,.24)";
      ctx.fill();
    }
  }
  const mine = n.mine;
  function trail(line, underground = false) {
    ctx.beginPath();
    for (const [x,z] of line) ctx.lineTo(...toScreen(x,z));
    if (scale >= .16) {
      ctx.lineWidth = Math.max(3.4,5*scale);
      ctx.strokeStyle = "rgba(35,29,17,.82)";
      ctx.stroke();
      ctx.lineWidth = Math.max(1.6,2.4*scale);
    } else {
      ctx.lineWidth = 1.2;
    }
    if (underground) {
      ctx.lineCap = "butt";
      ctx.setLineDash([Math.max(5,4*scale),Math.max(3,2*scale)]);
    }
    ctx.strokeStyle = underground ? "#ffd8a0" : "#efce90";
    ctx.stroke();
    if (underground) {
      ctx.setLineDash([]);
      ctx.lineCap = "round";
    }
  }
  for (const line of [n.trail,...n.coast_trails,n.pass,...n.high.trails]) trail(line);
  const base = n.airbase;
  if (base) {
    const [[west,north],[east,south]] = base.corners;
    _coastRect(ctx,toScreen,...base.site,(east-west)/2,(south-north)/2);
    ctx.fillStyle = "#4e584d";
    ctx.fill();
    ctx.lineWidth = Math.max(1,1.1*scale);
    ctx.strokeStyle = "#e4bb77";
    ctx.stroke();
    trail(base.roads[0]);
    if (scale >= LINCE_DETAIL) {
      for (const road of base.roads.slice(1)) trail(road);
      const structure = (p,w,d,color) => {
        _coastRect(ctx,toScreen,...p,w/2,d/2);
        ctx.fillStyle = color;
        ctx.fill();
        ctx.lineWidth = 1;
        ctx.strokeStyle = "#242b22";
        ctx.stroke();
      };
      for (const p of base.hangars) structure(p,28,28,"#aeb2a2");
      structure(base.tower,12,12,"#e2a15e");
      structure(base.garage,22,20,"#93ab84");
      for (const p of base.parking) structure(p,6,9,"#e6d7a1");
      _drawTents(ctx,toScreen,base.tents,scale);
    }
  }
  if (scale >= .16) {
    trail(mine.access);
    trail(mine.approach);
    for (const drive of [mine.galleries,...mine.headings]) {
      trail(drive,true);
      if (scale >= .42) {
        ctx.beginPath();
        ctx.arc(...toScreen(...drive.at(-1)),3,0,2*Math.PI);
        ctx.fillStyle = "#ff996e";
        ctx.fill();
        ctx.lineWidth = 1;
        ctx.strokeStyle = "#24180e";
        ctx.stroke();
      }
    }
  }
  // Leave the ford wet and legible even when zoomed in to the width of the trail.
  if (scale >= .22) {
    ctx.beginPath();
    ctx.arc(...toScreen(...n.ford),Math.max(2,scale*1.6),0,Math.PI*2);
    ctx.fillStyle = "#67d1de";
    ctx.fill();
  }
  ctx.lineWidth = 1;
  ctx.strokeStyle = "#211a10";
  ctx.fillStyle = "#f2bc6f";
  const [mx,mz] = toScreen(...mine.site);
  ctx.fillRect(mx-3,mz-3,6,6);
  ctx.strokeRect(mx-3,mz-3,6,6);
  if (scale >= .22) {
    for (const p of [...n.pumps,...n.high.pumps]) {
      ctx.beginPath();
      ctx.arc(...toScreen(...p),3,0,2*Math.PI);
      ctx.fillStyle = "#74e8f8";
      ctx.fill();
      ctx.strokeStyle = "#082c34";
      ctx.stroke();
    }
  }
  if (scale >= .16) {
    const [rx,rz] = toScreen(...n.refuge);
    ctx.fillStyle = "#d7ad71";
    ctx.fillRect(rx-3,rz-3,6,6);
    ctx.strokeStyle = "rgba(24,19,12,.8)";
    ctx.lineWidth = 1;
    ctx.strokeRect(rx-3,rz-3,6,6);
    ctx.font = "bold 8px sans-serif";
    ctx.textAlign = "center";
    for (const p of [n.landing,mine.landing,n.high.pad,...(scale >= LINCE_DETAIL && base ? base.pads : [])]) {
      const [lx,lz] = toScreen(...p);
      ctx.beginPath();
      ctx.arc(lx,lz,5,0,Math.PI*2);
      ctx.fillStyle = "#162628";
      ctx.fill();
      ctx.strokeStyle = "#acd8df";
      ctx.stroke();
      ctx.fillStyle = "#c8edf2";
      ctx.fillText("H",lx,lz+3);
    }
  }
  ctx.restore();
}

function drawNorthLandmarks(ctx, toScreen) {
  const n = window.COAST_MAP_FEATURES?.north;
  if (!n) return;
  const scale = toScreen(1,0)[0] - toScreen(0,0)[0];
  const en = document.documentElement.lang === "en";
  const mine = n.mine;
  const base = n.airbase;
  _coastLabel(ctx,toScreen,en ? "Observatory" : "Observatorio",...n.high.observatory,"#ffda97",18);
  if (scale >= .045) {
    _coastLabel(ctx,toScreen,en ? "High Rock" : "Peña Alta",...n.high.lookout,"#e5ebd5",-10);
    if (scale >= .14) n.high.huts.forEach((p,i) =>
      _coastLabel(ctx,toScreen,(en ? "Lodge " : "Refugio ")+(i+1),...p,"#ffe2ae",17));
  }
  if (base && scale >= .065) {
    _coastLabel(ctx,toScreen,en ? "Lince Air Base" : "Base Lince",...base.site,"#ffd68d",15+60*scale);
    if (scale >= .7) {
      const offset = scale < 1.15 ? 34/scale : 0;
      _coastLabel(ctx,toScreen,en ? "Tower" : "Torre",base.tower[0]-offset,base.tower[1],"#ffdd95",4);
      _coastLabel(ctx,toScreen,en ? "Garage" : "Taller",base.garage[0]+offset,base.garage[1],"#e4fbd3",4);
      base.hangars.forEach((p,i) => _coastLabel(ctx,toScreen,`0${i+1}`,...p,"#fff6da",4));
      _tentLabels(ctx,toScreen,base.tents,scale,en);
    }
  }
  if (scale >= .42) {
    _coastLabel(ctx,toScreen,"La Veta",mine.site[0]+28/scale,mine.site[1],"#ffd8a0",3);
    mine.levels.forEach(([x,z,depth],i) =>
      _coastLabel(ctx,toScreen,`${depth} m`,x+(i ? 22/scale : 0),z,"#fff3bb",i===2 ? 4 : -9));
    [...mine.headings,mine.galleries].forEach((drive,i) => {
      const [x,z] = drive.at(-1);
      const side = Math.sign(x-drive.at(-2)[0]);
      _coastLabel(ctx,toScreen,(en ? "Face " : "Frente ")+`0${i+1}`,x+side*32/scale,z,"#ffb892",4);
    });
    _coastLabel(ctx,toScreen,en ? "Landing" : "Helipuerto",...mine.landing,"#c8edf2",17);
    for (const [x,z] of n.pumps) _coastLabel(ctx,toScreen,en ? "Pump" : "Bomba",x-26/scale,z,"#86e6ef",3);
  } else if (scale >= .065) {
    _coastLabel(ctx,toScreen,en ? "Mines" : "Minas",...mine.site,"#ffd8a0",-10-40*scale);
  }
  if (scale >= .065 && scale < .14) {
    _coastLabel(ctx, toScreen, en ? "North Valley" : "Valle Norte", ...n.refuge, "#c9ead5", -9);
  }
  if (scale >= .14) {
    _coastLabel(ctx, toScreen, en ? "Refuge" : "Refugio", ...n.refuge, "#efce90", -16);
    _coastLabel(ctx, toScreen, en ? "Lake" : "Lago", ...n.lake_center, "#95e1f0", 8);
    _coastLabel(ctx, toScreen, en ? "Cima ford" : "Vado de Cima", ...n.ford, "#95e1f0", 19);
    _coastLabel(ctx, toScreen, en ? "Green pass" : "Collado verde", ...n.coast_trails[1].at(-1), "#c9ead5", -12);
    _coastLabel(ctx, toScreen, en ? "North beach" : "Playa norte", ...n.coast_trails[0].at(-1), "#efce90", -12);
    _coastLabel(ctx, toScreen, en ? "Summit turnoff" : "Cruce de Cima", ...n.trail[0], "#efce90", 17);
    _coastLabel(ctx, toScreen, en ? "Estuary" : "Estuario", ...n.river.at(-1), "#95e1f0", 17);
  }
}

// Always use the live position. The survey only supplies the painted bays,
// never placeholder vehicles at a pad that may have been vacated.
function drawLinceVehicles(ctx,toScreen,data) {
  const scale = toScreen(1,0)[0]-toScreen(0,0)[0];
  for (const [id,v] of Object.entries({...data.helicopters,...data.ground_vehicles})) {
    const civil = v?.kind === "van" || v?.kind === "pickup" || v?.kind === "jeep";
    const truck = v?.kind === "humvee" || civil;
    const airplane = v?.kind === "cessna";
    if ((!truck && !airplane && v?.kind !== "apache") || !v.pos) continue;
    const [x,z] = toScreen(v.pos[0],v.pos[2]);
    const color = v.destroyed ? "#ed6b5b" : civil ? "#74ebe0" : (truck ? "#b3f994" : "#ffb952");
    const size = truck ? Math.min(1,Math.max(.45,scale*.85)) : Math.min(1,Math.max(.5,scale*2));
    ctx.save();
    ctx.translate(x,z);
    ctx.rotate(-v.rot || 0);
    ctx.scale(size,size);
    ctx.lineWidth = 1.5;
    ctx.fillStyle = color;
    ctx.strokeStyle = "#181e1a";
    if (truck) {
      ctx.fillRect(-4,-6,8,12);
      ctx.strokeRect(-4,-6,8,12);
      ctx.fillStyle = "#23332d";
      ctx.fillRect(-3,-3,6,2);
    } else {
      ctx.beginPath();
      const outline = airplane
        ? [[0,-8],[1,-6],[1,-3],[10,-2],[10,0],[1,0],[1,5],[4,6],[4,7],[-4,7],[-4,6],[-1,5],[-1,0],[-10,0],[-10,-2],[-1,-3],[-1,-6]]
        : [[0,-9],[4,-1],[9,2],[2,2],[0,10],[-2,2],[-9,2],[-4,-1]];
      for (const p of outline) ctx.lineTo(...p);
      ctx.closePath();
      ctx.fill();
      ctx.stroke();
    }
    if (v.destroyed) {
      ctx.beginPath();
      ctx.moveTo(-5,-5); ctx.lineTo(5,5);
      ctx.moveTo(-5,5); ctx.lineTo(5,-5);
      ctx.stroke();
    }
    ctx.restore();
    const number = id.split("_").at(-1);
    if (scale >= .7 || v.occupied) {
      const model = v.camper ? "Senda Camper" : v.kind === "van" ? "Senda" : v.kind === "jeep" ? "Jeep Willys" : "Vega";
      let label = airplane ? "Cessna 172" : civil ? model : truck ? (scale < 4 && !v.occupied ? `V${number}` : `Humvee ${number}`)
        : (scale < 1.6 && !v.occupied ? `A${number}` : `Apache ${number}`);
      if (Number.isFinite(v.fuel) && (v.occupied || scale > 5)) label += ` · ${v.fuel} L`;
      const offset = truck && number==="2" && scale<1.15 ? 17/scale : 0;
      _coastLabel(ctx,toScreen,label,v.pos[0]+offset,v.pos[2],color,truck && number==="2" && !offset ? 18 : -12);
    }
  }
}

function drawBoats(ctx,toScreen,boats) {
  const scale = toScreen(1,0)[0]-toScreen(0,0)[0];
  const en = document.documentElement.lang === "en";
  for (const [id,v] of Object.entries(boats || {})) {
    if (!v?.pos || (scale<.16 && !v.occupied)) continue;
    const [x,z] = toScreen(v.pos[0],v.pos[2]);
    const ship = v.kind==="fishing" && window.COAST_MAP_FEATURES?.gelliswick;
    const margin = ship ? Math.max(10,20*scale) : 8;
    if (x < -margin || x > ctx.canvas.width+margin || z < -margin || z > ctx.canvas.height+margin) continue;
    const name = v.kind==="fishing" ? "Gelliswick" : v.kind==="cruiser" ? "Aurora" : v.kind==="sail" ? "Esperanza"
      : id==="eastfishtender" ? (en ? "Gelliswick tender" : "Auxiliar Gelliswick")
      : id==="easttender" ? (en ? "Aurora tender" : "Auxiliar Aurora") : (en ? "Rowboat" : "Barca");
    if (v.destroyed) {
      ctx.save();
      ctx.translate(x,z);
      ctx.beginPath();
      ctx.moveTo(-4,-4); ctx.lineTo(4,4);
      ctx.moveTo(-4,4); ctx.lineTo(4,-4);
      ctx.strokeStyle = "#081e27";
      ctx.lineWidth = 4;
      ctx.stroke();
      ctx.strokeStyle = "#ed6b5b";
      ctx.lineWidth = 2;
      ctx.stroke();
      ctx.restore();
      if (scale > (ship ? .35 : 3))
        _coastLabel(ctx,toScreen,(en ? "Wreck: " : "Pecio: ")+name,v.pos[0],v.pos[2],"#ed6b5b",18);
      continue;
    }
    const size = Math.max(.48,Math.min(1,scale*.8)) * (v.kind==="cruiser" ? 1.35 : 1);
    ctx.save();
    ctx.translate(x,z);
    // The bow points along local +Z, unlike the nose of the aircraft.
    ctx.rotate(-v.rot || 0);
    if (ship) {
      // Use live position and heading, never a ship painted into the berth.
      const s = Math.max(.46,scale);
      ctx.scale(s,s);
      ctx.beginPath();
      for (const [dx,dz] of ship.rail) ctx.lineTo(dx,dz);
      for (let i=ship.rail.length-1; i>=0; --i) ctx.lineTo(-ship.rail[i][0],ship.rail[i][1]);
      ctx.closePath();
      ctx.lineWidth = 1.4/s;
      ctx.strokeStyle = "#081e27";
      ctx.fillStyle = v.occupied ? "#ffffff" : "#83d9ff";
      ctx.fill();
      ctx.stroke();
      ctx.fillStyle = "#163544";
      ctx.fillRect(-4.5,-4,9,14);
      ctx.fillStyle = "#ffb952";
      ctx.fillRect(-3.5,-3,7,10);
      const [rail,aft] = ship.ladder;
      for (const side of [-1,1]) ctx.fillRect(side*rail-1,aft-1.4,2,2.8);
      ctx.restore();
      if (scale>.35 || v.occupied) {
        const offset = s*(7+12*Math.abs(Math.cos(v.rot || 0)))+15;
        _coastLabel(ctx,toScreen,name,v.pos[0],v.pos[2],"#83d9ff",offset);
      }
      continue;
    }
    ctx.scale(size,size);
    ctx.lineWidth=1.4;
    ctx.strokeStyle="#081e27";
    ctx.fillStyle=v.occupied ? "#ffffff" : "#83d9ff";
    ctx.beginPath();
    for (const p of [[-3,-5],[3,-5],[3,2],[0,7],[-3,2]]) ctx.lineTo(...p);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();
    ctx.restore();
    if (scale>3 || v.occupied) {
      _coastLabel(ctx,toScreen,name,v.pos[0],v.pos[2],"#83d9ff",18);
    }
  }
}

function _drawSouthValley(ctx, toScreen, halfSpan, south, labels) {
  const [west, north, east, end] = south.bounds;
  const [left, top] = toScreen(west, north);
  const [right, bottom] = toScreen(east, end);
  if (right < 0 || left > ctx.canvas.width || bottom < 0 || toScreen(0, south.city[1])[1] > ctx.canvas.height) return;
  ctx.save();
  const approach = toScreen(0, south.city[3])[1];
  const fields = ctx.createLinearGradient(0, approach, 0, top);
  fields.addColorStop(0, "rgba(76,112,64,0)");
  fields.addColorStop(1, "rgba(76,112,64,0.28)");
  ctx.fillStyle = fields;
  ctx.fillRect(left, approach, right - left, bottom - approach);
  ctx.lineJoin = ctx.lineCap = "round";
  const m = (bottom - top) / (end - north);
  // Use the radii and orientation of the playable ridges for a relief key,
  // not a second map projection. Godot +Y yaw turns +X towards -Z.
  ctx.save();
  ctx.beginPath();
  ctx.rect(left, top, right - left, bottom - top);
  ctx.clip();
  const [ox, oz] = toScreen(0, 0);
  ctx.translate(ox, oz);
  ctx.scale((right - left) / (east - west), m);
  for (const [x, z, rx, rz, height, yaw] of south.ridges || []) {
    ctx.save();
    ctx.translate(x,z);
    ctx.rotate(-yaw * Math.PI / 180);
    ctx.scale(rx,rz);
    ctx.globalAlpha = Math.min(1, .34 + height / 40);
    const relief = ctx.createRadialGradient(0,0,0,0,0,1);
    relief.addColorStop(0, "#80835d");
    relief.addColorStop(.55, "#455c3b");
    relief.addColorStop(1, "rgba(54,75,47,0)");
    ctx.fillStyle = relief;
    ctx.fillRect(-1,-1,2,2);
    if (halfSpan <= 420) {
      ctx.lineWidth = .7 / (m * Math.min(rx,rz));
      ctx.strokeStyle = "rgba(169,182,117,.37)";
      for (const radius of [.42,.75]) {
        ctx.beginPath();
        ctx.arc(0,0,radius,0,Math.PI*2);
        ctx.stroke();
      }
    }
    ctx.restore();
  }
  ctx.restore();
  const line = (points, width, color) => {
    ctx.beginPath();
    points.forEach(([x, z], i) => {
      const [sx, sz] = toScreen(x, z);
      if (i === 0) ctx.moveTo(sx, sz);
      else ctx.lineTo(sx, sz);
    });
    ctx.lineWidth = Math.max(1, width * m);
    ctx.strokeStyle = color;
    ctx.stroke();
  };
  // The valley feeds into the existing city's south ring at both ends.
  const [x0, z0, x1, z1] = south.city;
  line([[x0,z0],[x1,z0],[x1,z1],[x0,z1],[x0,z0]], 7, "#56635c");
  for (const z of [z0 + 40, z1 - 40]) line([[x0,z],[x1,z]], 7, "#56635c");
  for (const [x, z] of [south.road[0], south.road[south.road.length - 1]]) {
    line([[x,z0],[x,z]], 7, "#56635c");
  }
  if (halfSpan <= 620) line(south.road, south.width + 2, "#413d31");
  line(south.road, south.width, "#cfc29a");
  if (halfSpan <= 620) {
    for (const drive of south.drives) line(drive, 3.3, "#937754");
    if (halfSpan <= 340) {
      // Orchard rows; the game jitters each tree by up to 55 cm.
      ctx.fillStyle = "#73995c";
      south.groves.forEach(([x, z], i) => {
        ctx.beginPath();
        for (let tree = 0; tree < 16; ++tree) {
          if (tree === 5 + i * 4) continue;
          const [sx, sz] = toScreen(x + 6.2 * (tree % 4), z + 6.5 * Math.floor(tree / 4));
          ctx.moveTo(sx, sz);
          ctx.arc(sx, sz, 2 * m, 0, Math.PI * 2);
        }
        ctx.fill();
      });
    }
    for (const farm of south.farms) {
      for (const [pos, color] of [[farm.house, "#6c8cff"], [farm.barn, "#d7ad71"]]) {
        const [sx, sz] = toScreen(...pos);
        ctx.fillStyle = color;
        ctx.fillRect(sx - 3, sz - 3, 6, 6);
      }
      const cx = (farm.barn[0] + farm.house[0]) / 2;
      const cz = Math.min(farm.house[1], farm.barn[1]);
      if (labels) _coastLabel(ctx, toScreen, _coastText(farm), cx, cz, "#ebd9b8", -10);
    }
  }
  if (labels && halfSpan <= 1100) _coastLabel(ctx, toScreen, _coastText(south), (west + east) / 2, end, "#c8e4ae", -12);
  ctx.restore();
}

function _drawPlains(ctx, toScreen, plains, scale) {
  const [x0,z0] = toScreen(...plains.bounds);
  const [x1,z1] = toScreen(...plains.bounds.slice(2));
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  ctx.beginPath();
  ctx.rect(x0,z0,x1-x0,z1-z0);
  ctx.clip();
  _drawRelief(ctx,toScreen,plains.relief);
  const marsh = plains.marsh;
  const [left,top,right,bottom] = marsh.bounds;
  if (!_reliefBitmaps.has(marsh)) {
    const water = document.createElement("canvas");
    water.width = (right-left)/marsh.step;
    water.height = marsh.rows.length;
    const paint = water.getContext("2d");
    paint.fillStyle = "#216a79";
    marsh.rows.forEach((row,z) => {
      for (let i=0; i<row.length; i+=2) paint.fillRect(row[i],z,row[i+1]-row[i],1);
    });
    _reliefBitmaps.set(marsh,water);
  }
  ctx.drawImage(_reliefBitmaps.get(marsh),...toScreen(left,top),(right-left)*scale,(bottom-top)*scale);
  ctx.restore();
}

function _drawSouthernRoutes(ctx, toScreen, p, scale) {
  // Both roads start on the earlier surveys, north of the plains' own bounds.
  if (toScreen(0,p.roads[0][0][1])[1] > ctx.canvas.height || toScreen(p.bounds[2],p.bounds[3])[0]<0) return;
  ctx.save();
  ctx.lineJoin = ctx.lineCap = "round";
  function block(pos,w,d,color) {
    _coastRect(ctx,toScreen,...pos,w,d);
    ctx.fillStyle = color;
    ctx.fill();
    ctx.strokeStyle = "#151e1c";
    ctx.lineWidth = 1;
    ctx.stroke();
  }
  block(p.town,180,134,"#494f45");
  block(p.airport,267,118,"#47534f");
  for (const [lines,color,width] of [[p.tracks,"#cb9d60",p.track_width || p.width],[p.roads,"#e5c48c",p.width]]) {
    ctx.beginPath();
    for (const line of lines) {
      ctx.moveTo(...toScreen(...line[0]));
      for (const point of line.slice(1)) ctx.lineTo(...toScreen(...point));
    }
    ctx.lineWidth = Math.max(1.25,width*scale);
    ctx.strokeStyle = color;
    ctx.stroke();
  }
  const [x,z,w,h] = p.runway;
  if (p.pasture) {
    const [gx,gz,gw,gh] = p.pasture;
    block([gx,gz],gw,gh,"#879457");
    for (const side of [-1,1]) block([gx+side*(gw-3),gz],3,gh,"#e5e0c5");
  }
  if (scale >= .2) {
    for (const side of [-1,1]) block([x+side*204,z-52],10,39,"#626b6a");
  }
  block([x,z],w,h,"#626b6a");
  ctx.beginPath();
  ctx.moveTo(...toScreen(x-w,z));
  ctx.lineTo(...toScreen(x+w,z));
  ctx.lineWidth = Math.max(1,scale*1.2);
  ctx.setLineDash([Math.max(4,scale*31),Math.max(3,scale*17)]);
  ctx.strokeStyle = "#f2f4dc";
  ctx.stroke();
  ctx.setLineDash([]);
  if (scale >= VEGA_DETAIL) {
    for (const pt of p.blocks) block(pt,17,8,"#a2b6ba");
    for (const pt of p.bays) block(pt,12,10,"#bc8565");
    for (const pt of p.hangars) block(pt,14,14,"#a3b6b1");
    block(p.terminal,29,12,"#b8d9dd");
    const tower = Math.max(6,2.5/scale);
    block(p.tower,tower,tower,"#e4b878");
    _drawTents(ctx,toScreen,p.tents,scale);
  }
  ctx.restore();
}

function _drawFrontierSites(ctx, toScreen, f, scale) {
  const p = f.plains, high = f.north.high;
  ctx.save();
  function mark(pos,color,r=3,square=false) {
    if (!pos) return;
    const [x,y] = toScreen(...pos);
    if (x < -r || y < -r || x > ctx.canvas.width+r || y > ctx.canvas.height+r) return;
    ctx.fillStyle = color;
    ctx.strokeStyle = "#10211c";
    ctx.lineWidth = 1.1;
    ctx.beginPath();
    if (square) ctx.rect(x-r,y-r,r*2,r*2);
    else ctx.arc(x,y,r,0,2*Math.PI);
    ctx.fill();
    ctx.stroke();
  }
  function pad(pos) {
    mark(pos,"#162628",5);
    ctx.fillStyle = "#b6f0ff";
    ctx.textAlign = "center";
    ctx.font = "bold 8px sans-serif";
    const [x,y] = toScreen(...pos);
    ctx.fillText("H",x,y+3);
  }
  mark(high.observatory,"#ffda97",4);
  if (p.tejeras && scale<.45) mark(p.tejeras.pos,"#f6b47b",3.5,true);
  mark(high.lookout,"#e7ead4");
  for (const pos of [...high.huts,...p.huts]) mark(pos,"#e1b87b",scale<.22 ? 2.5 : 3.5,true);
  for (const pos of p.banks) mark(pos,"#80eee1",3);
  if (scale>=.2) {
    for (const pos of [...f.fuel,...p.fuel]) mark(pos,"#ff9653",3,true);
    for (const pos of [...p.pumps,f.pier.pump]) mark(pos,"#74e8f8");
    p.pads.forEach(pad);
    for (const i of f.islands) {
      if (i.lighthouse) mark(i.lighthouse,"#ffe69b",4);
      if (i.pad && scale>=.56) pad(i.pad);
      mark(i.hut,"#e1b87b",3,true);
      mark(i.pump,"#74e8f8");
      if (scale>=.75) mark(i.rod,"#a2ffa3",2);
    }
    for (const point of f.buoys) mark(point,"#f3bb57",2);
  }
  ctx.restore();
}

// BuildingDamage.Status, in the same order as the reader in RefugeMap.
// Each survey row is [stable ID, world X, world Z, condition, work phase].
function drawBuildingStatus(ctx, toScreen, buildings, scale) {
  const key = document.getElementById("buildingLegend");
  const colors = ["#45db83", "#ffdc48", "#ff8b32", "#ff5051", "#53b4ff"];
  const layers = colors.map(() => []);
  for (const lot of Array.isArray(buildings) ? buildings : []) {
    if (Array.isArray(lot) && Number.isFinite(lot[1]) && Number.isFinite(lot[2]) && Number.isInteger(lot[3]))
      layers[lot[3]]?.push(lot);
  }
  if (key) {
    const en = document.documentElement.lang === "en";
    const names = en ? ["Intact","Damaged","Partial loss","Collapsed","Rebuilding"]
      : ["Intactos","Dañados","Destrucción parcial","Derrumbados","En reconstrucción"];
    const totals = layers.map(layer => layer.length);
    if (key.dataset.counts !== totals.join()) {
      key.dataset.counts = totals.join();
      key.hidden = !totals.some(Boolean);
      key.replaceChildren(...names.map((name,i) => {
        const label = document.createElement("span"), swatch = document.createElement("i");
        swatch.className = "dot";
        swatch.style.background = colors[i];
        label.append(swatch, `${name} ${totals[i]}`);
        return label;
      }));
      if (totals[4]) {
        const phases = document.createElement("span");
        phases.style.color = colors[4];
        phases.textContent = en ? "1 Clearing · 2 Scaffolding · 3 Roofing" : "1 Desescombro · 2 Andamios · 3 Cubierta";
        key.append(phases);
      }
    }
  }
  ctx.save();
  // Give a ruin priority over touching roofs at atlas scale. Leave moving
  // players and vehicles on top of the fixed locations.
  for (const state of [0,1,2,4,3]) {
    const work = state === 4 && scale >= .5;
    const size = work ? 14 : scale >= .5 ? 10 : state === 0 ? 4 : 7;
    const rim = size > 4 ? 2 : 1;
    for (const [,x,z,,phase] of layers[state]) {
      const [sx,sz] = toScreen(x,z);
      const u = Math.round(sx-size/2), v = Math.round(sz-size/2);
      ctx.fillStyle = "#101b19";
      ctx.fillRect(u-rim,v-rim,size+2*rim,size+2*rim);
      ctx.fillStyle = colors[state];
      ctx.fillRect(u,v,size,size);
      if (work && [1,2,3].includes(phase)) {
        ctx.fillStyle = "#101b19";
        ctx.font = "bold 12px sans-serif";
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(phase, u+size/2, v+size/2+1);
      }
    }
  }
  ctx.restore();
}

function _drawTejeras(ctx,toScreen,village,scale,en,ruins) {
  const names = {tejeras_olmo:"Olmo", tejeras_venta:en?"Inn":"Venta", tejeras_ermita:en?"Chapel":"Ermita",
    tejeras_botica:en?"Pharmacy":"Botica", tejeras_horno:en?"Kiln":"Horno"};
  ctx.save();
  ctx.lineJoin = "round";
  const [cx,cz] = toScreen(...village.pos);
  ctx.strokeStyle = "#dfbb85";
  ctx.beginPath();
  ctx.arc(cx,cz,4.6*scale,0,2*Math.PI);
  ctx.stroke();
  for (const house of village.houses) {
    const fallen = ruins.includes(house.id);
    _coastPath(ctx,toScreen,house.outline);
    ctx.fillStyle = fallen ? "#514a46" : "#ca8760";
    ctx.fill();
    ctx.lineWidth = 1.25;
    ctx.strokeStyle = fallen ? "#b8aaa0" : "#371f15";
    ctx.stroke();
    // The survey starts with the facade facing the square (local -Z).
    const [a,b,c,d] = house.outline.map(p=>toScreen(...p));
    ctx.beginPath();
    if (fallen) {
      ctx.moveTo(...a); ctx.lineTo(...c);
      ctx.moveTo(...b); ctx.lineTo(...d);
      ctx.strokeStyle = "#ff9980";
    } else {
      ctx.moveTo((a[0]*.6+b[0]*.4),(a[1]*.6+b[1]*.4));
      ctx.lineTo((a[0]*.4+b[0]*.6),(a[1]*.4+b[1]*.6));
      ctx.strokeStyle = "#ffedac";
      ctx.lineWidth = 2.5;
    }
    ctx.stroke();
    if (scale >= 1.25) {
      const dy = house.pos[1] > village.pos[1] ? 7*scale+11 : -7*scale-3;
      _coastLabel(ctx,toScreen,names[house.id],...house.pos,fallen?"#ffab96":"#f9dfb8",dy);
    }
  }
  ctx.restore();
}

function drawSouthLandmarks(ctx,toScreen,ruins=[]) {
  const p = window.COAST_MAP_FEATURES?.plains;
  if (!p) return;
  const scale = toScreen(1,0)[0]-toScreen(0,0)[0];
  const en = document.documentElement.lang === "en";
  const town = (pos,text,color,dy) => _coastLabel(ctx,toScreen,text,...pos,color,dy);
  if (p.tejeras) {
    if (scale>=.45) _drawTejeras(ctx,toScreen,p.tejeras,scale,en,ruins);
    if (scale>=.035) town(p.tejeras.pos,"Las Tejeras","#ffdcad",scale<.45 ? -9 : -29*scale-18);
  }
  town(p.town,"La Ferrera","#ffdcad",-10);
  town(p.airport,scale < .1 ? "La Vega" : en ? "La Vega Airport" : "Aeropuerto La Vega","#d1f6ff",scale >= .2 ? -72*scale-10 : -12);
  if (scale >= .035) town(p.stops[3],en ? "Junquera marsh" : "Pantano de Junquera","#91eee6",-11);
  if (scale >= .065) {
    const stops = ["El Puerto","Ventorro","Los Llanos","","El Canal","La Sauceda",scale>.25 ? "Salinas" : "","El Encinar"];
    p.stops.forEach((pos,i) => {
      if (stops[i]) town(pos,stops[i],"#ffdfa6",i===0 ? -9 : 16);
    });
  }
  if (scale>=.18) p.banks.forEach((pos,i) => town(pos,(en ? "Fishing " : "Pesca ")+(i+1),"#91eee6",16));
  if (scale>=.4) town(p.mill,en ? "Foundry" : "Fundición","#ffd0ae",-11);
  if (scale>=.2) {
    _tentLabels(ctx,toScreen,p.tents,scale,en);
    town(p.terminal,"Terminal","#d1f6ff",24);
    town(p.tower,en ? "Tower" : "Torre","#ffdfa6",scale<.4 ? 13 : 16);
  }
}

function _drawIsland(ctx,toScreen,island,scale) {
  const [left,top,right,bottom] = island.bounds;
  const [x0,z0] = toScreen(left,top), [x1,z1] = toScreen(right,bottom);
  if (x1<0 || z1<0 || x0>ctx.canvas.width || z0>ctx.canvas.height) return;
  const detail = scale >= .38;
  ctx.save();
  ctx.lineJoin = "round";
  _coastPath(ctx,toScreen,island.points);
  ctx.fillStyle = detail ? "#a89a69" : "#254e31";
  ctx.fill();
  ctx.strokeStyle = "#cdb069";
  ctx.lineWidth = detail ? 1.5 : .75;
  ctx.stroke();
  if (detail) {
    // Clip the independently simplified contour bands to the surveyed beach.
    ctx.clip();
    const colors = ["#607d49","#3f6941","#305a38","#345637","#465c3a",
      "#646c49","#797354","#928267","#aa997b"];
    ctx.strokeStyle = "rgba(233,232,177,.25)";
    ctx.lineWidth = .7;
    island.contours.forEach((rings,index) => {
      ctx.fillStyle = colors[index];
      for (const ring of rings) {
        _coastPath(ctx,toScreen,ring);
        ctx.fill();
        ctx.stroke();
      }
    });
    if (scale >= .65) {
      const r = Math.min(6,1.9*scale);
      ctx.beginPath();
      for (const p of island.trees) {
        const [tx,tz] = toScreen(...p);
        ctx.moveTo(tx+r,tz);
        ctx.arc(tx,tz,r,0,2*Math.PI);
      }
      ctx.fillStyle = "rgba(8,44,29,.7)";
      ctx.fill();
      ctx.strokeStyle = "rgba(166,198,120,.4)";
      ctx.stroke();
    }
  }
  ctx.restore();
}

function drawCoastMapLayer(ctx, toScreen, halfSpan, labels=true) {
  const f = window.COAST_MAP_FEATURES;
  if (!f) return;
  const scale = toScreen(1,0)[0] - toScreen(0,0)[0];
  if (f.west) _drawWestTerrain(ctx,toScreen,f);
  if (f.north) _drawNorthTerrain(ctx,toScreen,f.north,f.shore);
  if (f.south) _drawSouthValley(ctx, toScreen, halfSpan, f.south,labels);
  _drawPlains(ctx,toScreen,f.plains,scale);
  const detail = halfSpan <= 620;
  const seaTop = f.sea[1], seaBottom = f.sea[3], seaEast = f.sea[2];
  const shore = f.shore && f.shore.length > 1
    ? f.shore
    : [[f.shore_x, seaTop], [f.shore_x, seaBottom]];
  // Sea polygon: the wavy waterline on the west, the map edge on the east.
  ctx.beginPath();
  shore.forEach((p, i) => {
    const [sx, sz] = toScreen(p[0], p[1]);
    if (i === 0) ctx.moveTo(sx, sz);
    else ctx.lineTo(sx, sz);
  });
  const [eastS, eastB] = toScreen(seaEast, seaBottom);
  const [, eastT] = toScreen(seaEast, seaTop);
  ctx.lineTo(eastS, eastB);
  ctx.lineTo(eastS, eastT);
  ctx.closePath();
  ctx.fillStyle = "rgba(21,82,104,0.34)";
  ctx.fill();

  ctx.strokeStyle = "rgba(83,179,204,0.16)";
  ctx.lineWidth = 1;
  for (let waveZ=seaTop+240; waveZ<seaBottom; waveZ+=430) {
    if (toScreen(0,waveZ+8)[1]<0 || toScreen(0,waveZ-8)[1]>ctx.canvas.height) continue;
    ctx.beginPath();
    const start = shore[Math.round((waveZ-seaTop)*(shore.length-1)/(seaBottom-seaTop))][0] + 24;
    for (let x = start; x <= seaEast; x += 25) {
      const z = waveZ + Math.sin(x / 47 + waveZ) * 8;
      const [wx, wz] = toScreen(x, z);
      if (x === start) ctx.moveTo(wx, wz);
      else ctx.lineTo(wx, wz);
    }
    ctx.stroke();
  }

  // The sand follows the very same chain as the sea. Use the same base
  // under the translucent colour at the city and the shaded valley.
  ctx.beginPath();
  shore.forEach((p, i) => {
    const [sx, sz] = toScreen(p[0] - (f.beach_width || 11), p[1]);
    if (i === 0) ctx.moveTo(sx, sz);
    else ctx.lineTo(sx, sz);
  });
  for (let i = shore.length - 1; i >= 0; i--) {
    const [sx, sz] = toScreen(shore[i][0], shore[i][1]);
    ctx.lineTo(sx, sz);
  }
  ctx.closePath();
  ctx.fillStyle = "#080d0b";
  ctx.fill();
  ctx.fillStyle = "rgba(184,151,83,0.25)";
  ctx.fill();
  ctx.strokeStyle = "rgba(216,188,116,0.55)";
  ctx.lineWidth = 1.5;
  ctx.beginPath();
  shore.forEach((p, i) => {
    const [sx, sz] = toScreen(p[0], p[1]);
    if (i === 0) ctx.moveTo(sx, sz);
    else ctx.lineTo(sx, sz);
  });
  ctx.stroke();

  if (f.north) _drawNorthRoutes(ctx,toScreen,f.north,scale);
  // The existing dam crest and lock, not a new trail, own the final crossing.
  if (f.west) _drawWestRoutes(ctx,toScreen,f.west,scale);
  _drawSouthernRoutes(ctx,toScreen,f.plains,scale);
  for (const island of f.islands) _drawIsland(ctx,toScreen,island,scale);

  for (const site of f.military_sites) {
    _coastRect(ctx, toScreen, site.pos[0], site.pos[1], site.half_x, site.half_z);
    ctx.fillStyle = "rgba(217,107,39,0.12)";
    ctx.fill();
    ctx.strokeStyle = "rgba(217,107,39,0.72)";
    ctx.lineWidth = Math.min(1.4,8*scale);
    ctx.stroke();
  }

  const st = f.station;
  _coastRect(ctx, toScreen, st.pos[0], st.pos[1], st.half_x, st.half_z);
  ctx.fillStyle = "rgba(108,140,255,0.16)";
  ctx.fill();
  ctx.strokeStyle = "rgba(150,174,255,0.72)";
  ctx.lineWidth = 1.3;
  ctx.stroke();

  const pier = f.pier;
  ctx.strokeStyle = "rgba(139,94,54,0.95)";
  ctx.lineWidth = 3;
  ctx.lineCap = "round";
  const [px0, pz0] = toScreen(502, pier.pos[1]);
  const [px1, pz1] = toScreen(524, pier.pos[1]);
  ctx.beginPath();
  ctx.moveTo(px0, pz0);
  ctx.lineTo(px1, pz1);
  ctx.stroke();
  ctx.lineCap = "butt";

  const salinas = f.salinas;
  ctx.save();
  ctx.strokeStyle = "#d7b47a";
  ctx.setLineDash([3,3]);
  ctx.lineWidth = 1.4;
  ctx.beginPath();
  ctx.moveTo(...toScreen(...salinas.road.at(-1)));
  ctx.lineTo(...toScreen(salinas.ramp[0],salinas.pos[1]));
  ctx.stroke();
  ctx.setLineDash([]);
  for (const [x0,z0,x1,z1] of [salinas.ramp,salinas.head]) {
    const [x,z] = toScreen(x0,(z0+z1)/2);
    const h = Math.max(2,(z1-z0)*scale);
    ctx.fillStyle = "#d7a565";
    ctx.fillRect(x,z-h/2,(x1-x0)*scale,h);
  }
  ctx.restore();

  _drawFrontierSites(ctx,toScreen,f,scale);
  if (!labels) return;
  if (scale >= .035) _coastLabel(ctx,toScreen,_coastText(salinas),...salinas.pos,"#ffdfa6",-12-3*scale);
  for (const [index,island] of f.islands.entries()) {
    if (scale < .092 && index<5) continue;
    const name = _coastText(island);
    const short = name.replace(/^Isla (del |de los |de la )?/, "").replace(/ Isle$/, "");
    const [x,z] = island.label;
    const dy = island.id === "cay" ? 20 : island.id === "alisos" ? 20 : -13;
    if (scale<.56) _coastLabel(ctx,toScreen,scale < .22 ? short : name,x,z,"#c9ead5",dy);
    if (scale >= 1.3) {
      const en = document.documentElement.lang === "en";
      _coastLabel(ctx,toScreen,en ? "Pump" : "Bomba",...island.pump,"#96efff",-10);
      _coastLabel(ctx,toScreen,en ? "Rod" : "Caña",...island.rod,"#a2ffa3",18);
      if (island.lighthouse) _coastLabel(ctx,toScreen,en ? "Lighthouse" : "Faro",...island.lighthouse,"#ffe69b",-12);
    }
  }
  if (detail) {
    if (f.south && f.labels.south_beach) {
      const z = (f.south.bounds[1] + f.south.bounds[3]) * .5;
      _coastLabel(ctx, toScreen, f.labels.south_beach[document.documentElement.lang === "en" ? 1 : 0],
        f.sea[0] + 88, z, "#ebd9b8", 0);
    }
    _coastLabel(ctx, toScreen, _coastText(st), st.pos[0], st.pos[1], "#b7c7ff", -9);
    _coastLabel(ctx, toScreen, _coastText(pier), pier.pos[0], pier.pos[1], "#d7b47a", -9);
    for (const site of f.military_sites) {
      const pair = f.labels[site.id] || [site.id, site.id];
      const label = document.documentElement.lang === "en" ? pair[1] : pair[0];
      const north = site.id === "cay_base";
      _coastLabel(ctx, toScreen, label, site.pos[0], site.pos[1] + (north ? -site.half_z : site.half_z), "#e9a16f", north ? -6 : 13);
    }
  }
}
