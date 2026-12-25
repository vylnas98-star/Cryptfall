class_name IsoDungeonView
extends Node2D
## 2:1 Isometric Canvas Renderer for Cryptfall in Godot 4.
## Features smooth interpolated unit movement, camera screen shake, BFS hover path preview,
## enemy intent target arrows, teal empty_tile summon highlights, Fog of War,
## procedural 2.5D stand-in sprites, and optional PNG Texture2D overrides from data/sprites.json.

@export var combat_manager_path: NodePath

@onready var camera: Camera2D = $Camera2D

var combat_manager: CombatManager
var tile_w: float = 64.0
var tile_h: float = 32.0
var wall_h: float = 26.0

var camera_target: Vector2 = Vector2.ZERO
var camera_initialized: bool = false
var _shake_intensity: float = 0.0
var _elapsed: float = 0.0

var floaters: Array = []
var unit_anims: Dictionary = {}
var visual_pos: Dictionary = {} # uid -> Vector2 (interpolated grid coordinates)


func _ready() -> void:
	if combat_manager_path != NodePath():
		combat_manager = get_node_or_null(combat_manager_path) as CombatManager
	if combat_manager == null and get_parent() != null:
		combat_manager = get_parent().get_node_or_null("CombatManager") as CombatManager

	_sync_manifest_metrics()

	GameState.floater_requested.connect(_on_floater_requested)
	GameState.hit_triggered.connect(_on_hit_triggered)
	GameState.lunge_triggered.connect(_on_lunge_triggered)
	GameState.camera_focus_requested.connect(_on_camera_focus_requested)
	GameState.shake_requested.connect(_on_shake_requested)
	GameState.state_changed.connect(queue_redraw)

	if not GameState.floor_data.is_empty():
		var sp: Dictionary = GameState.floor_data.get("spawn", {"x": 2, "y": 2})
		_on_camera_focus_requested(Vector2(float(sp.get("x", 2)), float(sp.get("y", 2))), true)


func _sync_manifest_metrics() -> void:
	var manifest: Dictionary = DataLoader.sprites
	tile_w = float(manifest.get("tile_width", 64.0))
	tile_h = float(manifest.get("tile_height", 32.0))
	wall_h = float(manifest.get("wall_height", 26.0))


func _process(delta: float) -> void:
	_elapsed += delta
	if camera != null:
		camera.position = camera.position.lerp(camera_target, minf(1.0, delta * 8.5))
		if _shake_intensity > 0.05:
			camera.offset = Vector2(
				randf_range(-_shake_intensity, _shake_intensity),
				randf_range(-_shake_intensity, _shake_intensity)
			)
			_shake_intensity = lerpf(_shake_intensity, 0.0, minf(1.0, delta * 14.0))
		else:
			_shake_intensity = 0.0
			camera.offset = Vector2.ZERO

	# Smoothly interpolate visual grid coordinates for all active units
	var active_uids: Dictionary = {}
	var units: Array = []
	units.append_array(GameState.heroes)
	units.append_array(GameState.minions)
	if GameState.mode == "combat":
		units.append_array(GameState.enemies)
	for u in units:
		var uid: String = str(u.get("uid", ""))
		if uid.is_empty():
			continue
		active_uids[uid] = true
		var target_v := Vector2(float(int(u["x"])), float(int(u["y"])))
		if not visual_pos.has(uid):
			visual_pos[uid] = target_v
		else:
			var cur_v: Vector2 = visual_pos[uid]
			if cur_v.distance_to(target_v) > 5.0:
				visual_pos[uid] = target_v
			else:
				visual_pos[uid] = cur_v.lerp(target_v, minf(1.0, delta * 15.0))

	for k in visual_pos.keys().duplicate():
		if not active_uids.has(k):
			visual_pos.erase(k)

	for i in range(floaters.size() - 1, -1, -1):
		floaters[i]["age"] = float(floaters[i]["age"]) + delta
		if float(floaters[i]["age"]) >= float(floaters[i]["duration"]):
			floaters.remove_at(i)

	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var world_pos := get_global_mouse_position()
		GameState.hovered_tile = GridUtils.world_to_grid(world_pos, tile_w, tile_h)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed and camera != null:
			var next_z := clampf(camera.zoom.x + 0.1, 0.75, 1.8)
			camera.zoom = Vector2(next_z, next_z)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed and camera != null:
			var next_z := clampf(camera.zoom.x - 0.1, 0.75, 1.8)
			camera.zoom = Vector2(next_z, next_z)
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if combat_manager != null:
				var world_pos := get_global_mouse_position()
				var tile := GridUtils.world_to_grid(world_pos, tile_w, tile_h)
				combat_manager.handle_tile_click(tile)
				get_viewport().set_input_as_handled()


