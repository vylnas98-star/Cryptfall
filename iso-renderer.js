/**
 * Cryptfall — 2:1 Isometric HTML5 Canvas Renderer & Stand-In Sprite Loader
 * Pure vanilla JS. Reads sprite manifest from ./data/sprites.json.
 * Any non-empty `image` path in sprites.json automatically swaps in a real PNG;
 * empty `image` fields render crisp procedural 2.5D stand-in sprites with zero 404s.
 */

window.IsoRenderer = (function createIsoRenderer() {
  let canvas = null;
  let ctx = null;
  let manifest = null;
  const imageCache = new Map();

  let tileW = 64;
  let tileH = 32;
  let wallH = 26;

  // Camera state (world space centered at screen center)
  const camera = {
    x: 0,
    y: 0,
    targetX: 0,
    targetY: 0,
    zoom: 1,
    initialized: false
  };

  // Canvas floating combat popups & transient unit animations
  const floaters = [];
  const unitAnims = new Map(); // uid -> { hitUntil, lungeUntil, lungeDx, lungeDy }
  let hoveredTile = null;
  let animFrameId = null;
  let stateProvider = null;

  function init(canvasEl, getStateFn) {
    canvas = canvasEl;
    ctx = canvas.getContext("2d");
    stateProvider = getStateFn;
    resize();
    window.addEventListener("resize", resize);
    startLoop();
  }

  function loadManifest(spriteManifest) {
    manifest = spriteManifest || {};
    tileW = Number(manifest.tile_width) || 64;
    tileH = Number(manifest.tile_height) || 32;
    wallH = Number(manifest.wall_height) || 26;

    // Only attempt to load images when a non-empty image URL is actually provided
    const loadGroup = (group) => {
      if (!group) return;
      Object.entries(group).forEach(([id, entry]) => {
        if (entry && typeof entry.image === "string" && entry.image.trim().length > 0) {
          const img = new Image();
          img.src = entry.image.trim();
          imageCache.set(id, img);
        }
      });
    };
    loadGroup(manifest.tiles);
    loadGroup(manifest.units);
  }

  function resize() {
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const width = Math.max(300, Math.floor(rect.width));
    const height = Math.max(260, Math.floor(rect.height));
    canvas.width = Math.floor(width * dpr);
    canvas.height = Math.floor(height * dpr);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    camera.zoom = width < 540 ? 0.82 : width < 820 ? 0.92 : 1.0;
  }

  function gridToWorld(gx, gy) {
    return {
      x: (gx - gy) * (tileW / 2),
      y: (gx + gy) * (tileH / 2)
    };
  }

  function worldToScreen(wx, wy) {
    const cssW = canvas.clientWidth || 800;
    const cssH = canvas.clientHeight || 420;
    return {
      x: (wx - camera.x) * camera.zoom + cssW / 2,
      y: (wy - camera.y) * camera.zoom + cssH / 2
    };
  }

  function gridToScreen(gx, gy) {
    const w = gridToWorld(gx, gy);
    return worldToScreen(w.x, w.y);
  }

  function screenToGrid(sx, sy) {
    if (!canvas) return null;
    const cssW = canvas.clientWidth || 800;
    const cssH = canvas.clientHeight || 420;
    const wx = (sx - cssW / 2) / camera.zoom + camera.x;
    const wy = (sy - cssH / 2) / camera.zoom + camera.y;

    const halfW = tileW / 2;
    const halfH = tileH / 2;
    const gx = Math.floor((wx / halfW + wy / halfH) / 2);
    const gy = Math.floor((wy / halfH - wx / halfW) / 2);
    return { x: gx, y: gy };
  }

  function focusOnTile(gx, gy, instant = false) {
    const w = gridToWorld(gx, gy);
    camera.targetX = w.x;
    camera.targetY = w.y + tileH * 0.35;
    if (instant || !camera.initialized) {
      camera.x = camera.targetX;
      camera.y = camera.targetY;
      camera.initialized = true;
    }
  }

  function setHoveredTile(tile) {
    hoveredTile = tile;
  }

  function getHoveredTile() {
    return hoveredTile;
  }

  function spawnFloater(gx, gy, text, color = "#f3d9a4") {
    floaters.push({
      gx,
      gy,
      text,
      color,
      bornAt: performance.now(),
      duration: 1050
    });
  }

  function triggerHit(uid) {
    const prev = unitAnims.get(uid) || {};
    unitAnims.set(uid, { ...prev, hitUntil: performance.now() + 340 });
  }

  function triggerLunge(uid, fromX, fromY, toX, toY) {
    const prev = unitAnims.get(uid) || {};
    const a = gridToWorld(fromX, fromY);
    const b = gridToWorld(toX, toY);
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const mag = Math.hypot(dx, dy) || 1;
    unitAnims.set(uid, {
      ...prev,
      lungeStart: performance.now(),
      lungeUntil: performance.now() + 260,
      lungeDx: (dx / mag) * 14,
      lungeDy: (dy / mag) * 10
    });
  }

  /* ==========================================================================
     PROCEDURAL ISOMETRIC PRIMITIVES
     ========================================================================== */

  function drawDiamond(cx, cy, w, h, fill, stroke = null, lineWidth = 1) {
    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(cx + w / 2, cy + h / 2);
    ctx.lineTo(cx, cy + h);
    ctx.lineTo(cx - w / 2, cy + h / 2);
    ctx.closePath();
    if (fill) {
      ctx.fillStyle = fill;
      ctx.fill();
    }
    if (stroke) {
      ctx.strokeStyle = stroke;
      ctx.lineWidth = lineWidth;
      ctx.stroke();
    }
  }

  function drawIsoWall(cx, cy, w, h, extrudeH, palette, dimAlpha = 1) {
    ctx.save();
    ctx.globalAlpha = dimAlpha;

    const topY = cy - extrudeH;

    // Left vertical face
    ctx.beginPath();
    ctx.moveTo(cx - w / 2, topY + h / 2);
    ctx.lineTo(cx, topY + h);
    ctx.lineTo(cx, cy + h);
    ctx.lineTo(cx - w / 2, cy + h / 2);
    ctx.closePath();
    ctx.fillStyle = palette.left || "#1d222e";
    ctx.fill();

    // Right vertical face
    ctx.beginPath();
    ctx.moveTo(cx + w / 2, topY + h / 2);
    ctx.lineTo(cx, topY + h);
    ctx.lineTo(cx, cy + h);
    ctx.lineTo(cx + w / 2, cy + h / 2);
    ctx.closePath();
    ctx.fillStyle = palette.right || "#151923";
    ctx.fill();

    // Top bevel diamond
    drawDiamond(cx, topY, w, h, palette.top || "#2f3545", palette.stroke || "#3f4659", 1);

    // Subtle stone masonry seam
    ctx.strokeStyle = "rgba(0,0,0,0.28)";
    ctx.lineWidth = 1;
    ctx.beginPath();
    ctx.moveTo(cx, topY + h);
    ctx.lineTo(cx, cy + h);
    ctx.stroke();

    ctx.restore();
  }

  function drawInteractable(cx, cy, item, now, bossCleared) {
    const centerY = cy + tileH * 0.5;
    const pulse = 0.5 + 0.5 * Math.sin(now / 360);

    if (item.kind === "stairs") {
      // Descending stone steps
      for (let step = 0; step < 3; step += 1) {
        const inset = step * 5;
        drawDiamond(
          cx,
          cy + 4 + step * 3,
          tileW - 14 - inset * 1.6,
          tileH - 8 - inset * 0.8,
          bossCleared ? "rgba(214, 162, 74, 0.28)" : "rgba(180, 68, 56, 0.2)",
          bossCleared ? "#e2b254" : "#8b3b34",
          1.2
        );
      }
      ctx.fillStyle = bossCleared ? "#f6d88b" : "#c77d76";
      ctx.font = "700 9px 'JetBrains Mono', monospace";
      ctx.textAlign = "center";
      ctx.fillText(bossCleared ? "FLOOR 2 ▼" : "LOCKED", cx, cy + tileH * 0.55);
      return;
    }

    if (item.kind === "sponsor_box") {
      const opened = Boolean(item.used);
      // Shadow
      ctx.fillStyle = "rgba(0,0,0,0.45)";
      ctx.beginPath();
      ctx.ellipse(cx, centerY + 3, 13, 6.5, 0, 0, Math.PI * 2);
      ctx.fill();

      const boxH = opened ? 7 : 13;
      const topY = centerY - boxH;
      // Box body
      ctx.fillStyle = opened ? "#3c3934" : "#8f6927";
      ctx.fillRect(cx - 11, topY, 22, boxH);
      ctx.fillStyle = opened ? "#4e4a44" : "#d6a24a";
      ctx.fillRect(cx - 12, topY - 3, 24, 5);
      ctx.strokeStyle = opened ? "#6b655c" : "#f7de9c";
      ctx.lineWidth = 1.2;
      ctx.strokeRect(cx - 11, topY, 22, boxH);

      if (!opened) {
        ctx.fillStyle = `rgba(246, 198, 96, ${0.4 + pulse * 0.5})`;
        ctx.beginPath();
        ctx.arc(cx, topY - 8 - pulse * 2, 3, 0, Math.PI * 2);
        ctx.fill();
      }
      return;
    }

    if (item.kind === "campfire") {
      const used = Boolean(item.used);
      // Stone ring
      ctx.fillStyle = "#2b2a2c";
      ctx.beginPath();
      ctx.ellipse(cx, centerY + 2, 14, 7, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.strokeStyle = "#524d47";
      ctx.lineWidth = 1.2;
      ctx.stroke();

      if (!used) {
        // Warm glow halo
        const grad = ctx.createRadialGradient(cx, centerY - 2, 2, cx, centerY - 2, 24 + pulse * 4);
        grad.addColorStop(0, "rgba(242, 132, 58, 0.52)");
        grad.addColorStop(1, "rgba(242, 132, 58, 0)");
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.arc(cx, centerY - 2, 26, 0, Math.PI * 2);
        ctx.fill();

        // Flame cone
        ctx.fillStyle = "#e57642";
        ctx.beginPath();
        ctx.moveTo(cx, centerY - 17 - pulse * 3);
        ctx.quadraticCurveTo(cx + 8, centerY - 5, cx + 6, centerY + 2);
        ctx.lineTo(cx - 6, centerY + 2);
        ctx.quadraticCurveTo(cx - 8, centerY - 5, cx, centerY - 17 - pulse * 3);
        ctx.fill();

        ctx.fillStyle = "#f6d88b";
        ctx.beginPath();
        ctx.moveTo(cx, centerY - 10 - pulse * 2);
        ctx.lineTo(cx + 3, centerY + 1);
        ctx.lineTo(cx - 3, centerY + 1);
        ctx.closePath();
        ctx.fill();
      } else {
        ctx.fillStyle = "#5a544f";
        ctx.beginPath();
        ctx.ellipse(cx, centerY, 7, 3.5, 0, 0, Math.PI * 2);
        ctx.fill();
      }
      return;
    }

    if (item.kind === "prop") {
      const inspected = Boolean(item.used);
      ctx.fillStyle = "rgba(0,0,0,0.4)";
      ctx.beginPath();
      ctx.ellipse(cx, centerY + 3, 9, 4.5, 0, 0, Math.PI * 2);
      ctx.fill();

      // Stand-in signpost / kiosk pillar
      ctx.fillStyle = inspected ? "#434c54" : "#567a74";
      ctx.fillRect(cx - 3, centerY - 13, 6, 15);
      ctx.fillStyle = inspected ? "#5b656e" : "#7eb2a8";
      ctx.fillRect(cx - 8, centerY - 19, 16, 8);
      ctx.strokeStyle = "#12161f";
      ctx.lineWidth = 1;
      ctx.strokeRect(cx - 8, centerY - 19, 16, 8);

      if (!inspected) {
        ctx.fillStyle = `rgba(148, 218, 204, ${0.45 + pulse * 0.5})`;
        ctx.font = "700 10px 'JetBrains Mono', monospace";
        ctx.textAlign = "center";
        ctx.fillText("!", cx, centerY - 22 - pulse * 1.5);
      }
    }
  }

  function drawUnitToken(cx, cy, unit, renderState, now) {
    const spriteKey = unit.spriteId || unit.evolutionId || unit.classId || unit.enemyId || unit.unitId || "man_at_arms";
    const meta = (manifest?.units && manifest.units[spriteKey]) || {
      shape: "shield",
      primary: "#d6a24a",
      secondary: "#755220",
      badge: "?"
    };

    const anim = unitAnims.get(unit.uid);
    let offsetX = 0;
    let offsetY = 0;
    let isHit = false;
    if (anim) {
      if (anim.hitUntil && now < anim.hitUntil) {
        isHit = true;
        offsetX += Math.sin(now * 0.08) * 3.5;
      }
      if (anim.lungeUntil && now < anim.lungeUntil) {
        const progress = 1 - (anim.lungeUntil - now) / 260;
        const curve = Math.sin(progress * Math.PI);
        offsetX += (anim.lungeDx || 0) * curve;
        offsetY += (anim.lungeDy || 0) * curve;
      }
    }

    const bob = Math.sin(now / 380 + (unit.x * 1.7 + unit.y)) * 1.6;
    const baseX = cx + offsetX;
    const baseY = cy + tileH * 0.54 + offsetY;
    const isActiveHero = unit.team === "hero" && renderState.activeHeroUid === unit.uid;
    const isBoss = Boolean(unit.isBoss);
    const scale = unit.team === "minion" ? 0.78 : isBoss ? 1.24 : 1.0;

    // Ground contact shadow
    ctx.fillStyle = "rgba(0, 0, 0, 0.52)";
    ctx.beginPath();
    ctx.ellipse(baseX, baseY + 3, 15 * scale, 7.5 * scale, 0, 0, Math.PI * 2);
    ctx.fill();

    // Pedestal ring
    const ringColor = isActiveHero
      ? "#f6cf78"
      : unit.team === "hero"
      ? "#8ea4ba"
      : unit.team === "minion"
      ? "#a3d4cb"
      : isBoss
      ? "#f26b3a"
      : "#d15648";

    ctx.strokeStyle = ringColor;
    ctx.lineWidth = isActiveHero || isBoss ? 2.4 : 1.5;
    ctx.beginPath();
    ctx.ellipse(baseX, baseY + 1, 14 * scale, 7 * scale, 0, 0, Math.PI * 2);
    ctx.stroke();

    // Optional PNG image override from data/sprites.json
    const cachedImg = imageCache.get(spriteKey);
    if (cachedImg && cachedImg.complete && cachedImg.naturalWidth > 0) {
      const drawW = 42 * scale;
      const drawH = 42 * scale;
      ctx.drawImage(cachedImg, baseX - drawW / 2, baseY - drawH + 4 + bob, drawW, drawH);
    } else {
      // Procedural 2.5D Stand-In Sprite
      const bodyTop = baseY - 26 * scale + bob;
      const bodyW = 20 * scale;
      const bodyH = 22 * scale;

      // Cloak / Torso silhouette
      ctx.fillStyle = isHit ? "#f25c54" : meta.secondary;
      ctx.beginPath();
      ctx.moveTo(baseX - bodyW * 0.55, baseY - 1 + bob * 0.3);
      ctx.lineTo(baseX - bodyW * 0.38, bodyTop + 7 * scale);
      ctx.lineTo(baseX + bodyW * 0.38, bodyTop + 7 * scale);
      ctx.lineTo(baseX + bodyW * 0.55, baseY - 1 + bob * 0.3);
      ctx.closePath();
      ctx.fill();

      // Shoulders / Crest Plate
      ctx.fillStyle = isHit ? "#ff9e96" : meta.primary;
      ctx.beginPath();
      if (meta.shape === "boss") {
        // Crowned boss silhouette
        ctx.moveTo(baseX - 12 * scale, bodyTop + 8 * scale);
        ctx.lineTo(baseX - 9 * scale, bodyTop - 4 * scale);
        ctx.lineTo(baseX - 3 * scale, bodyTop + 2 * scale);
        ctx.lineTo(baseX, bodyTop - 7 * scale);
        ctx.lineTo(baseX + 3 * scale, bodyTop + 2 * scale);
        ctx.lineTo(baseX + 9 * scale, bodyTop - 4 * scale);
        ctx.lineTo(baseX + 12 * scale, bodyTop + 8 * scale);
        ctx.closePath();
      } else if (meta.shape === "goblin") {
        // Pointed goblin ears + hood
        ctx.moveTo(baseX - 13 * scale, bodyTop + 3 * scale);
        ctx.lineTo(baseX - 6 * scale, bodyTop + 1 * scale);
        ctx.lineTo(baseX, bodyTop - 4 * scale);
        ctx.lineTo(baseX + 6 * scale, bodyTop + 1 * scale);
        ctx.lineTo(baseX + 13 * scale, bodyTop + 3 * scale);
        ctx.lineTo(baseX + 7 * scale, bodyTop + 9 * scale);
        ctx.lineTo(baseX - 7 * scale, bodyTop + 9 * scale);
        ctx.closePath();
      } else if (meta.shape === "minion" || meta.shape === "skull") {
        ctx.arc(baseX, bodyTop + 3 * scale, 8.5 * scale, 0, Math.PI * 2);
      } else {
        ctx.arc(baseX, bodyTop + 4 * scale, 9 * scale, 0, Math.PI * 2);
      }
      ctx.fill();
      ctx.strokeStyle = "rgba(10,12,18,0.85)";
      ctx.lineWidth = 1.4;
      ctx.stroke();

      // Compact stand-in class monogram badge
      ctx.fillStyle = "#0e1118";
      ctx.font = `800 ${Math.round(8.5 * scale)}px 'JetBrains Mono', monospace`;
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(meta.badge || "?", baseX, bodyTop + 5 * scale);
    }

    // Overhead HP Bar (always shown in combat, or if injured in exploration)
    const showHud =
      renderState.mode === "combat" ||
      (unit.team === "hero" && unit.hp < unit.maxHp) ||
      unit.team === "enemy";

    if (showHud && unit.maxHp) {
      const barW = 34 * scale;
      const barH = 4.5;
      const barX = baseX - barW / 2;
      const barY = baseY - 40 * scale + bob;
      const pct = Math.max(0, Math.min(1, unit.hp / unit.maxHp));

      ctx.fillStyle = "rgba(8, 10, 15, 0.88)";
      ctx.fillRect(barX - 1, barY - 1, barW + 2, barH + 2);
      ctx.fillStyle =
        unit.team === "hero"
          ? pct <= 0.35
            ? "#e05a47"
            : "#43a878"
          : "#d15648";
      ctx.fillRect(barX, barY, barW * pct, barH);

      // Block badge to the left of HP bar
      if (unit.block > 0) {
        ctx.fillStyle = "#6bb5e8";
        ctx.font = "700 9px 'JetBrains Mono', monospace";
        ctx.textAlign = "right";
        ctx.textBaseline = "middle";
        ctx.fillText(`⛨${unit.block}`, barX - 3, barY + 2);
      }

      // Compact status pips above HP bar
      const statusEntries = Object.entries(unit.statuses || {}).filter(([, v]) => v > 0);
      if (statusEntries.length > 0) {
        const statusColors = {
          poison: "#52b788",
          burn: "#e57642",
          vulnerable: "#e05a47",
          bless: "#f0c965",
          taunt: "#6bb5e8"
        };
        const totalW = statusEntries.length * 7;
        statusEntries.forEach(([key], idx) => {
          ctx.fillStyle = statusColors[key] || "#cccccc";
          ctx.beginPath();
          ctx.arc(baseX - totalW / 2 + idx * 7 + 3.5, barY - 5, 2.5, 0, Math.PI * 2);
          ctx.fill();
        });
      }
    }

    // Active hero indicator chevron
    if (isActiveHero && renderState.mode === "combat") {
      const chevy = baseY - 48 * scale + Math.sin(now / 240) * 2.5;
      ctx.fillStyle = "#f6cf78";
      ctx.beginPath();
      ctx.moveTo(baseX, chevy + 6);
      ctx.lineTo(baseX - 5, chevy);
      ctx.lineTo(baseX + 5, chevy);
      ctx.closePath();
      ctx.fill();
    }
  }

  /* ==========================================================================
     MAIN RENDER LOOP
     ========================================================================== */

  function render(now) {
    if (!canvas || !ctx || !stateProvider) return;
    const renderState = stateProvider();
    if (!renderState || !renderState.floor) return;

    const cssW = canvas.clientWidth || 800;
    const cssH = canvas.clientHeight || 420;

    // Smooth camera lerp
    camera.x += (camera.targetX - camera.x) * 0.14;
    camera.y += (camera.targetY - camera.y) * 0.14;

    // Clear with deep crypt vignette
    ctx.clearRect(0, 0, cssW, cssH);
    const bgGrad = ctx.createRadialGradient(cssW * 0.5, cssH * 0.35, 20, cssW * 0.5, cssH * 0.5, cssW * 0.72);
    bgGrad.addColorStop(0, "#141925");
    bgGrad.addColorStop(1, "#090c12");
    ctx.fillStyle = bgGrad;
    ctx.fillRect(0, 0, cssW, cssH);

    const floor = renderState.floor;
    const grid = floor.grid;
    const rows = grid.length;
    const cols = grid[0].length;
    const tilePalette = manifest?.tiles || {};
    const floorColors = tilePalette.floor || { top: "#1c222e", alt: "#1f2633", stroke: "#2a3242" };
    const wallColors = tilePalette.wall || { top: "#2f3545", left: "#1d222e", right: "#151923", stroke: "#3f4659" };
    const doorColors = tilePalette.door || { top: "#2b2723", stroke: "#7d623b" };

    // Build quick coordinate lookup maps for depth-sorted pass
    const interactableAt = new Map();
    (renderState.interactables || []).forEach((item) => {
      interactableAt.set(`${item.x},${item.y}`, item);
    });
    if (floor.stairs) {
      interactableAt.set(`${floor.stairs.x},${floor.stairs.y}`, {
        kind: "stairs",
        x: floor.stairs.x,
        y: floor.stairs.y
      });
    }

    const unitsByTile = new Map();
    const pushUnit = (u) => {
      if (!u || (u.hp !== undefined && u.hp <= 0)) return;
      const key = `${u.x},${u.y}`;
      if (!unitsByTile.has(key)) unitsByTile.set(key, []);
      unitsByTile.get(key).push(u);
    };
    (renderState.heroes || []).forEach(pushUnit);
    (renderState.minions || []).forEach(pushUnit);
    (renderState.enemies || []).forEach(pushUnit);

    const moveSet = renderState.reachableMoveTiles || new Set();
    const skillRangeSet = renderState.skillRangeTiles || new Set();
    const aoePreviewSet = renderState.aoePreviewTiles || new Set();
    const visibleSet = renderState.visibleTiles || new Set();
    const exploredSet = renderState.exploredTiles || new Set();
    const combatBounds = renderState.activeEncounter?.bounds || null;

    ctx.save();
    ctx.translate(cssW / 2, cssH / 2);
    ctx.scale(camera.zoom, camera.zoom);
    ctx.translate(-camera.x, -camera.y);

    // PASS 1: Floor tiles & tactical highlights (painter's order: gy then gx)
    for (let gy = 0; gy < rows; gy += 1) {
      for (let gx = 0; gx < cols; gx += 1) {
        const key = `${gx},${gy}`;
        const isVisible = visibleSet.has(key);
        const isExplored = exploredSet.has(key);
        if (!isVisible && !isExplored) continue;

        const ch = grid[gy][gx];
        if (ch === "#") continue;

        const wPos = gridToWorld(gx, gy);
        const isDoor = ch === "+";
        const inCombatZone =
          renderState.mode === "combat" &&
          combatBounds &&
          gx >= combatBounds.x1 &&
          gx <= combatBounds.x2 &&
          gy >= combatBounds.y1 &&
          gy <= combatBounds.y2;

        let fill = isDoor
          ? doorColors.top
          : (gx + gy) % 2 === 0
          ? floorColors.top
          : floorColors.alt;
        let stroke = isDoor ? doorColors.stroke : floorColors.stroke;
        let lineW = renderState.mode === "combat" ? 1.15 : 0.7;

        if (inCombatZone) {
          stroke = "rgba(214, 162, 74, 0.24)";
        }

        ctx.save();
        ctx.globalAlpha = isVisible ? 1 : 0.36;
        drawDiamond(wPos.x, wPos.y, tileW, tileH, fill, stroke, lineW);

        // Tactical overlays when visible
        if (isVisible) {
          if (renderState.mode === "combat") {
            if (moveSet.has(key)) {
              drawDiamond(
                wPos.x,
                wPos.y,
                tileW,
                tileH,
                renderState.moveIsFree ? "rgba(82, 183, 136, 0.22)" : "rgba(107, 181, 232, 0.22)",
                renderState.moveIsFree ? "rgba(116, 214, 168, 0.72)" : "rgba(128, 198, 245, 0.72)",
                1.4
              );
            }
            if (skillRangeSet.has(key)) {
              drawDiamond(
                wPos.x,
                wPos.y,
                tileW,
                tileH,
                "rgba(229, 118, 66, 0.16)",
                "rgba(229, 148, 76, 0.62)",
                1.3
              );
            }
            if (aoePreviewSet.has(key)) {
              drawDiamond(
                wPos.x,
                wPos.y,
                tileW,
                tileH,
                "rgba(224, 90, 71, 0.38)",
                "rgba(255, 138, 118, 0.95)",
                1.9
              );
            }
          }

          // Hover reticle
          if (hoveredTile && hoveredTile.x === gx && hoveredTile.y === gy) {
            drawDiamond(
              wPos.x,
              wPos.y,
              tileW,
              tileH,
              "rgba(246, 207, 120, 0.14)",
              "rgba(246, 207, 120, 0.85)",
              1.6
            );
          }
        }
        ctx.restore();
      }
    }

    // PASS 2: Depth-sorted 3D Walls, Interactables, and Units (sorted by gx + gy)
    for (let depth = 0; depth <= rows + cols - 2; depth += 1) {
      for (let gx = 0; gx < cols; gx += 1) {
        const gy = depth - gx;
        if (gy < 0 || gy >= rows) continue;

        const key = `${gx},${gy}`;
        const isVisible = visibleSet.has(key);
        const isExplored = exploredSet.has(key);
        if (!isVisible && !isExplored) continue;

        const wPos = gridToWorld(gx, gy);
        const ch = grid[gy][gx];

        if (ch === "#") {
          drawIsoWall(wPos.x, wPos.y, tileW, tileH, wallH, wallColors, isVisible ? 1 : 0.38);
          continue;
        }

        const item = interactableAt.get(key);
        if (item) {
          ctx.save();
          ctx.globalAlpha = isVisible ? 1 : 0.4;
          drawInteractable(wPos.x, wPos.y, item, now, renderState.bossDefeated);
          ctx.restore();
        }

        if (isVisible) {
          const tileUnits = unitsByTile.get(key);
          if (tileUnits && tileUnits.length > 0) {
            tileUnits.forEach((unit) => {
              drawUnitToken(wPos.x, wPos.y, unit, renderState, now);
            });
          }
        }
      }
    }

    // PASS 3: Floating combat / XP / status popups
    for (let i = floaters.length - 1; i >= 0; i -= 1) {
      const f = floaters[i];
      const elapsed = now - f.bornAt;
      if (elapsed >= f.duration) {
        floaters.splice(i, 1);
        continue;
      }
      const t = elapsed / f.duration;
      const wPos = gridToWorld(f.gx, f.gy);
      const yLift = 34 + t * 34;

      ctx.save();
      ctx.globalAlpha = t < 0.75 ? 1 : (1 - t) / 0.25;
      ctx.font = "800 13px 'JetBrains Mono', monospace";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillStyle = "rgba(8, 10, 15, 0.9)";
      ctx.fillText(f.text, wPos.x + 1, wPos.y - yLift + 1);
      ctx.fillStyle = f.color;
      ctx.fillText(f.text, wPos.x, wPos.y - yLift);
      ctx.restore();
    }

    ctx.restore();
  }

  function startLoop() {
    if (animFrameId) cancelAnimationFrame(animFrameId);
    const step = (now) => {
      render(now);
      animFrameId = requestAnimationFrame(step);
    };
    animFrameId = requestAnimationFrame(step);
  }

  return {
    init,
    loadManifest,
    resize,
    gridToScreen,
    screenToGrid,
    focusOnTile,
    setHoveredTile,
    getHoveredTile,
    spawnFloater,
    triggerHit,
    triggerLunge
  };
})();
