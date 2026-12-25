class_name MainHUD
extends CanvasLayer
## Dark-fantasy Broadcast HUD & Modal controller for Cryptfall (Godot 4).
## Programmatically builds responsive desktop/Steam UI bound to GameState signals and CombatManager actions.

@export var combat_manager_path: NodePath

var combat_manager: CombatManager

# Top HUD elements
var mode_badge: Label
var viewers_label: Label
var phase_labels: Dictionary = {}
var progress_box: HBoxContainer
var relic_tray: HBoxContainer

# Sidebar elements
var party_list: VBoxContainer
var enemy_list: VBoxContainer
var enemy_header: Label
var log_box: RichTextLabel

# Bottom command bar elements
var hero_tabs: HBoxContainer
var ap_badge: Label
var active_info_label: Label
var action_content: HBoxContainer
var end_turn_btn: Button
var cancel_btn: Button

# Toast & Modals
var toast_panel: PanelContainer
var toast_title: Label
var toast_desc: Label
var toast_bonus: Label
var _toast_seq: int = 0

var modal_backdrop: ColorRect
var modal_card: PanelContainer
var modal_title: Label
var modal_subtitle: Label
var modal_body: VBoxContainer
var modal_footer: HBoxContainer

var _squad_draft: Array = []


func _ready() -> void:
	if combat_manager_path != NodePath():
		combat_manager = get_node_or_null(combat_manager_path) as CombatManager
	if combat_manager == null and get_parent() != null:
		combat_manager = get_parent().get_node_or_null("CombatManager") as CombatManager

	_build_ui()

	GameState.state_changed.connect(_refresh_all)
	GameState.log_added.connect(_on_log_added)
	GameState.achievement_unlocked.connect(_on_achievement_unlocked)
	GameState.reward_modal_requested.connect(_open_reward_modal)
	GameState.level_up_modal_requested.connect(_open_level_up_modal)
	GameState.outcome_modal_requested.connect(_open_outcome_modal)

	_rebuild_log_from_history()
	_refresh_all()


# ==============================================================================
# STYLE HELPERS
# ==============================================================================

func _make_box_style(bg: Color, border: Color = Color("#2d3648"), radius: int = 6, border_w: int = 1, pad_x: int = 10, pad_y: int = 7) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _style_button(btn: Button, bg: Color, border: Color, text_col: Color = Color("#e8edf5")) -> void:
	btn.add_theme_stylebox_override("normal", _make_box_style(bg, border, 5, 1, 10, 6))
	btn.add_theme_stylebox_override("hover", _make_box_style(bg.lightened(0.12), border.lightened(0.2), 5, 1, 10, 6))
	btn.add_theme_stylebox_override("pressed", _make_box_style(bg.darkened(0.12), border, 5, 1, 10, 6))
	btn.add_theme_stylebox_override("disabled", _make_box_style(Color("#151923"), Color("#232938"), 5, 1, 10, 6))
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_disabled_color", Color("#5e697d"))


func _rarity_color(rarity: String) -> Color:
	match rarity:
		"Epic":
			return Color("#e58942")
		"Rare":
			return Color("#6bb5e8")
		"Uncommon":
			return Color("#52b788")
		_:
			return Color("#9aa6bc")


