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

function drawCoastMapLayer(ctx, toScreen, halfSpan) {
  const f = window.COAST_MAP_FEATURES;
  if (!f) return;
  const detail = halfSpan <= 620;
  const seaTop = f.sea[1], seaBottom = f.sea[3], seaEast = f.sea[2];
  const shore = f.shore && f.shore.length > 1
    ? f.shore
    : [[f.shore_x, seaTop], [f.shore_x, seaBottom]];
  // Sea polygon: the wavy waterline on the west, the map edge on the east.
  ctx.beginPath();
  shore.forEach((p, i) => {
    const [sx, sz] = toScreen(Math.max(p[0], f.sea[0]), p[1]);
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
  for (const waveZ of [430, 625, 815, -350, -60]) {
    ctx.beginPath();
    for (let x = f.sea[0] + 20; x <= seaEast; x += 25) {
      const z = waveZ + Math.sin(x / 47 + waveZ) * 8;
      const [wx, wz] = toScreen(x, z);
      if (x === f.sea[0] + 20) ctx.moveTo(wx, wz);
      else ctx.lineTo(wx, wz);
    }
    ctx.stroke();
  }

  // Beach band: ~11 m of sand on the dry side of the same waterline.
  ctx.beginPath();
  shore.forEach((p, i) => {
    const [sx, sz] = toScreen(p[0] - 11, p[1]);
    if (i === 0) ctx.moveTo(sx, sz);
    else ctx.lineTo(sx, sz);
  });
  for (let i = shore.length - 1; i >= 0; i--) {
    const [sx, sz] = toScreen(shore[i][0], shore[i][1]);
    ctx.lineTo(sx, sz);
  }
  ctx.closePath();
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
    ctx.lineWidth = 2.2;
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