func _on_floater_requested(grid_pos: Vector2i, text: String, color: Color) -> void:
	floaters.append({
		"grid_pos": grid_pos,
		"text": text,
		"color": color,
		"age": 0.0,
		"duration": 1.05
	})


func _on_hit_triggered(uid: String) -> void:
	var prev: Dictionary = unit_anims.get(uid, {})
	prev["hit_until"] = _elapsed + 0.34
	unit_anims[uid] = prev


func _on_lunge_triggered(uid: String, from_pos: Vector2i, to_pos: Vector2i) -> void:
	var a := GridUtils.grid_to_world(float(from_pos.x), float(from_pos.y), tile_w, tile_h)
	var b := GridUtils.grid_to_world(float(to_pos.x), float(to_pos.y), tile_w, tile_h)
	var dir := (b - a)
	if dir.length() > 0.001:
		dir = dir.normalized()
	var prev: Dictionary = unit_anims.get(uid, {})
	prev["lunge_start"] = _elapsed
	prev["lunge_until"] = _elapsed + 0.26
	prev["lunge_vec"] = Vector2(dir.x * 14.0, dir.y * 10.0)
	unit_anims[uid] = prev


func _on_camera_focus_requested(grid_pos: Vector2, instant: bool) -> void:
	var w := GridUtils.grid_to_world(grid_pos.x, grid_pos.y, tile_w, tile_h)
	camera_target = Vector2(w.x, w.y + tile_h * 0.35)
	if camera != null and (instant or not camera_initialized):
		camera.position = camera_target
		camera_initialized = true


func _on_shake_requested(intensity: float) -> void:
	_shake_intensity = maxf(_shake_intensity, intensity)


# ==============================================================================
# PROCEDURAL 2.5D ISOMETRIC RENDERING
# ==============================================================================

func _draw_diamond(cx: float, cy: float, w: float, h: float, fill: Color, stroke: Color, line_w: float = 1.0) -> void:
	var pts := PackedVector2Array([
		Vector2(cx, cy),
		Vector2(cx + w * 0.5, cy + h * 0.5),
		Vector2(cx, cy + h),
		Vector2(cx - w * 0.5, cy + h * 0.5)
	])
	if fill.a > 0.0:
		draw_colored_polygon(pts, fill)
	if stroke.a > 0.0 and line_w > 0.0:
		var loop := PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]])
		draw_polyline(loop, stroke, line_w, true)


func _draw_ellipse(center: Vector2, rx: float, ry: float, color: Color, outline: bool = false, line_w: float = 1.5) -> void:
	var segs: int = 20
	var pts := PackedVector2Array()
	for i in range(segs + (1 if outline else 0)):
		var ang: float = TAU * float(i % segs) / float(segs)
		pts.append(Vector2(center.x + cos(ang) * rx, center.y + sin(ang) * ry))
	if outline:
		draw_polyline(pts, color, line_w, true)
	else:
		draw_colored_polygon(pts, color)


func _draw_iso_wall(cx: float, cy: float, palette: Dictionary, alpha: float) -> void:
	var top_y: float = cy - wall_h
	var left_col := Color(str(palette.get("left", "#1d222e")))
	left_col.a *= alpha
	var right_col := Color(str(palette.get("right", "#151923")))
	right_col.a *= alpha
	var top_col := Color(str(palette.get("top", "#2f3545")))
	top_col.a *= alpha
	var stroke_col := Color(str(palette.get("stroke", "#3f4659")))
	stroke_col.a *= alpha

	var left_face := PackedVector2Array([
		Vector2(cx - tile_w * 0.5, top_y + tile_h * 0.5),
		Vector2(cx, top_y + tile_h),
		Vector2(cx, cy + tile_h),
		Vector2(cx - tile_w * 0.5, cy + tile_h * 0.5)
	])
	draw_colored_polygon(left_face, left_col)

	var right_face := PackedVector2Array([
		Vector2(cx + tile_w * 0.5, top_y + tile_h * 0.5),
		Vector2(cx, top_y + tile_h),
		Vector2(cx, cy + tile_h),
		Vector2(cx + tile_w * 0.5, cy + tile_h * 0.5)
	])
	draw_colored_polygon(right_face, right_col)

	_draw_diamond(cx, top_y, tile_w, tile_h, top_col, stroke_col, 1.0)
	draw_line(Vector2(cx, top_y + tile_h), Vector2(cx, cy + tile_h), Color(0, 0, 0, 0.28 * alpha), 1.0)