# ==============================================================================
# UI TREE CONSTRUCTION
# ==============================================================================

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 1. Top Broadcast Bar
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 46
	top_bar.add_theme_stylebox_override("panel", _make_box_style(Color(0.06, 0.08, 0.12, 0.94), Color("#2c3446"), 0, 1, 12, 6))
	root.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 12)
	top_bar.add_child(top_h)

	var title_lbl := Label.new()
	title_lbl.text = "CRYPTFALL"
	title_lbl.add_theme_color_override("font_color", Color("#f0c965"))
	title_lbl.add_theme_font_size_override("font_size", 17)
	top_h.add_child(title_lbl)

	mode_badge = Label.new()
	mode_badge.text = "EXPLORATION"
	mode_badge.add_theme_color_override("font_color", Color("#7eb2a8"))
	mode_badge.add_theme_font_size_override("font_size", 13)
	top_h.add_child(mode_badge)

	viewers_label = Label.new()
	viewers_label.text = "LIVE • 420 Viewers"
	viewers_label.add_theme_color_override("font_color", Color("#e57642"))
	viewers_label.add_theme_font_size_override("font_size", 13)
	top_h.add_child(viewers_label)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_h.add_child(spacer)

	var phase_row := HBoxContainer.new()
	phase_row.add_theme_constant_override("separation", 6)
	top_h.add_child(phase_row)
	for ph in ["UPKEEP", "PLAYER", "MINION", "ENEMY"]:
		var p_lbl := Label.new()
		p_lbl.text = " %s " % ph
		p_lbl.add_theme_font_size_override("font_size", 11)
		phase_row.add_child(p_lbl)
		phase_labels[ph] = p_lbl

	var squad_btn := Button.new()
	squad_btn.text = "Squad (1-3)"
	_style_button(squad_btn, Color("#1c2433"), Color("#4b5a78"))
	squad_btn.pressed.connect(_open_squad_modal)
	top_h.add_child(squad_btn)

	var restart_btn := Button.new()
	restart_btn.text = "Restart"
	_style_button(restart_btn, Color("#2b1b1d"), Color("#7c3b38"), Color("#f2a29b"))
	restart_btn.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.start_new_run()
	)
	top_h.add_child(restart_btn)

	# 2. Sub-bar (Dungeon Progress + Relic Tray)
	var sub_bar := PanelContainer.new()
	sub_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	sub_bar.offset_top = 46
	sub_bar.offset_bottom = 82
	sub_bar.add_theme_stylebox_override("panel", _make_box_style(Color(0.08, 0.10, 0.15, 0.90), Color("#242b3a"), 0, 1, 12, 4))
	root.add_child(sub_bar)

	var sub_h := HBoxContainer.new()
	sub_h.add_theme_constant_override("separation", 16)
	sub_bar.add_child(sub_h)

	progress_box = HBoxContainer.new()
	progress_box.add_theme_constant_override("separation", 8)
	sub_h.add_child(progress_box)

	var sub_spacer := Control.new()
	sub_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_h.add_child(sub_spacer)

	var relic_lbl := Label.new()
	relic_lbl.text = "Relics:"
	relic_lbl.add_theme_color_override("font_color", Color("#9aa6bc"))
	relic_lbl.add_theme_font_size_override("font_size", 12)
	sub_h.add_child(relic_lbl)

	relic_tray = HBoxContainer.new()
	relic_tray.add_theme_constant_override("separation", 6)
	sub_h.add_child(relic_tray)

	# 3. Right Sidebar (Squad, Enemy Intents, Broadcast Log)
	var side_panel := PanelContainer.new()
	side_panel.anchor_left = 1.0
	side_panel.anchor_right = 1.0
	side_panel.anchor_top = 0.0
	side_panel.anchor_bottom = 1.0
	side_panel.offset_left = -336
	side_panel.offset_top = 88
	side_panel.offset_right = -8
	side_panel.offset_bottom = -168
	side_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.07, 0.09, 0.14, 0.92), Color("#2c3446"), 8, 1, 10, 10))
	root.add_child(side_panel)

	var side_v := VBoxContainer.new()
	side_v.add_theme_constant_override("separation", 8)
	side_panel.add_child(side_v)

	var squad_hdr := Label.new()
	squad_hdr.text = "CRAWLER SQUAD"
	squad_hdr.add_theme_color_override("font_color", Color("#d6a24a"))
	squad_hdr.add_theme_font_size_override("font_size", 12)
	side_v.add_child(squad_hdr)

	var party_scroll := ScrollContainer.new()
	party_scroll.custom_minimum_size = Vector2(0, 150)
	party_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_v.add_child(party_scroll)

	party_list = VBoxContainer.new()
	party_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_list.add_theme_constant_override("separation", 6)
	party_scroll.add_child(party_list)

	enemy_header = Label.new()
	enemy_header.text = "FLOOR RECON"
	enemy_header.add_theme_color_override("font_color", Color("#e05a47"))
	enemy_header.add_theme_font_size_override("font_size", 12)
	side_v.add_child(enemy_header)

	var enemy_scroll := ScrollContainer.new()
	enemy_scroll.custom_minimum_size = Vector2(0, 115)
	enemy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_v.add_child(enemy_scroll)

	enemy_list = VBoxContainer.new()
	enemy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_list.add_theme_constant_override("separation", 5)
	enemy_scroll.add_child(enemy_list)

	var log_hdr := Label.new()
	log_hdr.text = "BROADCAST LOG"
	log_hdr.add_theme_color_override("font_color", Color("#7eb2a8"))
	log_hdr.add_theme_font_size_override("font_size", 11)
	side_v.add_child(log_hdr)

	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.custom_minimum_size = Vector2(0, 110)
	log_box.add_theme_font_size_override("normal_font_size", 11)
	side_v.add_child(log_box)

	# 4. Bottom Command Bar
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_left = 8
	bottom_panel.offset_right = -8
	bottom_panel.offset_top = -160
	bottom_panel.offset_bottom = -8
	bottom_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.07, 0.09, 0.14, 0.94), Color("#364157"), 8, 1, 12, 8))
	root.add_child(bottom_panel)

	var bottom_v := VBoxContainer.new()
	bottom_v.add_theme_constant_override("separation", 6)
	bottom_panel.add_child(bottom_v)

	var bottom_top := HBoxContainer.new()
	bottom_top.add_theme_constant_override("separation", 10)
	bottom_v.add_child(bottom_top)

	ap_badge = Label.new()
	ap_badge.text = "AP 4/4"
	ap_badge.add_theme_color_override("font_color", Color("#f6cf78"))
	ap_badge.add_theme_font_size_override("font_size", 14)
	bottom_top.add_child(ap_badge)

	hero_tabs = HBoxContainer.new()
	hero_tabs.add_theme_constant_override("separation", 6)
	bottom_top.add_child(hero_tabs)

	active_info_label = Label.new()
	active_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	active_info_label.add_theme_color_override("font_color", Color("#9aa6bc"))
	active_info_label.add_theme_font_size_override("font_size", 11)
	bottom_top.add_child(active_info_label)

	cancel_btn = Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.visible = false
	_style_button(cancel_btn, Color("#2a2220"), Color("#8c584a"))
	cancel_btn.pressed.connect(func() -> void:
		if combat_manager != null:
			combat_manager.cancel_pending_skill()
	)
	bottom_top.add_child(cancel_btn)

	end_turn_btn = Button.new()
	end_turn_btn.text = "End Player Turn"
	_style_button(end_turn_btn, Color("#3a2812"), Color("#d6a24a"), Color("#f6d88b"))
	end_turn_btn.pressed.connect(func() -> void:
		if combat_manager != null:
			combat_manager.end_player_turn()
	)
	bottom_top.add_child(end_turn_btn)

	action_content = HBoxContainer.new()
	action_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_content.add_theme_constant_override("separation", 8)
	bottom_v.add_child(action_content)

	# 5. System AI Achievement Toast
	toast_panel = PanelContainer.new()
	toast_panel.anchor_left = 0.5
	toast_panel.anchor_right = 0.5
	toast_panel.offset_left = -240
	toast_panel.offset_right = 240
	toast_panel.offset_top = 92
	toast_panel.offset_bottom = 172
	toast_panel.visible = false
	toast_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.11, 0.08, 0.05, 0.96), Color("#f0c965"), 8, 2, 14, 10))
	root.add_child(toast_panel)

	var toast_v := VBoxContainer.new()
	toast_panel.add_child(toast_v)
	toast_title = Label.new()
	toast_title.add_theme_color_override("font_color", Color("#f6cf78"))
	toast_title.add_theme_font_size_override("font_size", 14)
	toast_v.add_child(toast_title)
	toast_desc = Label.new()
	toast_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_desc.add_theme_color_override("font_color", Color("#e5e9f0"))
	toast_desc.add_theme_font_size_override("font_size", 12)
	toast_v.add_child(toast_desc)
	toast_bonus = Label.new()
	toast_bonus.add_theme_color_override("font_color", Color("#7eb2a8"))
	toast_bonus.add_theme_font_size_override("font_size", 11)
	toast_v.add_child(toast_bonus)

	# 6. Modal Overlay
	modal_backdrop = ColorRect.new()
	modal_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_backdrop.color = Color(0.02, 0.03, 0.05, 0.76)
	modal_backdrop.visible = false
	root.add_child(modal_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_backdrop.add_child(center)

	modal_card = PanelContainer.new()
	modal_card.custom_minimum_size = Vector2(760, 0)
	modal_card.add_theme_stylebox_override("panel", _make_box_style(Color("#111622"), Color("#d6a24a"), 10, 2, 18, 16))
	center.add_child(modal_card)

	var modal_v := VBoxContainer.new()
	modal_v.add_theme_constant_override("separation", 10)
	modal_card.add_child(modal_v)

	modal_title = Label.new()
	modal_title.add_theme_color_override("font_color", Color("#f6cf78"))
	modal_title.add_theme_font_size_override("font_size", 18)
	modal_v.add_child(modal_title)

	modal_subtitle = Label.new()
	modal_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	modal_subtitle.add_theme_color_override("font_color", Color("#aeb8cb"))
	modal_subtitle.add_theme_font_size_override("font_size", 12)
	modal_v.add_child(modal_subtitle)

	modal_body = VBoxContainer.new()
	modal_body.add_theme_constant_override("separation", 8)
	modal_v.add_child(modal_body)

	modal_footer = HBoxContainer.new()
	modal_footer.alignment = BoxContainer.ALIGNMENT_END
	modal_footer.add_theme_constant_override("separation", 10)
	modal_v.add_child(modal_footer)


# ==============================================================================
# LIVE HUD RENDERING
# ==============================================================================

func _clear_children(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


func _refresh_all() -> void:
	if mode_badge == null:
		return

	if GameState.mode == "combat":
		mode_badge.text = "GRID COMBAT • Turn %d" % GameState.turn
		mode_badge.add_theme_color_override("font_color", Color("#f28479"))
	else:
		mode_badge.text = "FREE EXPLORATION • %s" % str(GameState.floor_data.get("name", "Floor 1"))
		mode_badge.add_theme_color_override("font_color", Color("#7eb2a8"))

	viewers_label.text = "LIVE • %d Viewers" % GameState.viewers

	for ph in phase_labels.keys():
		var lbl: Label = phase_labels[ph]
		var active_ph: bool = (GameState.mode == "combat" and GameState.phase == ph)
		lbl.add_theme_color_override("font_color", Color("#f6cf78") if active_ph else Color("#5e697d"))

	_refresh_progress_and_relics()
	_refresh_party_sidebar()
	_refresh_enemy_sidebar()
	_refresh_bottom_bar()


func _refresh_progress_and_relics() -> void:
	_clear_children(progress_box)
	var encounters: Array = GameState.floor_data.get("encounters", [])
	for idx in range(encounters.size()):
		var enc: Dictionary = encounters[idx]
		var eid: String = str(enc["id"])
		var cleared: bool = GameState.cleared_encounters.has(eid)
		var is_active: bool = (GameState.mode == "combat" and str(GameState.active_encounter.get("id", "")) == eid)
		var lbl := Label.new()
		lbl.text = "%d. %s%s" % [idx + 1, enc["name"], " [OK]" if cleared else (" [LIVE]" if is_active else "")]
		lbl.add_theme_font_size_override("font_size", 11)
		var col := Color("#52b788") if cleared else (Color("#f6cf78") if is_active else Color("#8f9cb3"))
		lbl.add_theme_color_override("font_color", col)
		progress_box.add_child(lbl)
		if idx < encounters.size() - 1:
			var sep := Label.new()
			sep.text = "->"
			sep.add_theme_color_override("font_color", Color("#4c566a"))
			progress_box.add_child(sep)

	_clear_children(relic_tray)
	if GameState.relics.is_empty():
		var none_lbl := Label.new()
		none_lbl.text = "None yet"
		none_lbl.add_theme_color_override("font_color", Color("#5e697d"))
		none_lbl.add_theme_font_size_override("font_size", 11)
		relic_tray.add_child(none_lbl)
	else:
		for relic in GameState.relics:
			var chip := Button.new()
			chip.text = str(relic["name"])
			chip.tooltip_text = str(relic.get("description", ""))
			_style_button(chip, Color("#1f2633"), Color("#b88a3c"), Color("#f6d88b"))
			chip.add_theme_font_size_override("font_size", 11)
			relic_tray.add_child(chip)


func _refresh_party_sidebar() -> void:
	_clear_children(party_list)
	for hero in GameState.heroes:
		var uid: String = str(hero["uid"])
		var is_active: bool = (uid == GameState.active_hero_uid)
		var alive: bool = int(hero["hp"]) > 0

		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var border := Color("#f0c965") if is_active else Color("#2f384d")
		var bg := Color("#1a2233") if is_active else Color("#121722")
		_style_button(btn, bg, border)

		var next_xp: int = GameState.get_next_level_threshold(int(hero["level"]))
		var xp_str: String = "%d/%d XP" % [int(hero["xp"]), next_xp] if next_xp > 0 else "MAX"
		var blk_str: String = "  Blk:%d" % int(hero["block"]) if int(hero["block"]) > 0 else ""

		var top_tags: Array[String] = []
		if combat_manager != null:
			for pair in combat_manager.evo.get_hero_top_tags(hero, 3):
				top_tags.append("%s x%d" % [pair[0], pair[1]])

		var pet_names: Array[String] = []
		for m in GameState.minions:
			if str(m.get("owner_uid", "")) == uid:
				pet_names.append("%s(%d)" % [m["name"], GameState.get_effective_minion_attack(m)])

		var lines: Array[String] = [
			"%s  Lv.%d  (%s)" % [hero["name"], int(hero["level"]), xp_str],
			"HP %d/%d%s%s" % [int(hero["hp"]), int(hero["max_hp"]), blk_str, "  [FALLEN]" if not alive else ""]
		]
		var st_parts: Array[String] = []
		for sk in hero.get("statuses", {}).keys():
			if int(hero["statuses"][sk]) > 0:
				st_parts.append("%s:%d" % [sk, int(hero["statuses"][sk])])
		if not st_parts.is_empty():
			lines.append("Status: %s" % ", ".join(st_parts))
		if not top_tags.is_empty():
			lines.append("Habits: %s" % ", ".join(top_tags))
		if not pet_names.is_empty():
			lines.append("Pets: %s" % ", ".join(pet_names))

		btn.text = "\n".join(lines)
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.select_active_hero(uid)
		)
		party_list.add_child(btn)


func _refresh_enemy_sidebar() -> void:
	_clear_children(enemy_list)
	var list: Array = GameState.enemies if GameState.mode == "combat" else GameState.get_ambient_floor_enemies()
	enemy_header.text = "ACTIVE ENEMIES" if GameState.mode == "combat" else "FLOOR RECON (%d foes)" % list.size()

	for enemy in list:
		if int(enemy.get("hp", 0)) <= 0:
			continue
		var euid: String = str(enemy["uid"])
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var is_boss: bool = bool(enemy.get("is_boss", false))
		_style_button(btn, Color("#211417") if is_boss else Color("#17141d"), Color("#d15648") if is_boss else Color("#3c2e39"))

		var res_list: Array = enemy.get("resistances", [])
		var res_str: String = "  Res:[%s]" % ", ".join(res_list) if not res_list.is_empty() else ""
		var blk_str: String = "  Blk:%d" % int(enemy.get("block", 0)) if int(enemy.get("block", 0)) > 0 else ""
		var lines: Array[String] = [
			"%s%s  HP %d/%d%s%s" % [enemy["name"], " [BOSS]" if is_boss else "", int(enemy["hp"]), int(enemy["max_hp"]), blk_str, res_str]
		]
		var intent: Dictionary = enemy.get("telegraphed_intent", {})
		if not intent.is_empty():
			lines.append("Intent: %s (%s)" % [intent["name"], intent.get("summary", "")])
		var st_parts: Array[String] = []
		for sk in enemy.get("statuses", {}).keys():
			if int(enemy["statuses"][sk]) > 0:
				st_parts.append("%s:%d" % [sk, int(enemy["statuses"][sk])])
		if not st_parts.is_empty():
			lines.append("Status: %s" % ", ".join(st_parts))

		btn.text = "\n".join(lines)
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(func() -> void:
			if combat_manager != null and GameState.mode == "combat":
				combat_manager.handle_enemy_target_click(euid)
		)
		enemy_list.add_child(btn)


func _refresh_bottom_bar() -> void:
	ap_badge.text = "AP %d/%d" % [GameState.ap, GameState.base_ap]
	ap_badge.visible = (GameState.mode == "combat")
	end_turn_btn.visible = (GameState.mode == "combat")
	end_turn_btn.disabled = (GameState.phase != "PLAYER" or GameState.is_busy or GameState.outcome != "")
	cancel_btn.visible = (GameState.mode == "combat" and not GameState.pending_skill.is_empty())

	_clear_children(hero_tabs)
	for hero in GameState.heroes:
		var uid: String = str(hero["uid"])
		var btn := Button.new()
		btn.text = "%s" % hero["name"]
		btn.disabled = int(hero["hp"]) <= 0
		var active: bool = (uid == GameState.active_hero_uid)
		_style_button(btn, Color("#243047") if active else Color("#151b26"), Color("#f0c965") if active else Color("#2f384d"))
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.select_active_hero(uid)
		)
		hero_tabs.add_child(btn)

	var active_hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
	if not active_hero.is_empty():
		var step_str: String = "Free Step Ready" if not bool(active_hero.get("free_move_used", false)) else "Dash (1 AP)"
		var pas: Dictionary = active_hero.get("passive", {})
		active_info_label.text = "%s • Passive: %s (%s)" % [step_str, pas.get("name", ""), pas.get("description", "")]
	else:
		active_info_label.text = ""

	_clear_children(action_content)

	if GameState.mode == "explore":
		var dpad := HBoxContainer.new()
		dpad.add_theme_constant_override("separation", 6)
		action_content.add_child(dpad)
		for dir_info in [["W (Up)", Vector2i(0, -1)], ["S (Down)", Vector2i(0, 1)], ["A (Left)", Vector2i(-1, 0)], ["D (Right)", Vector2i(1, 0)]]:
			var b := Button.new()
			b.text = str(dir_info[0])
			var dvec: Vector2i = dir_info[1]
			_style_button(b, Color("#1a2530"), Color("#567a74"))
			b.pressed.connect(func() -> void:
				if combat_manager != null:
					combat_manager.step_exploration(dvec.x, dvec.y)
			)
			dpad.add_child(b)

		var hint := Label.new()
		hint.text = "Use WASD / Arrow Keys or click any explored floor tile to walk. Inspect (!) kiosks, open Bronze Sponsor Boxes, and engage room encounters."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.add_theme_color_override("font_color", Color("#9aa6bc"))
		hint.add_theme_font_size_override("font_size", 12)
		action_content.add_child(hint)
		return

	# Combat Mode: Skill Cards + Variant Toggle
	if active_hero.is_empty():
		return

	var h_uid: String = str(active_hero["uid"])
	for sid in active_hero.get("skills", []):
		var skill_id: String = str(sid)
		var eff := SkillInterpreter.get_effective_skill(DataLoader, active_hero, skill_id)
		if eff.is_empty():
			continue
		var avail := combat_manager.get_skill_availability(active_hero, eff) if combat_manager != null else {"usable": false, "reason": ""}
		var is_armed: bool = (str(GameState.pending_skill.get("hero_uid", "")) == h_uid and str(GameState.pending_skill.get("skill_id", "")) == skill_id)

		var col_box := VBoxContainer.new()
		col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_box.add_theme_constant_override("separation", 3)
		action_content.add_child(col_box)

		var sk_btn := Button.new()
		sk_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sk_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sk_btn.disabled = not bool(avail["usable"])
		var tag_str: String = ", ".join(eff.get("tags", []))
		var rng_val: int = int(eff.get("range", 0))
		var rng_str: String = "Rng %d" % rng_val if rng_val > 0 else str(GameState.TARGET_LABELS.get(eff.get("target", ""), eff.get("target", "")))
		sk_btn.text = "%s%s  [%d AP | %s]\n%s\nTags: %s%s" % [
			eff["name"],
			" ★" if bool(eff.get("is_variant", false)) else "",
			int(eff.get("ap_cost", 1)),
			rng_str,
			str(eff.get("description", "")),
			tag_str,
			"" if bool(avail["usable"]) else " (%s)" % avail["reason"]
		]
		sk_btn.add_theme_font_size_override("font_size", 11)
		var bg := Color("#362615") if is_armed else (Color("#1d2638") if bool(eff.get("is_variant", false)) else Color("#151c29"))
		var bd := Color("#f6cf78") if is_armed else (Color("#e58942") if bool(eff.get("is_variant", false)) else Color("#394660"))
		_style_button(sk_btn, bg, bd)
		sk_btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.handle_skill_button_click(h_uid, skill_id)
		)
		col_box.add_child(sk_btn)

		if active_hero["unlocked_variants"].has(skill_id):
			var is_v: bool = bool(active_hero["active_variants"].get(skill_id, false))
			var tgl := Button.new()
			tgl.text = "Switch to Base" if is_v else "Equip Variant"
			tgl.add_theme_font_size_override("font_size", 10)
			_style_button(tgl, Color("#281f14"), Color("#d6a24a"), Color("#f6d88b"))
			tgl.pressed.connect(func() -> void:
				if combat_manager != null:
					combat_manager.toggle_skill_variant(h_uid, skill_id)
			)
			col_box.add_child(tgl)


