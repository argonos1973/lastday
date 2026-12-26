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
  ctx.font = "bold 9px sans-serif";
  const pad = ctx.measureText(text).width/2 + 3;
  const tx = Math.max(pad, Math.min(ctx.canvas.width-pad, sx));
  ctx.textAlign = "center";
  ctx.lineWidth = 3;
  ctx.strokeStyle = "rgba(3,7,6,0.82)";
  ctx.strokeText(text, tx, sz + dy);
  ctx.fillStyle = color;
  ctx.fillText(text, tx, sz + dy);
  ctx.restore();
}

// Frame the survey even when no bot has discovered any of its destinations.
function coastMapRegion(name) {
  const {west, north, south, sea, pier} = window.COAST_MAP_FEATURES || {};
  switch (name) {
    case "norte": return north && [[north.bounds[0],north.bounds[1]],[north.bounds[2],north.bounds[3]],...north.trail,...(north.coast_trails||[]).flat(),...north.lake,north.refuge,north.landing];
    case "valdebruma": return west && [...west.road, ...west.trail, ...west.reservoir.flat(), ...west.summitRoad];
    case "embalse": return west && [[west.village[0]-170, west.dam[1]-200], [west.hall[0]+170, west.landing[1]+60]];
    case "cascadas": return west && [...west.streams.flat(), west.mill, west.ford];
    case "sur": return south && [...south.road, [0, south.bounds[3]]];
    case "costa": return south && [...south.road, pier.pos, [sea[0] + 100, sea[3]]];
  }
}

