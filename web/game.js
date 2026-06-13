// GLOW ORBIT — ブラウザ版（Swift/SpriteKit版からの移植）
(() => {
  "use strict";

  const canvas = document.getElementById("game");
  const ctx = canvas.getContext("2d");

  // UI要素
  const ui = {
    header: document.getElementById("header"),
    score: document.getElementById("score"),
    best: document.getElementById("best"),
    combo: document.getElementById("combo"),
    titleCard: document.getElementById("title-card"),
    titleBest: document.getElementById("title-best"),
    overCard: document.getElementById("over-card"),
    overScore: document.getElementById("over-score"),
    overSub: document.getElementById("over-sub"),
    hint: document.getElementById("hint"),
  };

  const TAU = Math.PI * 2;

  // ---- 画面サイズ（高DPI対応） ----
  let W = 0, H = 0, cx = 0, cy = 0, dpr = 1;
  function resize() {
    dpr = Math.min(window.devicePixelRatio || 1, 2);
    W = window.innerWidth;
    H = window.innerHeight;
    canvas.width = Math.floor(W * dpr);
    canvas.height = Math.floor(H * dpr);
    canvas.style.width = W + "px";
    canvas.style.height = H + "px";
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    cx = W / 2;
    cy = H / 2;
    computeLaneRadii();
  }

  // ---- 軌道 ----
  const MAX_LANES = 4;
  const LANE_ADD_TIMES = [25, 65]; // 3本目・4本目が出る時刻（秒）
  let laneCount = 2;
  let laneRadii = [];
  function computeLaneRadii() {
    const outer = Math.min(W, H) * 0.38;
    const inner = outer * 0.5;
    laneRadii = [];
    for (let i = 0; i < laneCount; i++) {
      laneRadii.push(inner + (outer - inner) * i / Math.max(laneCount - 1, 1));
    }
  }

  // ---- 状態 ----
  let phase = "title"; // title | playing | dead
  let elapsed = 0;
  let lastT = 0;
  let nowT = 0;
  let spawnCountdown = 1.2;
  let lastGemTime = -10;
  let deathTime = 0;
  let combo = 1;
  let score = 0;
  let best = parseInt(localStorage.getItem("glowOrbitBest") || "0", 10);

  // プレイヤー
  let angle = Math.PI / 2;
  let lane = 1;
  let laneDir = -1;
  let currentR = 0;

  // 演出
  let shakeAmt = 0;
  let flashAmt = 0;

  // シールド（取ると1回だけトゲを防ぐ）
  let hasShield = false;
  let invuln = 0;       // 防御直後の無敵猶予（秒）
  let shieldSpin = 0;   // オーブを囲む輪の回転

  const items = [];     // {angle, lane, isSpike, bornAt, lifetime, scale, dead, fading}
  const particles = []; // {x, y, vx, vy, life, maxLife, color, size}
  const floaters = [];  // {x, y, text, color, born, dur, dy}
  const ripples = [];   // {x, y, born, dur, color}
  const stars = [];     // 背景の星

  function initStars() {
    stars.length = 0;
    const n = Math.round((W * H) / 9000);
    for (let i = 0; i < n; i++) {
      stars.push({
        x: Math.random() * W,
        y: Math.random() * H,
        r: 0.6 + Math.random() * 1.8,
        base: 0.1 + Math.random() * 0.5,
        amp: 0.2 + Math.random() * 0.4,
        ph: Math.random() * TAU,
        sp: 0.4 + Math.random() * 1.6,
      });
    }
  }

  // ---- 入力 ----
  function onTap() {
    if (phase === "title") {
      startGame();
    } else if (phase === "playing") {
      hop();
    } else if (phase === "dead") {
      if (performance.now() / 1000 - deathTime > 0.7) startGame();
    }
  }
  function hop() {
    let next = lane + laneDir;
    if (next < 0 || next >= laneCount) {
      laneDir *= -1;
      next = lane + laneDir;
    }
    lane = next;
    haptic(8);
    ripples.push({ x: orbitX(angle, currentR), y: orbitY(angle, currentR), born: nowT, dur: 0.35, color: "125,249,255" });
  }

  function startGame() {
    items.length = 0;
    particles.length = 0;
    floaters.length = 0;
    ripples.length = 0;
    elapsed = 0;
    score = 0;
    combo = 1;
    spawnCountdown = 1.0;
    lastGemTime = -10;
    laneCount = 2;
    computeLaneRadii();
    lane = 1;
    laneDir = -1;
    currentR = laneRadii[lane];
    hasShield = false;
    invuln = 0;
    phase = "playing";
    haptic(8);
    syncUI();
  }

  function startDeath() {
    phase = "dead";
    deathTime = performance.now() / 1000;
    let record = false;
    if (score > best) { best = score; record = true; localStorage.setItem("glowOrbitBest", String(best)); }
    haptic([20, 40, 20]);
    burst(orbitX(angle, currentR), orbitY(angle, currentR), "125,249,255", 90, 320, 0.9);
    shakeAmt = 16;
    flashAmt = 0.45;
    ui.overScore.textContent = score;
    if (record) {
      ui.overSub.textContent = "🏆 ベスト記録更新！";
      ui.overSub.classList.add("record");
    } else {
      ui.overSub.textContent = "ベストスコア " + best;
      ui.overSub.classList.remove("record");
    }
    syncUI();
  }

  // ---- 出現 ----
  function trySpawn() {
    const spikeProb = 0.45 + Math.min(0.15, elapsed * 0.002);
    for (let attempt = 0; attempt < 6; attempt++) {
      const candAngle = norm(angle + (0.5 + Math.random() * 1.1) * Math.PI);
      const candLane = (Math.random() * laneCount) | 0;
      // 種別を決める：トゲ / シールド（未所持時のみ稀に） / ジェム
      let kind;
      if (Math.random() < spikeProb) kind = "spike";
      else if (!hasShield && Math.random() < 0.16) kind = "shield";
      else kind = "gem";
      const isSpike = kind === "spike";
      let blocked = false;
      const spikeLanes = new Set(isSpike ? [candLane] : []);
      for (const it of items) {
        if (it.dead) continue;
        const d = angDist(it.angle, candAngle);
        if (it.lane === candLane && d < 0.5) { blocked = true; break; }
        if (isSpike && it.isSpike && d < 0.55) spikeLanes.add(it.lane);
      }
      if (isSpike && spikeLanes.size >= laneCount) blocked = true;
      if (blocked) continue;
      items.push({
        angle: candAngle, lane: candLane, isSpike, kind,
        bornAt: nowT, lifetime: isSpike ? 7.0 : 9.0,
        scale: 0.2, spin: Math.random() * TAU, dead: false, fading: false,
      });
      return;
    }
  }

  function addLane() {
    laneCount++;
    computeLaneRadii();
    ripples.push({ x: cx, y: cy, born: nowT, dur: 0.6, color: "125,249,255", radius: laneRadii[laneRadii.length - 1] });
    haptic(12);
    floaters.push({ x: cx, y: cy - (laneRadii[laneRadii.length - 1] + 46), text: "ORBIT +1!", color: "140,242,255", born: nowT, dur: 1.4, dy: -14, big: true });
  }

  // ---- パーティクル等 ----
  function burst(x, y, color, count, speed, life) {
    for (let i = 0; i < count; i++) {
      const a = Math.random() * TAU;
      const s = speed * (0.4 + Math.random() * 0.6);
      particles.push({ x, y, vx: Math.cos(a) * s, vy: Math.sin(a) * s, life, maxLife: life, color, size: 2 + Math.random() * 3 });
    }
  }

  // ---- メインループ ----
  function frame(t) {
    requestAnimationFrame(frame);
    const cur = t / 1000;
    if (!lastT) lastT = cur;
    let dt = cur - lastT;
    lastT = cur;
    if (dt > 1 / 30) dt = 1 / 30;
    nowT = cur;

    update(dt);
    render();
  }

  function update(dt) {
    if (phase === "title") {
      angle += dt * 0.9;
    } else if (phase === "playing") {
      elapsed += dt;
      const speed = Math.min(3.4, 1.6 + elapsed * 0.03);
      // どの軌道でも見た目の速さ（線速度）を一定にする：角速度を半径で補正
      const refR = laneRadii[laneRadii.length - 1];
      angle += dt * speed * (refR / Math.max(currentR, 1));

      if (laneCount < MAX_LANES && laneCount - 2 < LANE_ADD_TIMES.length && elapsed > LANE_ADD_TIMES[laneCount - 2]) {
        addLane();
      }
      spawnCountdown -= dt;
      if (spawnCountdown <= 0) {
        const lf = laneCount === 2 ? 1.0 : (laneCount === 3 ? 0.85 : 0.7);
        spawnCountdown = Math.max(0.4, (1.2 - elapsed * 0.012) * lf);
        trySpawn();
      }
    }
    if (angle > TAU) angle -= TAU;

    // プレイヤー半径をなめらかに補間
    const targetR = laneRadii[Math.min(lane, laneRadii.length - 1)];
    currentR += (targetR - currentR) * Math.min(1, dt * 14);

    // アイテムの成長・寿命
    for (const it of items) {
      if (it.scale < 1) it.scale = Math.min(1, it.scale + dt * 4);
      it.spin += dt * (it.isSpike ? 1.0 : 0);
      const age = nowT - it.bornAt;
      if (!it.fading && age > it.lifetime) it.fading = true;
      if (it.fading) {
        it.scale -= dt * 2.5;
        if (it.scale <= 0) it.dead = true;
      }
    }

    if (phase === "playing") checkCollisions();

    // パーティクル
    for (const p of particles) {
      p.life -= dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vx *= 0.96; p.vy *= 0.96;
    }
    // 後始末
    for (let i = items.length - 1; i >= 0; i--) if (items[i].dead) items.splice(i, 1);
    for (let i = particles.length - 1; i >= 0; i--) if (particles[i].life <= 0) particles.splice(i, 1);
    for (let i = floaters.length - 1; i >= 0; i--) if (nowT - floaters[i].born > floaters[i].dur) floaters.splice(i, 1);
    for (let i = ripples.length - 1; i >= 0; i--) if (nowT - ripples[i].born > ripples[i].dur) ripples.splice(i, 1);

    if (invuln > 0) invuln = Math.max(0, invuln - dt);
    shieldSpin += dt * 3;
    shakeAmt *= Math.pow(0.0001, dt);
    if (shakeAmt < 0.3) shakeAmt = 0;
    flashAmt = Math.max(0, flashAmt - dt * 1.6);
  }

  function checkCollisions() {
    const px = orbitX(angle, currentR), py = orbitY(angle, currentR);
    for (const it of items) {
      if (it.dead || it.fading) continue;
      const age = nowT - it.bornAt;
      if (age < 0.25) continue;
      const r = laneRadii[Math.min(it.lane, laneRadii.length - 1)];
      const dx = orbitX(it.angle, r) - px;
      const dy = orbitY(it.angle, r) - py;
      const dist = Math.hypot(dx, dy);
      if (it.isSpike) {
        if (dist < 20) {
          if (hasShield || invuln > 0) { blockSpike(it); }
          else { startDeath(); return; }
        }
      } else if (it.kind === "shield") {
        if (dist < 26) collectShield(it);
      } else if (dist < 26) {
        collectGem(it);
      }
    }
  }

  function collectShield(it) {
    it.dead = true;
    const r = laneRadii[Math.min(it.lane, laneRadii.length - 1)];
    const x = orbitX(it.angle, r), y = orbitY(it.angle, r);
    hasShield = true;
    haptic(15);
    burst(x, y, "199,123,255", 26, 150, 0.55);
    floaters.push({ x, y, text: "SHIELD!", color: "210,170,255", born: nowT, dur: 0.8, dy: -34 });
    syncUI();
  }

  function blockSpike(it) {
    it.dead = true;
    const r = laneRadii[Math.min(it.lane, laneRadii.length - 1)];
    const x = orbitX(it.angle, r), y = orbitY(it.angle, r);
    hasShield = false;
    invuln = 0.6; // 連続死を防ぐ短い猶予
    haptic([10, 30]);
    burst(x, y, "199,123,255", 44, 220, 0.6);
    shakeAmt = 9;
    floaters.push({ x: orbitX(angle, currentR), y: orbitY(angle, currentR), text: "BLOCK!", color: "210,170,255", born: nowT, dur: 0.7, dy: -30, big: true });
    syncUI();
  }

  function collectGem(it) {
    it.dead = true;
    const r = laneRadii[Math.min(it.lane, laneRadii.length - 1)];
    const gx = orbitX(it.angle, r), gy = orbitY(it.angle, r);
    if (nowT - lastGemTime < 2.6) combo = Math.min(combo + 1, 99); else combo = 1;
    lastGemTime = nowT;
    const points = 10 * combo;
    score += points;
    haptic(12);
    burst(gx, gy, "255,217,90", 26, 150, 0.5);
    floaters.push({ x: gx, y: gy, text: combo > 1 ? `+${points} ×${combo}` : `+${points}`, color: "255,224,140", born: nowT, dur: 0.7, dy: -36 });
    syncUI();
  }

  // ---- 描画 ----
  function render() {
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    // 背景
    const bg = ctx.createRadialGradient(cx, cy * 0.85, 0, cx, cy, Math.max(W, H) * 0.75);
    bg.addColorStop(0, "#231048");
    bg.addColorStop(0.55, "#140730");
    bg.addColorStop(1, "#070216");
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, W, H);

    // 星
    for (const s of stars) {
      const a = s.base + s.amp * (0.5 + 0.5 * Math.sin(nowT * s.sp + s.ph));
      ctx.globalAlpha = a;
      ctx.fillStyle = "#fff";
      ctx.beginPath(); ctx.arc(s.x, s.y, s.r, 0, TAU); ctx.fill();
    }
    ctx.globalAlpha = 1;

    // 画面シェイク
    ctx.save();
    if (shakeAmt > 0) ctx.translate((Math.random() * 2 - 1) * shakeAmt, (Math.random() * 2 - 1) * shakeAmt);

    ctx.globalCompositeOperation = "lighter";

    // 軌道リング
    for (let i = 0; i < laneRadii.length; i++) {
      ctx.beginPath();
      ctx.arc(cx, cy, laneRadii[i], 0, TAU);
      ctx.strokeStyle = i === laneRadii.length - 1 ? "rgba(150,200,255,0.25)" : "rgba(255,255,255,0.14)";
      ctx.lineWidth = 1.5;
      ctx.stroke();
    }

    // 中央の恒星
    drawGlow(cx, cy, 75, "255,191,71", 0.9);
    drawGlow(cx, cy, 26, "255,255,255", 1);

    // 軌道拡張の波紋
    for (const rp of ripples) {
      const k = (nowT - rp.born) / rp.dur;
      ctx.globalAlpha = (1 - k) * 0.9;
      ctx.beginPath();
      const rr = (rp.radius || 14) * (1 + k * (rp.radius ? 0.12 : 1.6));
      ctx.arc(rp.x, rp.y, rr, 0, TAU);
      ctx.strokeStyle = `rgba(${rp.color},1)`;
      ctx.lineWidth = rp.radius ? 3 : 2;
      ctx.stroke();
    }
    ctx.globalAlpha = 1;

    // アイテム
    for (const it of items) {
      const r = laneRadii[Math.min(it.lane, laneRadii.length - 1)];
      const x = orbitX(it.angle, r), y = orbitY(it.angle, r);
      if (it.isSpike) {
        drawGlow(x, y, 22 * it.scale, "255,38,89", 0.55);
        drawSpike(x, y, 14 * it.scale, it.spin);
      } else if (it.kind === "shield") {
        drawGlow(x, y, 22 * it.scale, "199,123,255", 0.6);
        ctx.lineWidth = 2.5;
        ctx.strokeStyle = "rgba(222,184,255,0.95)";
        ctx.beginPath(); ctx.arc(x, y, 11 * it.scale, 0, TAU); ctx.stroke();
        drawGlow(x, y, 4 * it.scale, "255,255,255", 1);
      } else {
        drawGlow(x, y, 19 * it.scale, "255,210,74", 1);
        drawGlow(x, y, 6 * it.scale, "255,255,255", 1);
      }
    }

    // プレイヤー
    if (phase !== "dead") {
      const px = orbitX(angle, currentR), py = orbitY(angle, currentR);
      // トレイル
      for (let i = 1; i <= 10; i++) {
        const a = angle - i * 0.06;
        ctx.globalAlpha = (1 - i / 10) * 0.4;
        const mix = i / 10;
        const cr = Math.round(125 + (197 - 125) * mix);
        const cg = Math.round(249 + (123 - 249) * mix);
        const cb = 255;
        drawGlow(orbitX(a, currentR), orbitY(a, currentR), 10, `${cr},${cg},${cb}`, 1);
      }
      ctx.globalAlpha = 1;
      drawGlow(px, py, 32, "60,242,255", 1);
      drawGlow(px, py, 11, "255,255,255", 1);

      // シールド所持中：オーブを囲む回転リング＋光点
      if (hasShield || invuln > 0) {
        const pulse = 0.55 + 0.25 * Math.sin(nowT * 6);
        ctx.lineWidth = 3;
        ctx.strokeStyle = `rgba(199,123,255,${pulse})`;
        ctx.beginPath(); ctx.arc(px, py, 25, 0, TAU); ctx.stroke();
        for (let i = 0; i < 3; i++) {
          const a = shieldSpin + i * (TAU / 3);
          drawGlow(px + Math.cos(a) * 25, py + Math.sin(a) * 25, 7, "222,184,255", 1);
        }
      }

      // 次のジャンプ方向の矢印
      if (phase === "playing" && laneCount >= 3) {
        const off = 30 * laneDir;
        const ax = cx + Math.cos(angle) * (currentR + off);
        const ay = cy + Math.sin(angle) * (currentR + off);
        const dir = laneDir === 1 ? angle : angle + Math.PI;
        ctx.save();
        ctx.globalCompositeOperation = "lighter";
        ctx.translate(ax, ay); ctx.rotate(dir);
        ctx.beginPath(); ctx.moveTo(10, 0); ctx.lineTo(-4, 6); ctx.lineTo(-4, -6); ctx.closePath();
        ctx.fillStyle = "rgba(150,250,255,0.85)";
        ctx.fill();
        ctx.restore();
      }
    }

    // パーティクル
    for (const p of particles) {
      const a = Math.max(0, p.life / p.maxLife);
      ctx.globalAlpha = a * 0.9;
      drawGlow(p.x, p.y, p.size * (0.5 + a), p.color, 1);
    }
    ctx.globalAlpha = 1;

    ctx.globalCompositeOperation = "source-over";

    // フローティングテキスト
    for (const f of floaters) {
      const k = (nowT - f.born) / f.dur;
      ctx.globalAlpha = Math.max(0, 1 - k);
      ctx.fillStyle = `rgb(${f.color})`;
      ctx.font = `${f.big ? 700 : 700} ${f.big ? 26 : 17}px -apple-system, "Helvetica Neue", sans-serif`;
      ctx.textAlign = "center";
      ctx.fillText(f.text, f.x, f.y + f.dy * k);
    }
    ctx.globalAlpha = 1;

    ctx.restore();

    // 白フラッシュ
    if (flashAmt > 0) {
      ctx.fillStyle = `rgba(255,255,255,${flashAmt})`;
      ctx.fillRect(0, 0, W, H);
    }
  }

  // 放射状グローを描く
  function drawGlow(x, y, radius, rgb, alpha) {
    const g = ctx.createRadialGradient(x, y, 0, x, y, radius);
    g.addColorStop(0, `rgba(${rgb},${alpha})`);
    g.addColorStop(0.25, `rgba(${rgb},${alpha * 0.55})`);
    g.addColorStop(1, `rgba(${rgb},0)`);
    ctx.fillStyle = g;
    ctx.beginPath(); ctx.arc(x, y, radius, 0, TAU); ctx.fill();
  }

  function drawSpike(x, y, r, spin) {
    const inner = r * 0.4;
    ctx.save();
    ctx.translate(x, y); ctx.rotate(spin);
    ctx.beginPath();
    const pts = 8;
    for (let i = 0; i < pts * 2; i++) {
      const rad = i % 2 === 0 ? r : inner;
      const a = i / (pts * 2) * TAU - Math.PI / 2;
      const px = Math.cos(a) * rad, py = Math.sin(a) * rad;
      i === 0 ? ctx.moveTo(px, py) : ctx.lineTo(px, py);
    }
    ctx.closePath();
    ctx.fillStyle = "#0a0205";
    ctx.fill();
    ctx.strokeStyle = "rgba(255,64,115,1)";
    ctx.lineWidth = 1.5;
    ctx.stroke();
    ctx.restore();
  }

  // ---- ヘルパー ----
  function orbitX(a, r) { return cx + Math.cos(a) * r; }
  function orbitY(a, r) { return cy + Math.sin(a) * r; }
  function norm(a) { a %= TAU; if (a < 0) a += TAU; return a; }
  function angDist(a, b) { let d = (a - b) % TAU; if (d > Math.PI) d -= TAU; if (d < -Math.PI) d += TAU; return Math.abs(d); }
  function haptic(p) { if (navigator.vibrate) navigator.vibrate(p); }

  // ---- UI同期 ----
  function syncUI() {
    ui.score.textContent = score;
    ui.best.textContent = "BEST " + best;
    if (combo > 1) { ui.combo.textContent = `×${combo} COMBO`; ui.combo.classList.add("show"); }
    else ui.combo.classList.remove("show");

    if (phase === "title") {
      ui.header.classList.remove("show");
      ui.titleCard.classList.remove("hidden");
      ui.overCard.classList.add("hidden");
      ui.hint.textContent = "画面をタップしてスタート";
      ui.hint.classList.remove("hidden");
      if (best > 0) { ui.titleBest.textContent = "ベストスコア " + best; ui.titleBest.classList.remove("hidden"); }
      else ui.titleBest.classList.add("hidden");
    } else if (phase === "playing") {
      ui.header.classList.add("show");
      ui.titleCard.classList.add("hidden");
      ui.overCard.classList.add("hidden");
      ui.hint.classList.add("hidden");
    } else {
      ui.header.classList.add("show");
      ui.titleCard.classList.add("hidden");
      ui.overCard.classList.remove("hidden");
      ui.hint.textContent = "タップでリトライ";
      ui.hint.classList.remove("hidden");
    }
  }

  // ---- 起動 ----
  window.addEventListener("resize", () => { resize(); initStars(); });
  canvas.addEventListener("pointerdown", (e) => { e.preventDefault(); onTap(); });
  resize();
  initStars();
  syncUI();
  requestAnimationFrame(frame);
})();