# ==============================================================================
# BROADCAST LOG & ACHIEVEMENT TOAST
# ==============================================================================

func _tone_hex(tone: String) -> String:
	match tone:
		"system": return "#f0c965"
		"broadcast": return "#f6cf78"
		"relic": return "#e5a942"
		"damage": return "#f5d79b"
		"enemy-hit": return "#f28479"
		"death": return "#e05a47"
		"heal": return "#52b788"
		"block": return "#6bb5e8"
		"status": return "#e57642"
		"summon": return "#a3d4cb"
		"ap": return "#8ad8a8"
		"phase": return "#8897b3"
		"muted": return "#6f7d96"
		_: return "#d2dae8"


func _rebuild_log_from_history() -> void:
	if log_box == null:
		return
	log_box.clear()
	for entry in GameState.log_history:
		_on_log_added(str(entry["message"]), str(entry["tone"]))


func _on_log_added(message: String, tone: String) -> void:
	if log_box == null:
		return
	log_box.append_text("[color=%s]%s[/color]\n" % [_tone_hex(tone), message])


func _on_achievement_unlocked(ach: Dictionary) -> void:
	if toast_panel == null:
		return
	_toast_seq += 1
	var seq: int = _toast_seq
	toast_title.text = str(ach.get("title", "NEW ACHIEVEMENT!"))
	toast_desc.text = str(ach.get("description", ""))
	toast_bonus.text = "+%d XP  •  +%d Viewers" % [int(ach.get("xp_bonus", 0)), int(ach.get("viewers_bonus", 0))]
	toast_panel.visible = true

	if is_inside_tree():
		await get_tree().create_timer(4.2).timeout
		if seq == _toast_seq and toast_panel != null:
			toast_panel.visible = false