func _draw_interactable(cx: float, cy: float, item: Dictionary, alpha: float, font: Font) -> void:
	var center_y: float = cy + tile_h * 0.5
	var pulse: float = 0.5 + 0.5 * sin(_elapsed * 2.8)
	var kind: String = str(item.get("kind", ""))

	if kind == "stairs":
		var unlocked: bool = GameState.boss_defeated
		for step in range(3):
			var inset: float = float(step) * 5.0
			var fill := Color(0.84, 0.64, 0.29, 0.28 * alpha) if unlocked else Color(0.71, 0.27, 0.22, 0.22 * alpha)
			var stroke := Color("#e2b254") if unlocked else Color("#8b3b34")
			stroke.a *= alpha
			_draw_diamond(cx, cy + 4.0 + float(step) * 3.0, tile_w - 14.0 - inset * 1.6, tile_h - 8.0 - inset * 0.8, fill, stroke, 1.2)
		var next_floor_num: int = GameState.floor_index + 2
		var label_txt: String = ("FLOOR %d ▼" % next_floor_num if GameState.floor_index + 1 < DataLoader.floors.size() else "EXIT ▼") if unlocked else "LOCKED"
		var txt_col := Color("#f6d88b") if unlocked else Color("#c77d76")
		txt_col.a *= alpha
		draw_string(font, Vector2(cx - 24.0, cy + tile_h * 0.62), label_txt, HORIZONTAL_ALIGNMENT_CENTER, 48.0, 9, txt_col)
		return

	if kind == "sponsor_box":
		var opened: bool = bool(item.get("used", false))
		_draw_ellipse(Vector2(cx, center_y + 3.0), 13.0, 6.5, Color(0, 0, 0, 0.45 * alpha))
		var box_h: float = 7.0 if opened else 13.0
		var top_y: float = center_y - box_h
		var body_col := Color("#3c3934") if opened else Color("#8f6927")
		body_col.a *= alpha
		var lid_col := Color("#4e4a44") if opened else Color("#d6a24a")
		lid_col.a *= alpha
		var rim_col := Color("#6b655c") if opened else Color("#f7de9c")
		rim_col.a *= alpha
		draw_rect(Rect2(cx - 11.0, top_y, 22.0, box_h), body_col, true)
		draw_rect(Rect2(cx - 12.0, top_y - 3.0, 24.0, 5.0), lid_col, true)
		draw_rect(Rect2(cx - 11.0, top_y, 22.0, box_h), rim_col, false, 1.2)
		if not opened:
			draw_circle(Vector2(cx, top_y - 8.0 - pulse * 2.0), 3.0, Color(0.96, 0.78, 0.38, (0.4 + pulse * 0.5) * alpha))
		return

	if kind == "campfire":
		var used: bool = bool(item.get("used", false))
		_draw_ellipse(Vector2(cx, center_y + 2.0), 14.0, 7.0, Color(0.17, 0.16, 0.17, alpha))
		_draw_ellipse(Vector2(cx, center_y + 2.0), 14.0, 7.0, Color(0.32, 0.30, 0.28, alpha), true, 1.2)
		if not used:
			draw_circle(Vector2(cx, center_y - 3.0), 20.0 + pulse * 3.0, Color(0.95, 0.52, 0.23, 0.22 * alpha))
			var outer_flame := PackedVector2Array([
				Vector2(cx, center_y - 17.0 - pulse * 3.0),
				Vector2(cx + 7.0, center_y - 4.0),
				Vector2(cx + 5.0, center_y + 2.0),
				Vector2(cx - 5.0, center_y + 2.0),
				Vector2(cx - 7.0, center_y - 4.0)
			])
			draw_colored_polygon(outer_flame, Color(0.90, 0.46, 0.26, alpha))
			var inner_flame := PackedVector2Array([
				Vector2(cx, center_y - 10.0 - pulse * 2.0),
				Vector2(cx + 3.0, center_y + 1.0),
				Vector2(cx - 3.0, center_y + 1.0)
			])
			draw_colored_polygon(inner_flame, Color(0.96, 0.85, 0.55, alpha))
		else:
			_draw_ellipse(Vector2(cx, center_y), 7.0, 3.5, Color(0.35, 0.33, 0.31, alpha))
		return

	if kind == "prop":
		var inspected: bool = bool(item.get("used", false))
		_draw_ellipse(Vector2(cx, center_y + 3.0), 9.0, 4.5, Color(0, 0, 0, 0.4 * alpha))
		var post_col := Color("#434c54") if inspected else Color("#567a74")
		post_col.a *= alpha
		var sign_col := Color("#5b656e") if inspected else Color("#7eb2a8")
		sign_col.a *= alpha
		draw_rect(Rect2(cx - 3.0, center_y - 13.0, 6.0, 15.0), post_col, true)
		draw_rect(Rect2(cx - 8.0, center_y - 19.0, 16.0, 8.0), sign_col, true)
		draw_rect(Rect2(cx - 8.0, center_y - 19.0, 16.0, 8.0), Color(0.07, 0.09, 0.12, alpha), false, 1.0)
		if not inspected:
			draw_string(font, Vector2(cx - 6.0, center_y - 22.0 - pulse * 1.5), "!", HORIZONTAL_ALIGNMENT_CENTER, 12.0, 11, Color(0.58, 0.85, 0.80, (0.45 + pulse * 0.5) * alpha))