function followMapLink() {
  const target = [...document.querySelectorAll(".map-btn[data-region]")].find(b => "#" + b.dataset.region === location.hash);
  if (!target) return;
  const card = document.getElementById("mapCard");
  openChats.add(card.id);
  card.open = true;
  target.click();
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
  if (toScreen(w.road[0][0], 0)[0] > 0) {
    const bands = ["#1d382a", "#2a4633", "#405339", "#646342"];
    ctx.lineWidth = .7;
    ctx.strokeStyle = "rgba(167,190,134,.17)";
    w.ridges.forEach((rings, i) => {
      ctx.fillStyle = bands[i];
      for (const ring of rings) {
        // Round the corners of the coarser relief grid, never the shoreline.
        let [x,z] = toScreen(...ring[ring.length-1]);
        ctx.beginPath();
        for (const point of ring) {
          const [nx,nz] = toScreen(...point);
          if (x === x0 || z === z0 || z === z1) ctx.lineTo(x,z);
          ctx.quadraticCurveTo(x,z,(x+nx)/2,(z+nz)/2);
          x = nx;
          z = nz;
        }
        ctx.closePath();
        ctx.fill();
        ctx.stroke();
      }
    });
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
  if (scale < .32) {
    const [tx,ty] = toScreen((damX + w.mill[0])/2,-380);
    ctx.font = "bold 12px sans-serif";
    ctx.fillStyle = "#acc7a3";
    ctx.fillText("VALDEBRUMA",tx,ty-(compact ? 37 : 0));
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

let _northReliefBitmap = null;
function _northReliefCanvas(n) {
  const r = n.relief;
  if (!r || !r.heights?.length) return null;
  if (_northReliefBitmap) return _northReliefBitmap;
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
      const shade = Math.max(.58, Math.min(1.34, 1 + ((east-west)+(south-north))*.035));
      let color = _northElevationColor(h);
      const cover = r.forest?.[z]?.[x] || 0;
      if (cover) color = _northMix(color,[13,45,28],Math.min(.62,cover/14));
      const o = (z*cols+x)*4;
      img.data[o] = Math.max(0,Math.min(255,color[0]*shade));
      img.data[o+1] = Math.max(0,Math.min(255,color[1]*shade));
      img.data[o+2] = Math.max(0,Math.min(255,color[2]*shade));
      img.data[o+3] = 255;
    }
  }
  ctx.putImageData(img,0,0);
  _northReliefBitmap = canvas;
  return canvas;
}

function _drawNorthTerrain(ctx, toScreen, n) {
  const [x0, z0] = toScreen(n.bounds[0], n.bounds[1]);
  const [x1, z1] = toScreen(n.bounds[2], n.bounds[3]);
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  ctx.fillStyle = "#142a21";
  ctx.fillRect(x0, z0, x1 - x0, z1 - z0);
  const relief = _northReliefCanvas(n);
  if (relief) {
    ctx.imageSmoothingEnabled = true;
    ctx.drawImage(relief,x0,z0,x1-x0,z1-z0);
  }
  ctx.beginPath();
  ctx.rect(x0, z0, x1 - x0, z1 - z0);
  ctx.clip();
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

function _drawNorthRoutes(ctx, toScreen, n, scale) {
  const [x0, z0] = toScreen(n.bounds[0], n.bounds[1]);
  const [x1, z1] = toScreen(n.bounds[2], n.bounds[3]);
  if (x1 < 0 || x0 > ctx.canvas.width || z1 < 0 || z0 > ctx.canvas.height) return;
  ctx.save();
  ctx.lineCap = ctx.lineJoin = "round";
  const r = n.relief;
  if (r && scale >= .16) {
    const radius = Math.max(1.2,r.step*scale*.42);
    for (let z = 0; z < r.forest.length; ++z) {
      const wz = r.origin[1]+z*r.step;
      if (wz < -640) continue;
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
  if (n.river && n.river.length > 1) {
    ctx.beginPath();
    for (const [x,z] of n.river) ctx.lineTo(...toScreen(x,z));
    ctx.lineWidth = Math.max(2.4,6*scale);
    ctx.strokeStyle = "rgba(8,42,54,.78)";
    ctx.stroke();
    ctx.lineWidth = Math.max(1.1,2.6*scale);
    ctx.strokeStyle = "#58bdd2";
    ctx.stroke();
  }
  _coastPath(ctx, toScreen, n.lake);
  ctx.fillStyle = "#1f7187";
  ctx.strokeStyle = "#72c9d8";
  ctx.lineWidth = Math.max(1.2,1.8*scale);
  ctx.fill();
  ctx.stroke();
  if (scale >= .16) {
    for (const [cx,cz] of [n.refuge,n.landing]) {
      const [mx,mz] = toScreen(cx,cz);
      ctx.beginPath();
      ctx.arc(mx,mz,28*scale,0,Math.PI*2);
      ctx.fillStyle = "rgba(105,122,69,.24)";
      ctx.fill();
    }
  }
  const trailLines = [n.trail, ...(n.coast_trails || [])];
  for (const line of trailLines) {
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
    ctx.strokeStyle = "#efce90";
    ctx.stroke();
  }
  if (scale >= .16) {
    const [rx,rz] = toScreen(...n.refuge);
    ctx.fillStyle = "#d7ad71";
    ctx.fillRect(rx-3,rz-3,6,6);
    ctx.strokeStyle = "rgba(24,19,12,.8)";
    ctx.lineWidth = 1;
    ctx.strokeRect(rx-3,rz-3,6,6);
    const [lx,lz] = toScreen(...n.landing);
    ctx.beginPath();
    ctx.arc(lx,lz,5,0,Math.PI*2);
    ctx.fillStyle = "#162628";
    ctx.fill();
    ctx.strokeStyle = "#acd8df";
    ctx.stroke();
    ctx.font = "bold 8px sans-serif";
    ctx.textAlign = "center";
    ctx.fillStyle = "#c8edf2";
    ctx.fillText("H",lx,lz+3);
  }
  ctx.restore();
}

function drawNorthLandmarks(ctx, toScreen) {
  const n = window.COAST_MAP_FEATURES?.north;
  if (!n) return;
  const scale = toScreen(1,0)[0] - toScreen(0,0)[0];
  const en = document.documentElement.lang === "en";
  if (scale < .32) {
    _coastLabel(ctx, toScreen, en ? "NORTH VALLEY" : "VALLE DEL NORTE", n.label[0], n.label[1], "#c9ead5", 0);
  }
  if (scale >= .16) {
    _coastLabel(ctx, toScreen, en ? "Refuge" : "Refugio", n.refuge[0], n.refuge[1], "#efce90", -8);
    _coastLabel(ctx, toScreen, en ? "Lake" : "Lago", -552, -1135, "#95e1f0", 0);
    _coastLabel(ctx, toScreen, en ? "Cima pass" : "Paso de Cima", -116, -642, "#efce90", 16);
    _coastLabel(ctx, toScreen, en ? "Green collado" : "Collado verde", 500, -1200, "#c9ead5", -12);
    _coastLabel(ctx, toScreen, en ? "North beach" : "Playa norte", 532, -680, "#efce90", 18);
  }
}

function _drawSouthValley(ctx, toScreen, halfSpan, south) {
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
      _coastLabel(ctx, toScreen, _coastText(farm), cx, cz, "#ebd9b8", -10);
    }
  }
  _coastLabel(ctx, toScreen, _coastText(south), (west + east) / 2, end, "#c8e4ae", halfSpan <= 620 ? -12 : 13);
  ctx.restore();
}

function drawCoastMapLayer(ctx, toScreen, halfSpan) {
  const f = window.COAST_MAP_FEATURES;
  if (!f) return;
  const scale = toScreen(1,0)[0] - toScreen(0,0)[0];
  if (f.west) _drawWestTerrain(ctx,toScreen,f);
  if (f.north) _drawNorthTerrain(ctx,toScreen,f.north);
  if (f.south) _drawSouthValley(ctx, toScreen, halfSpan, f.south);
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
  for (const waveZ of [-350, -60, 430, 625, 815, 1045]) {
    if (waveZ + 8 > seaBottom) break;
    ctx.beginPath();
    for (let x = f.sea[0] + 20; x <= seaEast; x += 25) {
      const z = waveZ + Math.sin(x / 47 + waveZ) * 8;
      const [wx, wz] = toScreen(x, z);
      if (x === f.sea[0] + 20) ctx.moveTo(wx, wz);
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

  if (f.west) _drawWestRoutes(ctx,toScreen,f.west,scale);
  if (f.north) _drawNorthRoutes(ctx,toScreen,f.north,scale);
  for (const island of f.islands) {
    _coastPath(ctx, toScreen, island.points);
    ctx.fillStyle = "rgba(38,83,49,0.88)";
    ctx.fill();
    ctx.strokeStyle = "rgba(205,176,105,0.8)";
    // At world scale a thick sand outline can obscure the entire island.
    ctx.lineWidth = detail ? 2.2 : 0.8;
    ctx.lineJoin = "round";
    ctx.stroke();
  }

  for (const site of f.military_sites) {
    _coastRect(ctx, toScreen, site.pos[0], site.pos[1], site.half_x, site.half_z);
    ctx.fillStyle = "rgba(217,107,39,0.12)";
    ctx.fill();
    ctx.strokeStyle = "rgba(217,107,39,0.72)";
    ctx.lineWidth = 1.4;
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

  for (const island of f.islands) {
    if (scale < .092) continue;
    const xOffset = island.id === "cay" ? (detail ? 20 : 100) : (island.id === "north" ? 24 : 30);
    const yOffset = island.id === "cay" ? 19 : -13;
    _coastLabel(ctx, toScreen, _coastText(island), island.label[0] + xOffset, island.label[1], "#c9ead5", yOffset);
  }
  if (detail) {
    if (f.south && f.labels.south_beach) {
      const z = (f.south.bounds[1] + seaBottom) * .5;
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