# ==============================================================================
# MODALS (SPONSOR REWARD, 3-CHOICE LEVEL-UP DRAFT, SQUAD 1-3, OUTCOME)
# ==============================================================================

func _close_modal() -> void:
	if modal_backdrop != null:
		modal_backdrop.visible = false
	GameState.modal_open = false


func _open_reward_modal() -> void:
	_clear_children(modal_body)
	_clear_children(modal_footer)
	modal_title.text = "SPONSOR BOX & SPOILS"
	modal_subtitle.text = GameState.reward_reason

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	modal_body.add_child(row)

	for relic in GameState.reward_choices:
		var rid: String = str(relic["id"])
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(210, 120)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.text = "%s\n\n%s" % [relic["name"], relic.get("description", "")]
		_style_button(btn, Color("#1b2130"), Color("#b88a3c"), Color("#f6d88b"))
		btn.pressed.connect(func() -> void:
			_close_modal()
			if combat_manager != null:
				combat_manager.select_reward_relic(rid)
		)
		row.add_child(btn)

	var camp_btn := Button.new()
	camp_btn.text = "Rest at Campfire (Heal all heroes +40% Max HP)"
	_style_button(camp_btn, Color("#182c24"), Color("#52b788"), Color("#9ae6c0"))
	camp_btn.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.select_reward_campfire()
	)
	modal_footer.add_child(camp_btn)
	modal_backdrop.visible = true


