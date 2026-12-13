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
  ctx.font = "bold 9px sans-serif";
  ctx.textAlign = "center";
  ctx.lineWidth = 3;
  ctx.strokeStyle = "rgba(3,7,6,0.82)";
  ctx.strokeText(text, sx, sz + dy);
  ctx.fillStyle = color;
  ctx.fillText(text, sx, sz + dy);
  ctx.textAlign = "left";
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