func _draw_unit_token(unit: Dictionary, font: Font) -> void:
	var uid: String = str(unit.get("uid", ""))
	var vpos: Vector2 = visual_pos.get(uid, Vector2(float(int(unit["x"])), float(int(unit["y"]))))
	var w_pos := GridUtils.grid_to_world(vpos.x, vpos.y, tile_w, tile_h)
	var cx: float = w_pos.x
	var cy: float = w_pos.y

	var sprite_key: String = str(unit.get("sprite_id", unit.get("class_id", unit.get("enemy_id", unit.get("unit_id", "man_at_arms")))))
	var meta: Dictionary = DataLoader.get_unit_sprite_meta(sprite_key)

	var offset := Vector2.ZERO
	var is_hit: bool = false
	if unit_anims.has(uid):
		var anim: Dictionary = unit_anims[uid]
		if float(anim.get("hit_until", 0.0)) > _elapsed:
			is_hit = true
			offset.x += sin(_elapsed * 55.0) * 3.5
		if float(anim.get("lunge_until", 0.0)) > _elapsed:
			var progress: float = 1.0 - (float(anim["lunge_until"]) - _elapsed) / 0.26
			var curve: float = sin(clampf(progress, 0.0, 1.0) * PI)
			offset += anim.get("lunge_vec", Vector2.ZERO) * curve

	var bob: float = sin(_elapsed * 2.6 + float(int(unit["x"])) * 1.7 + float(int(unit["y"]))) * 1.6
	var base_x: float = cx + offset.x
	var base_y: float = cy + tile_h * 0.54 + offset.y
	var team: String = str(unit.get("team", "hero"))
	var is_active_hero: bool = (team == "hero" and GameState.active_hero_uid == uid)
	var is_boss: bool = bool(unit.get("is_boss", false))
	var scale: float = 0.78 if team == "minion" else (1.24 if is_boss else 1.0)

	_draw_ellipse(Vector2(base_x, base_y + 3.0), 15.0 * scale, 7.5 * scale, Color(0, 0, 0, 0.52))
	var ring_col: Color = Color("#f6cf78") if is_active_hero else (
		Color("#8ea4ba") if team == "hero" else (
			Color("#a3d4cb") if team == "minion" else (
				Color("#f26b3a") if is_boss else Color("#d15648")
			)
		)
	)
	_draw_ellipse(Vector2(base_x, base_y + 1.0), 14.0 * scale, 7.0 * scale, ring_col, true, 2.4 if (is_active_hero or is_boss) else 1.5)

	var tex: Texture2D = DataLoader.get_optional_texture(sprite_key)
	if tex != null:
		var draw_size := Vector2(42.0 * scale, 42.0 * scale)
		var modulate := Color("#ff8e84") if is_hit else Color.WHITE
		draw_texture_rect(tex, Rect2(Vector2(base_x - draw_size.x * 0.5, base_y - draw_size.y + 4.0 + bob), draw_size), false, modulate)
	else:
		var body_top: float = base_y - 26.0 * scale + bob
		var body_w: float = 20.0 * scale
		var sec_override: String = str(unit.get("secondary_color_override", ""))
		var cloak_hex: String = sec_override if sec_override != "" else str(meta.get("secondary", "#755220"))
		var cloak_col := Color("#f25c54") if is_hit else Color(cloak_hex)
		var crest_col := Color("#ff9e96") if is_hit else Color(str(meta.get("primary", "#d6a24a")))
		var shape_name: String = str(meta.get("shape", "shield"))

		var torso := PackedVector2Array([
			Vector2(base_x - body_w * 0.55, base_y - 1.0 + bob * 0.3),
			Vector2(base_x - body_w * 0.38, body_top + 7.0 * scale),
			Vector2(base_x + body_w * 0.38, body_top + 7.0 * scale),
			Vector2(base_x + body_w * 0.55, base_y - 1.0 + bob * 0.3)
		])
		draw_colored_polygon(torso, cloak_col)

		if shape_name == "boss":
			var crown := PackedVector2Array([
				Vector2(base_x - 12.0 * scale, body_top + 8.0 * scale),
				Vector2(base_x - 9.0 * scale, body_top - 4.0 * scale),
				Vector2(base_x - 3.0 * scale, body_top + 2.0 * scale),
				Vector2(base_x, body_top - 7.0 * scale),
				Vector2(base_x + 3.0 * scale, body_top + 2.0 * scale),
				Vector2(base_x + 9.0 * scale, body_top - 4.0 * scale),
				Vector2(base_x + 12.0 * scale, body_top + 8.0 * scale)
			])
			draw_colored_polygon(crown, crest_col)
		elif shape_name == "goblin":
			var gob := PackedVector2Array([
				Vector2(base_x - 13.0 * scale, body_top + 3.0 * scale),
				Vector2(base_x - 6.0 * scale, body_top + 1.0 * scale),
				Vector2(base_x, body_top - 4.0 * scale),
				Vector2(base_x + 6.0 * scale, body_top + 1.0 * scale),
				Vector2(base_x + 13.0 * scale, body_top + 3.0 * scale),
				Vector2(base_x + 7.0 * scale, body_top + 9.0 * scale),
				Vector2(base_x - 7.0 * scale, body_top + 9.0 * scale)
			])
			draw_colored_polygon(gob, crest_col)
		else:
			var rad: float = 8.5 * scale if (shape_name == "minion" or shape_name == "skull") else 9.0 * scale
			draw_circle(Vector2(base_x, body_top + 4.0 * scale), rad, crest_col)
			draw_arc(Vector2(base_x, body_top + 4.0 * scale), rad, 0.0, TAU, 20, Color(0.04, 0.05, 0.07, 0.85), 1.4, true)

		var badge_override: String = str(unit.get("badge_override", ""))
		var badge: String = badge_override if badge_override != "" else str(meta.get("badge", "?"))
		draw_string(font, Vector2(base_x - 12.0, body_top + 7.5 * scale), badge, HORIZONTAL_ALIGNMENT_CENTER, 24.0, int(roundf(9.0 * scale)), Color("#0e1118"))

	var max_hp: int = int(unit.get("max_hp", 0))
	var show_hud: bool = (GameState.mode == "combat") or (team == "hero" and int(unit.get("hp", 0)) < max_hp) or (team == "enemy")
	if show_hud and max_hp > 0:
		var bar_w: float = 34.0 * scale
		var bar_h: float = 4.5
		var bar_x: float = base_x - bar_w * 0.5
		var bar_y: float = base_y - 40.0 * scale + bob
		var pct: float = clampf(float(int(unit.get("hp", 0))) / float(max_hp), 0.0, 1.0)
		draw_rect(Rect2(bar_x - 1.0, bar_y - 1.0, bar_w + 2.0, bar_h + 2.0), Color(0.03, 0.04, 0.06, 0.88), true)
		var fill_col: Color = (Color("#e05a47") if pct <= 0.35 else Color("#43a878")) if team == "hero" else Color("#d15648")
		draw_rect(Rect2(bar_x, bar_y, bar_w * pct, bar_h), fill_col, true)

		var blk: int = int(unit.get("block", 0))
		if blk > 0:
			draw_string(font, Vector2(bar_x - 28.0, bar_y + 5.0), "[%d]" % blk, HORIZONTAL_ALIGNMENT_RIGHT, 25.0, 9, Color("#6bb5e8"))

		var statuses: Dictionary = unit.get("statuses", {})
		var active_keys: Array[String] = []
		for k in statuses.keys():
			if int(statuses[k]) > 0:
				active_keys.append(str(k))
		if not active_keys.is_empty():
			var total_w: float = float(active_keys.size()) * 7.0
			for idx in range(active_keys.size()):
				var skey: String = active_keys[idx]
				var sdef: Dictionary = DataLoader.get_status_def(skey)
				var scol := Color(str(sdef.get("color", "#cccccc")))
				draw_circle(Vector2(base_x - total_w * 0.5 + float(idx) * 7.0 + 3.5, bar_y - 5.0), 2.5, scol)

	if is_active_hero and GameState.mode == "combat":
		var chev_y: float = base_y - 48.0 * scale + sin(_elapsed * 4.2) * 2.5
		var chev := PackedVector2Array([
			Vector2(base_x, chev_y + 6.0),
			Vector2(base_x - 5.0, chev_y),
			Vector2(base_x + 5.0, chev_y)
		])
		draw_colored_polygon(chev, Color("#f6cf78"))