func _open_level_up_modal(hero: Dictionary, choices: Array) -> void:
	_clear_children(modal_body)
	_clear_children(modal_footer)
	modal_title.text = "LEVEL %d ABILITY DRAFT — %s" % [int(hero["level"]), hero["name"]]

	var habit_parts: Array[String] = []
	if combat_manager != null:
		for pair in combat_manager.evo.get_hero_top_tags(hero, 4):
			habit_parts.append("%s x%d" % [pair[0], pair[1]])
	var habits_str: String = ", ".join(habit_parts) if not habit_parts.is_empty() else "Balanced Starter"
	modal_subtitle.text = "Combat Habits: %s  •  Choose 1 of 3 tag-weighted evolutions or new abilities:" % habits_str

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	modal_body.add_child(row)

	var h_uid: String = str(hero["uid"])
	for idx in range(choices.size()):
		var c: Dictionary = choices[idx]
		var rarity: String = str(c.get("rarity", "Common"))
		var rcol := _rarity_color(rarity)
		var chips: Array = c.get("bonus_chips", [])
		var chip_line: String = " | ".join(chips) if not chips.is_empty() else ""

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(225, 165)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "[%s] %s\n%s\n\n%s\n\n%s%s" % [
			rarity.to_upper(),
			c.get("category_label", "Upgrade"),
			c["name"],
			c.get("description", ""),
			c.get("reason", ""),
			("\n" + chip_line) if chip_line != "" else ""
		]
		btn.add_theme_font_size_override("font_size", 11)
		_style_button(btn, Color("#171d2b"), rcol, Color("#edf2fa"))
		var choice_i: int = idx
		btn.pressed.connect(func() -> void:
			_close_modal()
			if combat_manager != null:
				combat_manager.apply_level_up_choice(h_uid, choice_i)
		)
		row.add_child(btn)

	modal_backdrop.visible = true


