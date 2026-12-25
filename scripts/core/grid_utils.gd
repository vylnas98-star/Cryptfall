class_name GridUtils
extends RefCounted
## Pure 2:1 isometric grid math, ally-passthrough BFS pathfinding, range queries, and Fog of War helpers.

const CARDINAL_DIRS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(-1, 0),
	Vector2i(0, 1),
	Vector2i(0, -1)
]


static func manhattan_dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


static func chebyshev_dist(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


static func grid_to_world(gx: float, gy: float, tile_w: float = 64.0, tile_h: float = 32.0) -> Vector2:
	return Vector2(
		(gx - gy) * (tile_w * 0.5),
		(gx + gy) * (tile_h * 0.5)
	)


static func world_to_grid(world_pos: Vector2, tile_w: float = 64.0, tile_h: float = 32.0) -> Vector2i:
	var half_w: float = tile_w * 0.5
	var half_h: float = tile_h * 0.5
	var gx: int = int(floorf((world_pos.x / half_w + world_pos.y / half_h) * 0.5))
	var gy: int = int(floorf((world_pos.y / half_h - world_pos.x / half_w) * 0.5))
	return Vector2i(gx, gy)


static func is_tile_walkable(gs: Node, x: int, y: int) -> bool:
	if gs.grid_rows.is_empty():
		return false
	if y < 0 or y >= gs.grid_h or x < 0 or x >= gs.grid_w:
		return false
	var row: String = gs.grid_rows[y]
	if x >= row.length():
		return false
	return row.substr(x, 1) != "#"


static func get_occupant_at(gs: Node, x: int, y: int, ignore_uid: String = "") -> Dictionary:
	for u in gs.get_all_living_grid_units():
		if str(u.get("uid", "")) != ignore_uid and int(u["x"]) == x and int(u["y"]) == y:
			return u
	return {}


static func is_tile_occupied(gs: Node, x: int, y: int, ignore_uid: String = "") -> bool:
	return not get_occupant_at(gs, x, y, ignore_uid).is_empty()


## Allies can pass through each other during movement, while enemies block traversal.
static func is_tile_blocked_for_traversal(gs: Node, x: int, y: int, mover_team: String = "", ignore_uid: String = "") -> bool:
	var occ := get_occupant_at(gs, x, y, ignore_uid)
	if occ.is_empty():
		return false
	if mover_team != "" and gs.is_same_faction(mover_team, str(occ.get("team", ""))):
		return false
	return true


static func find_nearest_free_tile(
	gs: Node,
	start_x: int,
	start_y: int,
	ignore_uid: String = "",
	bounds: Dictionary = {}
) -> Vector2i:
	var queue: Array[Vector2i] = [Vector2i(start_x, start_y)]
	var visited: Dictionary = {Vector2i(start_x, start_y): true}
	var head: int = 0

	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1

		var within_bounds: bool = true
		if not bounds.is_empty():
			within_bounds = (
				cur.x >= int(bounds["x1"])
				and cur.x <= int(bounds["x2"])
				and cur.y >= int(bounds["y1"])
				and cur.y <= int(bounds["y2"])
			)

		if within_bounds and is_tile_walkable(gs, cur.x, cur.y) and not is_tile_occupied(gs, cur.x, cur.y, ignore_uid):
			return cur

		for d in CARDINAL_DIRS:
			var nxt: Vector2i = cur + d
			if not visited.has(nxt) and is_tile_walkable(gs, nxt.x, nxt.y):
				visited[nxt] = true
				queue.append(nxt)

	return Vector2i(start_x, start_y)


static func find_shortest_path(
	gs: Node,
	start: Vector2i,
	goal: Vector2i,
	block_occupied: bool = false,
	ignore_uid: String = "",
	allow_goal_occupied: bool = false,
	mover_team: String = ""
) -> Array[Vector2i]:
	var empty_path: Array[Vector2i] = []
	if start == goal:
		return empty_path

	var queue: Array[Vector2i] = [start]
	var parent: Dictionary = {start: Vector2i(-999, -999)}
	var head: int = 0

	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1

		for d in CARDINAL_DIRS:
			var nxt: Vector2i = cur + d
			if parent.has(nxt):
				continue
			if not is_tile_walkable(gs, nxt.x, nxt.y):
				continue

			var is_goal: bool = (nxt == goal)
			if block_occupied:
				if is_goal:
					if not allow_goal_occupied and is_tile_occupied(gs, nxt.x, nxt.y, ignore_uid):
						continue
				else:
					if is_tile_blocked_for_traversal(gs, nxt.x, nxt.y, mover_team, ignore_uid):
						continue

			parent[nxt] = cur
			if is_goal:
				var path: Array[Vector2i] = []
				var node_pos: Vector2i = nxt
				while node_pos != start:
					path.append(node_pos)
					node_pos = parent[node_pos]
				path.reverse()
				return path
			queue.append(nxt)

	return empty_path


## Returns all tiles a unit can END its move on (passing through allies, never stopping on occupied tiles).
static func get_reachable_move_tiles(gs: Node, unit: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	if unit.is_empty() or int(unit.get("hp", 0)) <= 0:
		return result
	if gs.mode != "combat" or gs.phase != "PLAYER":
		return result

	var can_move: bool = (not bool(unit.get("free_move_used", false))) or gs.ap >= 1
	if not can_move:
		return result

	var max_steps: int = maxi(1, int(unit.get("move_range", 3)))
	var start: Vector2i = Vector2i(int(unit["x"]), int(unit["y"]))
	var uid: String = str(unit.get("uid", ""))
	var mover_team: String = str(unit.get("team", "hero"))
	var dist: Dictionary = {start: 0}
	var queue: Array[Vector2i] = [start]
	var head: int = 0

	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var cur_d: int = int(dist[cur])
		if cur_d >= max_steps:
			continue

		for d in CARDINAL_DIRS:
			var nxt: Vector2i = cur + d
			if dist.has(nxt):
				continue
			if not is_tile_walkable(gs, nxt.x, nxt.y):
				continue
			# Allies can pass through each other; only opposing units block traversal
			if is_tile_blocked_for_traversal(gs, nxt.x, nxt.y, mover_team, uid):
				continue
			dist[nxt] = cur_d + 1
			queue.append(nxt)
			# Only unoccupied tiles are valid destinations to END movement on
			if not is_tile_occupied(gs, nxt.x, nxt.y, uid):
				result[nxt] = true

	return result


static func get_skill_range_tiles(gs: Node, hero: Dictionary, skill: Dictionary) -> Dictionary:
	var tiles: Dictionary = {}
	if hero.is_empty() or skill.is_empty() or gs.grid_rows.is_empty():
		return tiles

	var target_mode: String = str(skill.get("target", ""))
	var max_r: int = int(skill.get("range", 0))
	var hx: int = int(hero["x"])
	var hy: int = int(hero["y"])

	if target_mode == "single_minion":
		for m in gs.minions:
			var mpos := Vector2i(int(m["x"]), int(m["y"]))
			if max_r <= 0 or manhattan_dist(Vector2i(hx, hy), mpos) <= max_r:
				tiles[mpos] = true
		return tiles

	if target_mode == "minion_command":
		var sel_m_uid: String = str(gs.pending_skill.get("minion_uid", ""))
		if sel_m_uid.is_empty():
			for m in gs.minions:
				tiles[Vector2i(int(m["x"]), int(m["y"]))] = true
		else:
			var minion: Dictionary = gs.get_minion_by_uid(sel_m_uid)
			if not minion.is_empty():
				var mpos := Vector2i(int(minion["x"]), int(minion["y"]))
				var eff_r: int = maxi(1, int(minion.get("attack_range", 1))) + 2
				for e in gs.get_living_enemies():
					var epos := Vector2i(int(e["x"]), int(e["y"]))
					if manhattan_dist(mpos, epos) <= eff_r:
						tiles[epos] = true
		return tiles

	if max_r <= 0:
		return tiles

	for gy in range(maxi(0, hy - max_r), mini(gs.grid_h - 1, hy + max_r) + 1):
		for gx in range(maxi(0, hx - max_r), mini(gs.grid_w - 1, hx + max_r) + 1):
			var d: int = manhattan_dist(Vector2i(hx, hy), Vector2i(gx, gy))
			if d > max_r or not is_tile_walkable(gs, gx, gy):
				continue
			if target_mode == "empty_tile":
				if d == 0 or is_tile_occupied(gs, gx, gy):
					continue
			tiles[Vector2i(gx, gy)] = true
	return tiles


static func get_aoe_preview_tiles(gs: Node, hovered: Vector2i, hero: Dictionary, skill: Dictionary) -> Dictionary:
	var tiles: Dictionary = {}
	if hovered.x < 0 or hovered.y < 0 or hero.is_empty() or skill.is_empty():
		return tiles

	var hx: int = int(hero["x"])
	var hy: int = int(hero["y"])
	var target_mode: String = str(skill.get("target", ""))

	if target_mode == "tile_aoe":
		var max_r: int = int(skill.get("range", 3))
		if manhattan_dist(Vector2i(hx, hy), hovered) > max_r:
			return tiles
		var rad: int = int(skill.get("aoe_radius", 1))
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var tx: int = hovered.x + dx
				var ty: int = hovered.y + dy
				if is_tile_walkable(gs, tx, ty):
					tiles[Vector2i(tx, ty)] = true
	elif target_mode == "single_minion":
		var valid_minions := get_skill_range_tiles(gs, hero, skill)
		if valid_minions.has(hovered):
			var rad: int = int(skill.get("aoe_radius", 2))
			for dy in range(-rad, rad + 1):
				for dx in range(-rad, rad + 1):
					var tx: int = hovered.x + dx
					var ty: int = hovered.y + dy
					if is_tile_walkable(gs, tx, ty):
						tiles[Vector2i(tx, ty)] = true
	elif target_mode == "minion_command":
		var valid_targets := get_skill_range_tiles(gs, hero, skill)
		if valid_targets.has(hovered):
			tiles[hovered] = true
	elif target_mode == "empty_tile":
		var max_r: int = int(skill.get("range", 3))
		var d: int = manhattan_dist(Vector2i(hx, hy), hovered)
		if d >= 1 and d <= max_r and is_tile_walkable(gs, hovered.x, hovered.y) and not is_tile_occupied(gs, hovered.x, hovered.y):
			tiles[hovered] = true
	elif target_mode == "single_enemy" or target_mode == "single_ally":
		var max_r: int = int(skill.get("range", 1))
		if manhattan_dist(Vector2i(hx, hy), hovered) <= max_r:
			tiles[hovered] = true

	return tiles


static func update_visibility(gs: Node) -> void:
	if gs.floor_data.is_empty() or gs.grid_rows.is_empty():
		return
	var radius: int = int(gs.floor_data.get("vision_radius", 5))
	gs.visible_tiles.clear()

	for hero in gs.get_living_heroes():
		var cx: int = int(hero["x"])
		var cy: int = int(hero["y"])
		for gy in range(maxi(0, cy - radius), mini(gs.grid_h - 1, cy + radius) + 1):
			for gx in range(maxi(0, cx - radius), mini(gs.grid_w - 1, cx + radius) + 1):
				var dx: float = float(gx - cx)
				var dy: float = float(gy - cy)
				if sqrt(dx * dx + dy * dy) <= float(radius) + 0.45:
					var pt := Vector2i(gx, gy)
					gs.visible_tiles[pt] = true
					gs.explored_tiles[pt] = true

	if gs.mode == "combat" and gs.active_encounter.has("bounds"):
		var b: Dictionary = gs.active_encounter["bounds"]
		for gy in range(maxi(0, int(b["y1"]) - 1), mini(gs.grid_h - 1, int(b["y2"]) + 1) + 1):
			for gx in range(maxi(0, int(b["x1"]) - 1), mini(gs.grid_w - 1, int(b["x2"]) + 1) + 1):
				var pt := Vector2i(gx, gy)
				gs.visible_tiles[pt] = true
				gs.explored_tiles[pt] = true