func _draw_path_preview(start: Vector2i, path: Array[Vector2i], color: Color) -> void:
	if path.is_empty():
		return
	var pts := PackedVector2Array()
	var s_w := GridUtils.grid_to_world(float(start.x), float(start.y), tile_w, tile_h)
	pts.append(Vector2(s_w.x, s_w.y + tile_h * 0.5))
	for step in path:
		var p_w := GridUtils.grid_to_world(float(step.x), float(step.y), tile_w, tile_h)
		var center := Vector2(p_w.x, p_w.y + tile_h * 0.5)
		pts.append(center)
		draw_circle(center, 3.0, color)
	if pts.size() >= 2:
		draw_polyline(pts, color, 2.2, true)


func _draw_enemy_intent_arrows() -> void:
	if GameState.mode != "combat" or GameState.phase != "PLAYER":
		return
	var taunters: Array = GameState.get_taunting_heroes()
	for enemy in GameState.get_living_enemies():
		var intent: Dictionary = enemy.get("telegraphed_intent", {})
		if intent.is_empty() or str(intent.get("intent_type", "")) == "defend":
			continue
		var target_uid: String = str(intent.get("preview_hero_uid", ""))
		if not taunters.is_empty():
			target_uid = str(taunters[0]["uid"])
		if target_uid.is_empty():
			continue
		var hero := GameState.get_hero_by_uid(target_uid)
		if hero.is_empty() or int(hero["hp"]) <= 0:
			continue

		var e_w := GridUtils.grid_to_world(float(int(enemy["x"])), float(int(enemy["y"])), tile_w, tile_h)
		var h_w := GridUtils.grid_to_world(float(int(hero["x"])), float(int(hero["y"])), tile_w, tile_h)
		var p0 := Vector2(e_w.x, e_w.y + tile_h * 0.35)
		var p1 := Vector2(h_w.x, h_w.y + tile_h * 0.35)
		var mid := (p0 + p1) * 0.5 + Vector2(0.0, -16.0)

		var segs: int = 10
		var curve := PackedVector2Array()
		for i in range(segs + 1):
			var t: float = float(i) / float(segs)
			var omt: float = 1.0 - t
			var pt := omt * omt * p0 + 2.0 * omt * t * mid + t * t * p1
			curve.append(pt)
		draw_polyline(curve, Color(0.92, 0.35, 0.28, 0.42), 1.8, true)
		var dir := (p1 - curve[segs - 1]).normalized()
		var tip := p1 - dir * 8.0
		var perp := Vector2(-dir.y, dir.x)
		var arrow := PackedVector2Array([tip, tip - dir * 7.0 + perp * 4.0, tip - dir * 7.0 - perp * 4.0])
		draw_colored_polygon(arrow, Color(0.95, 0.42, 0.34, 0.7))