func _open_squad_modal() -> void:
	_squad_draft = GameState.selected_party_ids.duplicate()
	GameState.modal_open = true
	_rebuild_squad_modal()
	modal_backdrop.visible = true


func _rebuild_squad_modal() -> void:
	_clear_children(modal_body)
	_clear_children(modal_footer)
	modal_title.text = "ASSEMBLE CRAWLER SQUAD (%d-%d CRAWLERS)" % [DataLoader.min_party_size, DataLoader.max_party_size]
	modal_subtitle.text = "Selected: %d/%d — Deploy solo or up to a 3-crawler squad." % [_squad_draft.size(), DataLoader.max_party_size]

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	modal_body.add_child(grid)

	for cls in DataLoader.classes_list:
		var cid: String = str(cls["id"])
		var picked: bool = _squad_draft.has(cid)
		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var pas: Dictionary = cls.get("passive", {})
		btn.text = "%s%s — %d HP | Move %d\n%s\nPassive: %s" % [
			"[X] " if picked else "[ ] ",
			cls["name"],
			int(cls["max_hp"]),
			int(cls.get("move_range", 3)),
			cls.get("title", ""),
			pas.get("description", "")
		]
		btn.add_theme_font_size_override("font_size", 11)
		_style_button(btn, Color("#242f42") if picked else Color("#141925"), Color("#f0c965") if picked else Color("#2f384d"))
		btn.pressed.connect(func() -> void:
			if _squad_draft.has(cid):
				if _squad_draft.size() > DataLoader.min_party_size:
					_squad_draft.erase(cid)
			elif _squad_draft.size() < DataLoader.max_party_size:
				_squad_draft.append(cid)
			_rebuild_squad_modal()
		)
		grid.add_child(btn)

	var cancel := Button.new()
	cancel.text = "Cancel"
	_style_button(cancel, Color("#1b2130"), Color("#4b5a78"))
	cancel.pressed.connect(_close_modal)
	modal_footer.add_child(cancel)

	var deploy := Button.new()
	deploy.text = "Deploy Squad"
	deploy.disabled = _squad_draft.size() < DataLoader.min_party_size
	_style_button(deploy, Color("#3a2812"), Color("#d6a24a"), Color("#f6d88b"))
	deploy.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.start_new_run(_squad_draft)
	)
	modal_footer.add_child(deploy)