func _draw() -> void:
	if GameState.floor_data.is_empty() or GameState.grid_rows.is_empty():
		return

	var font: Font = ThemeDB.fallback_font
	var rows: int = GameState.grid_h
	var cols: int = GameState.grid_w
	var tiles_pal: Dictionary = DataLoader.sprites.get("tiles", {})
	var floor_pal: Dictionary = tiles_pal.get("floor", {"top": "#1c222e", "alt": "#1f2633", "stroke": "#2a3242"})
	var wall_pal: Dictionary = tiles_pal.get("wall", {"top": "#2f3545", "left": "#1d222e", "right": "#151923", "stroke": "#3f4659"})
	var door_pal: Dictionary = tiles_pal.get("door", {"top": "#2b2723", "stroke": "#7d623b"})

	var interactable_at: Dictionary = {}
	for it in GameState.interactables:
		interactable_at[Vector2i(int(it["x"]), int(it["y"]))] = it
	var stairs: Dictionary = GameState.floor_data.get("stairs", {})
	if not stairs.is_empty():
		interactable_at[Vector2i(int(stairs["x"]), int(stairs["y"]))] = {
			"kind": "stairs",
			"x": int(stairs["x"]),
			"y": int(stairs["y"])
		}

	var units_by_tile: Dictionary = {}
	var push_unit := func(u: Dictionary) -> void:
		if u.is_empty() or (u.has("hp") and int(u["hp"]) <= 0):
			return
		var pt := Vector2i(int(u["x"]), int(u["y"]))
		if not units_by_tile.has(pt):
			units_by_tile[pt] = []
		units_by_tile[pt].append(u)

	for h in GameState.heroes:
		push_unit.call(h)
	for m in GameState.minions:
		push_unit.call(m)
	var enemy_list: Array = GameState.enemies if GameState.mode == "combat" else GameState.get_ambient_floor_enemies()
	for e in enemy_list:
		push_unit.call(e)

	var active_hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
	var move_tiles: Dictionary = {}
	var range_tiles: Dictionary = {}
	var aoe_tiles: Dictionary = {}
	var is_summon_targeting: bool = false
	var move_is_free: bool = (not active_hero.is_empty() and not bool(active_hero.get("free_move_used", false)))

	if GameState.mode == "combat" and GameState.phase == "PLAYER" and not GameState.is_busy:
		if GameState.pending_skill.is_empty():
			move_tiles = GridUtils.get_reachable_move_tiles(GameState, active_hero)
		else:
			var caster := GameState.get_hero_by_uid(str(GameState.pending_skill["hero_uid"]))
			var sk := SkillInterpreter.get_effective_skill(DataLoader, caster, str(GameState.pending_skill["skill_id"]))
			var tm: String = str(sk.get("target", ""))
			is_summon_targeting = (tm == "empty_tile" or tm == "single_minion" or (tm == "minion_command" and str(GameState.pending_skill.get("minion_uid", "")).is_empty()))
			range_tiles = GridUtils.get_skill_range_tiles(GameState, caster, sk)
			aoe_tiles = GridUtils.get_aoe_preview_tiles(GameState, GameState.hovered_tile, caster, sk)

	var combat_bounds: Dictionary = GameState.active_encounter.get("bounds", {})

	# PASS 1: Floor tiles & tactical overlays
	for gy in range(rows):
		var row_str: String = str(GameState.grid_rows[gy])
		for gx in range(cols):
			var pt := Vector2i(gx, gy)
			var is_vis: bool = GameState.visible_tiles.has(pt)
			var is_exp: bool = GameState.explored_tiles.has(pt)
			if not is_vis and not is_exp:
				continue
			var ch: String = row_str.substr(gx, 1) if gx < row_str.length() else "#"
			if ch == "#":
				continue

			var w_pos := GridUtils.grid_to_world(float(gx), float(gy), tile_w, tile_h)
			var is_door: bool = (ch == "+")
			var in_zone: bool = (
				GameState.mode == "combat"
				and not combat_bounds.is_empty()
				and gx >= int(combat_bounds["x1"]) and gx <= int(combat_bounds["x2"])
				and gy >= int(combat_bounds["y1"]) and gy <= int(combat_bounds["y2"])
			)
			var alpha: float = 1.0 if is_vis else 0.36
			var fill := Color(str(door_pal.get("top", "#2b2723"))) if is_door else (
				Color(str(floor_pal.get("top", "#1c222e"))) if (gx + gy) % 2 == 0 else Color(str(floor_pal.get("alt", "#1f2633")))
			)
			fill.a *= alpha
			var stroke := Color(str(door_pal.get("stroke", "#7d623b"))) if is_door else Color(str(floor_pal.get("stroke", "#2a3242")))
			if in_zone:
				stroke = Color(0.84, 0.64, 0.29, 0.28)
			stroke.a *= alpha
			_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, fill, stroke, 1.15 if GameState.mode == "combat" else 0.7)

			if is_vis:
				if GameState.mode == "combat":
					if move_tiles.has(pt):
						var mf := Color(0.32, 0.72, 0.53, 0.24) if move_is_free else Color(0.42, 0.71, 0.91, 0.24)
						var ms := Color(0.45, 0.84, 0.66, 0.72) if move_is_free else Color(0.50, 0.78, 0.96, 0.72)
						_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, mf, ms, 1.4)
					if range_tiles.has(pt):
						if is_summon_targeting:
							_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, Color(0.31, 0.80, 0.77, 0.22), Color(0.49, 0.92, 0.88, 0.75), 1.4)
						else:
							_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, Color(0.90, 0.46, 0.26, 0.18), Color(0.90, 0.58, 0.30, 0.62), 1.3)
					if aoe_tiles.has(pt):
						if is_summon_targeting:
							_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, Color(0.49, 0.95, 0.89, 0.42), Color(0.75, 1.0, 0.96, 0.98), 2.0)
						else:
							_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, Color(0.88, 0.35, 0.28, 0.38), Color(1.0, 0.54, 0.46, 0.95), 1.9)
				if GameState.hovered_tile == pt:
					_draw_diamond(w_pos.x, w_pos.y, tile_w, tile_h, Color(0.96, 0.81, 0.47, 0.14), Color(0.96, 0.81, 0.47, 0.85), 1.6)

	# PASS 1.5: BFS Hover Movement Path Preview
	if not GameState.modal_open and not GameState.is_busy and GameState.hovered_tile.x >= 0:
		if GameState.mode == "combat" and GameState.phase == "PLAYER" and GameState.pending_skill.is_empty() and not active_hero.is_empty():
			if move_tiles.has(GameState.hovered_tile):
				var h_start := Vector2i(int(active_hero["x"]), int(active_hero["y"]))
				var c_path := GridUtils.find_shortest_path(GameState, h_start, GameState.hovered_tile, true, str(active_hero["uid"]), false, "hero")
				var p_col := Color(0.45, 0.90, 0.68, 0.85) if move_is_free else Color(0.50, 0.80, 0.98, 0.85)
				_draw_path_preview(h_start, c_path, p_col)
		elif GameState.mode == "explore" and GameState.explored_tiles.has(GameState.hovered_tile) and GridUtils.is_tile_walkable(GameState, GameState.hovered_tile.x, GameState.hovered_tile.y):
			var leader := GameState.get_party_leader()
			if not leader.is_empty():
				var l_start := Vector2i(int(leader["x"]), int(leader["y"]))
				var e_path := GridUtils.find_shortest_path(GameState, l_start, GameState.hovered_tile, false)
				if e_path.size() <= 14:
					_draw_path_preview(l_start, e_path, Color(0.94, 0.80, 0.45, 0.55))

	# PASS 2: Depth-sorted 3D Walls, Interactables, and Units (gx + gy)
	for depth in range(rows + cols - 1):
		for gx in range(cols):
			var gy: int = depth - gx
			if gy < 0 or gy >= rows:
				continue
			var pt := Vector2i(gx, gy)
			var is_vis: bool = GameState.visible_tiles.has(pt)
			var is_exp: bool = GameState.explored_tiles.has(pt)
			if not is_vis and not is_exp:
				continue

			var w_pos := GridUtils.grid_to_world(float(gx), float(gy), tile_w, tile_h)
			var row_str: String = str(GameState.grid_rows[gy])
			var ch: String = row_str.substr(gx, 1) if gx < row_str.length() else "#"
			if ch == "#":
				_draw_iso_wall(w_pos.x, w_pos.y, wall_pal, 1.0 if is_vis else 0.38)
				continue

			if interactable_at.has(pt):
				_draw_interactable(w_pos.x, w_pos.y, interactable_at[pt], 1.0 if is_vis else 0.4, font)

			if is_vis and units_by_tile.has(pt):
				for unit in units_by_tile[pt]:
					_draw_unit_token(unit, font)

	# PASS 2.5: Enemy Intent Telegraph Arrows
	_draw_enemy_intent_arrows()

	# PASS 3: Rising floating popups
	for f in floaters:
		var t: float = clampf(float(f["age"]) / maxf(0.01, float(f["duration"])), 0.0, 1.0)
		var gpos: Vector2i = f["grid_pos"]
		var w_pos := GridUtils.grid_to_world(float(gpos.x), float(gpos.y), tile_w, tile_h)
		var y_lift: float = 34.0 + t * 34.0
		var alpha: float = 1.0 if t < 0.75 else (1.0 - t) / 0.25
		var txt: String = str(f["text"])
		var col: Color = f["color"]
		col.a = alpha
		var shadow := Color(0.03, 0.04, 0.06, 0.9 * alpha)
		draw_string(font, Vector2(w_pos.x - 60.0 + 1.0, w_pos.y - y_lift + 1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 13, shadow)
		draw_string(font, Vector2(w_pos.x - 60.0, w_pos.y - y_lift), txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 13, col)