func _open_outcome_modal(kind: String) -> void:
	_clear_children(modal_body)
	_clear_children(modal_footer)
	var is_win: bool = (kind == "victory")
	modal_title.text = "FLOOR 1 CLEARED — BROADCAST VICTORY!" if is_win else "BROADCAST TERMINATED — SQUAD DEFEATED"
	modal_subtitle.text = "The System AI applauds your ratings spike." if is_win else "Better luck on the next crawl, crawler."

	var stats := Label.new()
	stats.text = "Encounters Cleared: %d / %d\nTotal Combat Turns: %d\nRelics Collected: %d\nAchievements Unlocked: %d\nFinal Broadcast Viewers: %d" % [
		GameState.cleared_encounters.size(),
		GameState.floor_data.get("encounters", []).size(),
		GameState.total_turns,
		GameState.relics.size(),
		GameState.unlocked_achievements.size(),
		GameState.viewers
	]
	stats.add_theme_color_override("font_color", Color("#e5ebf5"))
	stats.add_theme_font_size_override("font_size", 13)
	modal_body.add_child(stats)

	var replay := Button.new()
	replay.text = "Start New Run"
	_style_button(replay, Color("#3a2812"), Color("#d6a24a"), Color("#f6d88b"))
	replay.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.start_new_run()
	)
	modal_footer.add_child(replay)
	modal_backdrop.visible = true
