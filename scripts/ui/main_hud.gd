class_name MainHUD
extends CanvasLayer
## Condensed Dark-Fantasy Broadcast HUD & Compact Combat Hotbar for Cryptfall (Godot 4).
## Keeps ~80% of the viewport open for the 2:1 isometric dungeon while providing crisp
## 1-6 ability hotkeys, Free Step status pips, toggleable Broadcast Log (L), Save/Load, and SFX toggle.

@export var combat_manager_path: NodePath

var combat_manager: CombatManager

# Condensed single top bar elements
var mode_badge: Label
var progress_box: HBoxContainer
var relic_tray: HBoxContainer
var viewers_label: Label
var phase_label: Label
var load_btn: Button
var sfx_btn: Button
var log_btn: Button

# Slim right panel (Squad & Active Enemies)
var party_list: VBoxContainer
var enemy_header: Label
var enemy_list: VBoxContainer

# Collapsible Broadcast Log Drawer (toggle with L)
var log_drawer: PanelContainer
var log_box: RichTextLabel

# Compact Bottom Combat Hotbar / Exploration Dock
var ap_badge: Label
var hero_tabs: HBoxContainer
var active_info_label: Label
var action_content: HBoxContainer
var end_turn_btn: Button
var cancel_btn: Button

# Floating Selected Ability Description Box (rendered directly above the selected/hovered skill)
var ability_desc_panel: PanelContainer
var ability_desc_title: Label
var ability_desc_body: Label
var ability_desc_meta: Label
var _hovered_skill_id: String = ""
var _skill_btn_map: Dictionary = {}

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
	GameState.stat_up_modal_requested.connect(_open_stat_up_modal)
	GameState.outcome_modal_requested.connect(_open_outcome_modal)
	GameState.log_toggle_requested.connect(_toggle_log_drawer)

	_rebuild_log_from_history()
	_refresh_all()


# ==============================================================================
# STYLE HELPERS
# ==============================================================================

func _make_box_style(bg: Color, border: Color = Color("#2d3648"), radius: int = 5, border_w: int = 1, pad_x: int = 8, pad_y: int = 5) -> StyleBoxFlat:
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
	btn.add_theme_stylebox_override("normal", _make_box_style(bg, border, 5, 1, 8, 4))
	btn.add_theme_stylebox_override("hover", _make_box_style(bg.lightened(0.12), border.lightened(0.22), 5, 1, 8, 4))
	btn.add_theme_stylebox_override("pressed", _make_box_style(bg.darkened(0.12), border, 5, 1, 8, 4))
	btn.add_theme_stylebox_override("disabled", _make_box_style(Color("#131720"), Color("#222836"), 5, 1, 8, 4))
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_disabled_color", Color("#556074"))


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
# CONDENSED UI CONSTRUCTION
# ==============================================================================

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 1. Single Slim Top Strip (38px tall)
	var top_bar := PanelContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_bottom = 38
	top_bar.add_theme_stylebox_override("panel", _make_box_style(Color(0.05, 0.07, 0.11, 0.92), Color("#2c3446"), 0, 1, 10, 4))
	root.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_h)

	var title_lbl := Label.new()
	title_lbl.text = "CRYPTFALL"
	title_lbl.add_theme_color_override("font_color", Color("#f0c965"))
	title_lbl.add_theme_font_size_override("font_size", 15)
	top_h.add_child(title_lbl)

	mode_badge = Label.new()
	mode_badge.text = "F1 EXPLORE"
	mode_badge.add_theme_color_override("font_color", Color("#7eb2a8"))
	mode_badge.add_theme_font_size_override("font_size", 11)
	top_h.add_child(mode_badge)

	progress_box = HBoxContainer.new()
	progress_box.add_theme_constant_override("separation", 5)
	top_h.add_child(progress_box)

	relic_tray = HBoxContainer.new()
	relic_tray.add_theme_constant_override("separation", 4)
	top_h.add_child(relic_tray)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_h.add_child(spacer)

	viewers_label = Label.new()
	viewers_label.text = "420"
	viewers_label.add_theme_color_override("font_color", Color("#e57642"))
	viewers_label.add_theme_font_size_override("font_size", 11)
	top_h.add_child(viewers_label)

	phase_label = Label.new()
	phase_label.text = "EXPLORE"
	phase_label.add_theme_color_override("font_color", Color("#f6cf78"))
	phase_label.add_theme_font_size_override("font_size", 11)
	top_h.add_child(phase_label)

	log_btn = Button.new()
	log_btn.text = "Log [L]"
	log_btn.add_theme_font_size_override("font_size", 11)
	_style_button(log_btn, Color("#171e2b"), Color("#3e4c66"))
	log_btn.pressed.connect(_toggle_log_drawer)
	top_h.add_child(log_btn)

	sfx_btn = Button.new()
	sfx_btn.text = "SFX"
	sfx_btn.add_theme_font_size_override("font_size", 11)
	_style_button(sfx_btn, Color("#171e2b"), Color("#3e4c66"))
	sfx_btn.pressed.connect(func() -> void:
		var muted := AudioManager.toggle_mute()
		sfx_btn.text = "Muted" if muted else "SFX"
	)
	top_h.add_child(sfx_btn)

	load_btn = Button.new()
	load_btn.text = "Load"
	load_btn.add_theme_font_size_override("font_size", 11)
	_style_button(load_btn, Color("#1a2623"), Color("#52b788"))
	load_btn.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.load_saved_run()
	)
	top_h.add_child(load_btn)

	var squad_btn := Button.new()
	squad_btn.text = "Squad"
	squad_btn.add_theme_font_size_override("font_size", 11)
	_style_button(squad_btn, Color("#1c2433"), Color("#4b5a78"))
	squad_btn.pressed.connect(_open_squad_modal)
	top_h.add_child(squad_btn)

	var restart_btn := Button.new()
	restart_btn.text = "Restart"
	restart_btn.add_theme_font_size_override("font_size", 11)
	_style_button(restart_btn, Color("#2b1b1d"), Color("#7c3b38"), Color("#f2a29b"))
	restart_btn.pressed.connect(func() -> void:
		_close_modal()
		if combat_manager != null:
			combat_manager.start_new_run()
	)
	top_h.add_child(restart_btn)

	# 2. Slim Right Panel (236px wide — Squad & Active Enemies only)
	var side_panel := PanelContainer.new()
	side_panel.anchor_left = 1.0
	side_panel.anchor_right = 1.0
	side_panel.anchor_top = 0.0
	side_panel.anchor_bottom = 1.0
	side_panel.offset_left = -242
	side_panel.offset_top = 44
	side_panel.offset_right = -6
	side_panel.offset_bottom = -102
	side_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.06, 0.08, 0.13, 0.86), Color("#283144"), 7, 1, 7, 7))
	root.add_child(side_panel)

	var side_v := VBoxContainer.new()
	side_v.add_theme_constant_override("separation", 6)
	side_panel.add_child(side_v)

	var squad_hdr := Label.new()
	squad_hdr.text = "SQUAD"
	squad_hdr.add_theme_color_override("font_color", Color("#d6a24a"))
	squad_hdr.add_theme_font_size_override("font_size", 11)
	side_v.add_child(squad_hdr)

	party_list = VBoxContainer.new()
	party_list.add_theme_constant_override("separation", 4)
	side_v.add_child(party_list)

	enemy_header = Label.new()
	enemy_header.text = "FOES"
	enemy_header.add_theme_color_override("font_color", Color("#e05a47"))
	enemy_header.add_theme_font_size_override("font_size", 11)
	side_v.add_child(enemy_header)

	var enemy_scroll := ScrollContainer.new()
	enemy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_v.add_child(enemy_scroll)

	enemy_list = VBoxContainer.new()
	enemy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enemy_list.add_theme_constant_override("separation", 4)
	enemy_scroll.add_child(enemy_list)

	# 3. Collapsible Broadcast Log Drawer (bottom-left, hidden by default)
	log_drawer = PanelContainer.new()
	log_drawer.anchor_left = 0.0
	log_drawer.anchor_right = 0.0
	log_drawer.anchor_top = 1.0
	log_drawer.anchor_bottom = 1.0
	log_drawer.offset_left = 8
	log_drawer.offset_right = 410
	log_drawer.offset_top = -280
	log_drawer.offset_bottom = -102
	log_drawer.visible = false
	log_drawer.add_theme_stylebox_override("panel", _make_box_style(Color(0.05, 0.07, 0.11, 0.94), Color("#384760"), 7, 1, 8, 6))
	root.add_child(log_drawer)

	var drawer_v := VBoxContainer.new()
	drawer_v.add_theme_constant_override("separation", 4)
	log_drawer.add_child(drawer_v)

	var log_hdr := Label.new()
	log_hdr.text = "BROADCAST LOG (Press L to hide)"
	log_hdr.add_theme_color_override("font_color", Color("#7eb2a8"))
	log_hdr.add_theme_font_size_override("font_size", 10)
	drawer_v.add_child(log_hdr)

	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_theme_font_size_override("normal_font_size", 11)
	drawer_v.add_child(log_box)

	# 4. Condensed Bottom Combat Hotbar / Explore Dock (90px tall)
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_left = 8
	bottom_panel.offset_right = -8
	bottom_panel.offset_top = -96
	bottom_panel.offset_bottom = -6
	bottom_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.06, 0.08, 0.13, 0.93), Color("#364157"), 7, 1, 10, 6))
	root.add_child(bottom_panel)

	var bottom_v := VBoxContainer.new()
	bottom_v.add_theme_constant_override("separation", 5)
	bottom_panel.add_child(bottom_v)

	var bottom_top := HBoxContainer.new()
	bottom_top.add_theme_constant_override("separation", 8)
	bottom_v.add_child(bottom_top)

	ap_badge = Label.new()
	ap_badge.text = "AP ◆◆◆◆ 4/4"
	ap_badge.add_theme_color_override("font_color", Color("#f6cf78"))
	ap_badge.add_theme_font_size_override("font_size", 13)
	bottom_top.add_child(ap_badge)

	hero_tabs = HBoxContainer.new()
	hero_tabs.add_theme_constant_override("separation", 5)
	bottom_top.add_child(hero_tabs)

	active_info_label = Label.new()
	active_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	active_info_label.clip_text = true
	active_info_label.add_theme_color_override("font_color", Color("#8e9bb2"))
	active_info_label.add_theme_font_size_override("font_size", 11)
	bottom_top.add_child(active_info_label)

	cancel_btn = Button.new()
	cancel_btn.text = "Cancel [Esc]"
	cancel_btn.visible = false
	cancel_btn.add_theme_font_size_override("font_size", 11)
	_style_button(cancel_btn, Color("#2a2220"), Color("#8c584a"))
	cancel_btn.pressed.connect(func() -> void:
		if combat_manager != null:
			combat_manager.cancel_pending_skill()
	)
	bottom_top.add_child(cancel_btn)

	end_turn_btn = Button.new()
	end_turn_btn.text = "End Turn [Space]"
	end_turn_btn.add_theme_font_size_override("font_size", 11)
	_style_button(end_turn_btn, Color("#3a2812"), Color("#d6a24a"), Color("#f6d88b"))
	end_turn_btn.pressed.connect(func() -> void:
		if combat_manager != null:
			combat_manager.end_player_turn()
	)
	bottom_top.add_child(end_turn_btn)

	action_content = HBoxContainer.new()
	action_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	action_content.add_theme_constant_override("separation", 6)
	bottom_v.add_child(action_content)

	# 4b. Floating Selected Ability Description Box (positioned directly above selected/hovered ability)
	ability_desc_panel = PanelContainer.new()
	ability_desc_panel.anchor_left = 0.0
	ability_desc_panel.anchor_right = 0.0
	ability_desc_panel.anchor_top = 1.0
	ability_desc_panel.anchor_bottom = 1.0
	ability_desc_panel.offset_left = 12
	ability_desc_panel.offset_right = 402
	ability_desc_panel.offset_top = -194
	ability_desc_panel.offset_bottom = -102
	ability_desc_panel.visible = false
	ability_desc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ability_desc_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.07, 0.09, 0.15, 0.96), Color("#f0c965"), 7, 2, 10, 7))
	root.add_child(ability_desc_panel)

	var desc_v := VBoxContainer.new()
	desc_v.add_theme_constant_override("separation", 3)
	desc_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ability_desc_panel.add_child(desc_v)

	ability_desc_title = Label.new()
	ability_desc_title.add_theme_color_override("font_color", Color("#f6cf78"))
	ability_desc_title.add_theme_font_size_override("font_size", 12)
	ability_desc_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_v.add_child(ability_desc_title)

	ability_desc_body = Label.new()
	ability_desc_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ability_desc_body.add_theme_color_override("font_color", Color("#e5ebf5"))
	ability_desc_body.add_theme_font_size_override("font_size", 11)
	ability_desc_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_v.add_child(ability_desc_body)

	ability_desc_meta = Label.new()
	ability_desc_meta.add_theme_color_override("font_color", Color("#7eb2a8"))
	ability_desc_meta.add_theme_font_size_override("font_size", 10)
	ability_desc_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_v.add_child(ability_desc_meta)

	# 5. System AI Achievement Toast
	toast_panel = PanelContainer.new()
	toast_panel.anchor_left = 0.5
	toast_panel.anchor_right = 0.5
	toast_panel.offset_left = -230
	toast_panel.offset_right = 230
	toast_panel.offset_top = 46
	toast_panel.offset_bottom = 122
	toast_panel.visible = false
	toast_panel.add_theme_stylebox_override("panel", _make_box_style(Color(0.11, 0.08, 0.05, 0.96), Color("#f0c965"), 8, 2, 12, 8))
	root.add_child(toast_panel)

	var toast_v := VBoxContainer.new()
	toast_panel.add_child(toast_v)
	toast_title = Label.new()
	toast_title.add_theme_color_override("font_color", Color("#f6cf78"))
	toast_title.add_theme_font_size_override("font_size", 13)
	toast_v.add_child(toast_title)
	toast_desc = Label.new()
	toast_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_desc.add_theme_color_override("font_color", Color("#e5e9f0"))
	toast_desc.add_theme_font_size_override("font_size", 11)
	toast_v.add_child(toast_desc)
	toast_bonus = Label.new()
	toast_bonus.add_theme_color_override("font_color", Color("#7eb2a8"))
	toast_bonus.add_theme_font_size_override("font_size", 10)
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
	modal_title.add_theme_font_size_override("font_size", 17)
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


func _toggle_log_drawer() -> void:
	if log_drawer != null:
		log_drawer.visible = not log_drawer.visible


func _refresh_all() -> void:
	if mode_badge == null:
		return

	var f_num: int = GameState.floor_index + 1
	if GameState.mode == "combat":
		mode_badge.text = "F%d COMBAT • T%d" % [f_num, GameState.turn]
		mode_badge.add_theme_color_override("font_color", Color("#f28479"))
		phase_label.text = GameState.phase
		phase_label.add_theme_color_override("font_color", Color("#f6cf78") if GameState.phase == "PLAYER" else Color("#9aa6bc"))
	else:
		mode_badge.text = "F%d EXPLORE" % f_num
		mode_badge.add_theme_color_override("font_color", Color("#7eb2a8"))
		phase_label.text = "STAIRS OPEN" if GameState.boss_defeated else "EXPLORE"
		phase_label.add_theme_color_override("font_color", Color("#f6cf78") if GameState.boss_defeated else Color("#7eb2a8"))

	viewers_label.text = "LIVE %d" % GameState.viewers
	load_btn.visible = (combat_manager != null and combat_manager.has_saved_run())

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
		lbl.text = "%d%s" % [idx + 1, "✓" if cleared else ("●" if is_active else "○")]
		lbl.tooltip_text = str(enc["name"])
		lbl.add_theme_font_size_override("font_size", 11)
		var col := Color("#52b788") if cleared else (Color("#f6cf78") if is_active else Color("#6e7b91"))
		lbl.add_theme_color_override("font_color", col)
		progress_box.add_child(lbl)

	_clear_children(relic_tray)
	for relic in GameState.relics:
		var chip := Button.new()
		chip.text = str(relic["name"]).substr(0, 11)
		chip.tooltip_text = "%s\n%s" % [relic["name"], relic.get("description", "")]
		_style_button(chip, Color("#1f2633"), Color("#b88a3c"), Color("#f6d88b"))
		chip.add_theme_font_size_override("font_size", 10)
		relic_tray.add_child(chip)


func _refresh_party_sidebar() -> void:
	_clear_children(party_list)
	for hero in GameState.heroes:
		var uid: String = str(hero["uid"])
		var is_active: bool = (uid == GameState.active_hero_uid)
		var alive: bool = int(hero["hp"]) > 0
		var has_free_step: bool = (GameState.mode == "combat" and alive and not bool(hero.get("free_move_used", false)))

		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var border := Color("#f0c965") if is_active else (Color("#448f6e") if has_free_step else Color("#2f384d"))
		var bg := Color("#1a2233") if is_active else Color("#111622")
		_style_button(btn, bg, border)

		var blk_str: String = " ⛨%d" % int(hero["block"]) if int(hero["block"]) > 0 else ""
		var step_tag: String = " ●Step" if has_free_step else ""
		var pet_cnt: int = 0
		for m in GameState.minions:
			if str(m.get("owner_uid", "")) == uid:
				pet_cnt += 1
		var pet_str: String = " ☠%d" % pet_cnt if pet_cnt > 0 else ""

		var st_parts: Array[String] = []
		for sk in hero.get("statuses", {}).keys():
			if int(hero["statuses"][sk]) > 0:
				st_parts.append("%s:%d" % [str(sk).substr(0, 3).to_upper(), int(hero["statuses"][sk])])
		var line2: String = "HP %d/%d%s%s%s" % [int(hero["hp"]), int(hero["max_hp"]), blk_str, pet_str, " [KO]" if not alive else ""]
		if not st_parts.is_empty():
			line2 += "  " + " ".join(st_parts)

		btn.text = "%s Lv%d%s\n%s" % [hero["name"], int(hero["level"]), step_tag, line2]
		var next_xp: int = GameState.get_next_level_threshold(int(hero["level"]))
		var xp_str: String = "%d/%d XP" % [int(hero["xp"]), next_xp] if next_xp > 0 else "MAX LV"
		var pas: Dictionary = hero.get("passive", {})
		btn.tooltip_text = "%s (%s)\nPassive: %s — %s" % [hero["name"], xp_str, pas.get("name", ""), pas.get("description", "")]
		btn.add_theme_font_size_override("font_size", 10)
		btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.select_active_hero(uid)
		)
		party_list.add_child(btn)


func _refresh_enemy_sidebar() -> void:
	_clear_children(enemy_list)
	if GameState.mode != "combat":
		var ambient: Array = GameState.get_ambient_floor_enemies()
		enemy_header.text = "FLOOR RECON (%d foes left)" % ambient.size()
		var hint := Label.new()
		hint.text = "Explore to engage room encounters.\nHover tiles to preview walk path."
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.add_theme_color_override("font_color", Color("#76849c"))
		hint.add_theme_font_size_override("font_size", 10)
		enemy_list.add_child(hint)
		return

	var list: Array = GameState.get_living_enemies()
	enemy_header.text = "ENEMIES (%d)" % list.size()

	for enemy in list:
		var euid: String = str(enemy["uid"])
		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var is_boss: bool = bool(enemy.get("is_boss", false))
		_style_button(btn, Color("#211417") if is_boss else Color("#16131c"), Color("#d15648") if is_boss else Color("#3c2e39"))

		var res_list: Array = enemy.get("resistances", [])
		var blk_str: String = " ⛨%d" % int(enemy.get("block", 0)) if int(enemy.get("block", 0)) > 0 else ""
		var intent: Dictionary = enemy.get("telegraphed_intent", {})
		var intent_str: String = "-> %s" % intent.get("summary", intent.get("name", "")) if not intent.is_empty() else ""
		var st_parts: Array[String] = []
		for sk in enemy.get("statuses", {}).keys():
			if int(enemy["statuses"][sk]) > 0:
				st_parts.append("%s:%d" % [str(sk).substr(0, 3).to_upper(), int(enemy["statuses"][sk])])
		var st_line: String = ("  " + " ".join(st_parts)) if not st_parts.is_empty() else ""

		btn.text = "%s  %d/%d%s\n%s%s" % [enemy["name"], int(enemy["hp"]), int(enemy["max_hp"]), blk_str, intent_str, st_line]
		btn.tooltip_text = "%s\nIntent: %s (%s)\nResistances: %s" % [
			enemy["name"],
			intent.get("name", "None"),
			intent.get("summary", ""),
			", ".join(res_list) if not res_list.is_empty() else "None"
		]
		btn.add_theme_font_size_override("font_size", 10)
		btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.handle_enemy_target_click(euid)
		)
		enemy_list.add_child(btn)


func _refresh_bottom_bar() -> void:
	var in_combat: bool = (GameState.mode == "combat")
	var pips: String = ""
	for i in range(GameState.base_ap):
		pips += "◆" if i < GameState.ap else "◇"
	if GameState.ap > GameState.base_ap:
		pips += "+%d" % (GameState.ap - GameState.base_ap)
	ap_badge.text = "AP %s (%d)" % [pips, GameState.ap]
	ap_badge.visible = in_combat
	end_turn_btn.visible = in_combat
	end_turn_btn.disabled = (GameState.phase != "PLAYER" or GameState.is_busy or GameState.outcome != "")
	cancel_btn.visible = (in_combat and not GameState.pending_skill.is_empty())

	_clear_children(hero_tabs)
	for hero in GameState.heroes:
		var uid: String = str(hero["uid"])
		var alive: bool = int(hero["hp"]) > 0
		var free_ok: bool = (in_combat and alive and not bool(hero.get("free_move_used", false)))
		var btn := Button.new()
		btn.text = "%s%s" % [str(hero["name"]).split(" ")[0], " ●" if free_ok else ""]
		btn.disabled = not alive
		var active: bool = (uid == GameState.active_hero_uid)
		_style_button(btn, Color("#243047") if active else Color("#141925"), Color("#f0c965") if active else (Color("#448f6e") if free_ok else Color("#2f384d")))
		btn.add_theme_font_size_override("font_size", 10)
		btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.select_active_hero(uid)
		)
		hero_tabs.add_child(btn)

	var active_hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
	if in_combat and not active_hero.is_empty():
		if not GameState.pending_skill.is_empty():
			var p_sk := SkillInterpreter.get_effective_skill(DataLoader, active_hero, str(GameState.pending_skill["skill_id"]))
			var t_mode: String = str(p_sk.get("target", ""))
			if t_mode == "minion_command":
				var m_uid: String = str(GameState.pending_skill.get("minion_uid", ""))
				if m_uid.is_empty():
					active_info_label.text = "%s — Step 1/2: Click a Skeleton to command (Esc to cancel)" % p_sk.get("name", "Command")
				else:
					var mn := GameState.get_minion_by_uid(m_uid)
					active_info_label.text = "%s — Step 2/2: Click an Enemy for %s to strike!" % [p_sk.get("name", "Command"), mn.get("name", "Skeleton")]
			elif t_mode == "single_minion":
				active_info_label.text = "%s — Click a friendly Skeleton to detonate in a 5x5 blast (Esc to cancel)" % p_sk.get("name", "Detonate")
			else:
				var t_lbl: String = str(GameState.TARGET_LABELS.get(t_mode, "Target"))
				active_info_label.text = "Targeting %s (%s) — Click highlighted tile or Esc to cancel" % [p_sk.get("name", "Skill"), t_lbl]
			active_info_label.add_theme_color_override("font_color", Color("#f6cf78"))
		else:
			var step_str: String = "Free Step READY (works at 0 AP!)" if not bool(active_hero.get("free_move_used", false)) else ("Dash: 1 AP" if GameState.ap >= 1 else "No move left")
			active_info_label.text = "%s  •  [1-6] Cast  •  [Tab] Next Hero" % step_str
			active_info_label.add_theme_color_override("font_color", Color("#52b788") if not bool(active_hero.get("free_move_used", false)) else Color("#8e9bb2"))
	else:
		active_info_label.text = "WASD / Click explored floor to move • Scroll to zoom"
		active_info_label.add_theme_color_override("font_color", Color("#8e9bb2"))

	_clear_children(action_content)
	_skill_btn_map.clear()

	if not in_combat:
		_hovered_skill_id = ""
		if ability_desc_panel != null:
			ability_desc_panel.visible = false
		var dpad := HBoxContainer.new()
		dpad.add_theme_constant_override("separation", 5)
		action_content.add_child(dpad)
		for dir_info in [["W", Vector2i(0, -1)], ["S", Vector2i(0, 1)], ["A", Vector2i(-1, 0)], ["D", Vector2i(1, 0)]]:
			var b := Button.new()
			b.text = str(dir_info[0])
			b.custom_minimum_size = Vector2(36, 0)
			var dvec: Vector2i = dir_info[1]
			_style_button(b, Color("#1a2530"), Color("#567a74"))
			b.pressed.connect(func() -> void:
				if combat_manager != null:
					combat_manager.step_exploration(dvec.x, dvec.y)
			)
			dpad.add_child(b)

		var hint := Label.new()
		hint.text = "%s — Inspect (!) kiosks, open Sponsor Boxes, clear encounters, then descend (>)." % str(GameState.floor_data.get("name", "Floor 1"))
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.clip_text = true
		hint.add_theme_color_override("font_color", Color("#9aa6bc"))
		hint.add_theme_font_size_override("font_size", 11)
		action_content.add_child(hint)
		return

	if active_hero.is_empty():
		if ability_desc_panel != null:
			ability_desc_panel.visible = false
		return

	# Compact Combat Ability Hotbar (1-6)
	var h_uid: String = str(active_hero["uid"])
	var skills: Array = active_hero.get("skills", [])
	for idx in range(skills.size()):
		var skill_id: String = str(skills[idx])
		var eff := SkillInterpreter.get_effective_skill(DataLoader, active_hero, skill_id)
		if eff.is_empty():
			continue
		var avail := combat_manager.get_skill_availability(active_hero, eff) if combat_manager != null else {"usable": false, "reason": ""}
		var is_armed: bool = (str(GameState.pending_skill.get("hero_uid", "")) == h_uid and str(GameState.pending_skill.get("skill_id", "")) == skill_id)

		var slot_box := HBoxContainer.new()
		slot_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot_box.add_theme_constant_override("separation", 3)
		action_content.add_child(slot_box)

		var sk_btn := Button.new()
		sk_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sk_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sk_btn.disabled = not bool(avail["usable"])

		var rng_val: int = int(eff.get("range", 0))
		var t_short: String = "Rng %d" % rng_val if rng_val > 0 else str(GameState.TARGET_LABELS.get(eff.get("target", ""), eff.get("target", "")))
		var status_suffix: String = "" if bool(avail["usable"]) else " • %s" % avail["reason"]
		sk_btn.text = "[%d] %s%s\n%d AP · %s%s" % [
			idx + 1,
			eff["name"],
			" ★" if bool(eff.get("is_variant", false)) else "",
			int(eff.get("ap_cost", 1)),
			t_short,
			status_suffix
		]
		sk_btn.tooltip_text = "%s (%d AP | %s)\n%s\nTags: %s" % [
			eff["name"],
			int(eff.get("ap_cost", 1)),
			t_short,
			str(eff.get("description", "")),
			", ".join(eff.get("tags", []))
		]
		sk_btn.add_theme_font_size_override("font_size", 11)
		var bg := Color("#362615") if is_armed else (Color("#1d2638") if bool(eff.get("is_variant", false)) else Color("#151c29"))
		var bd := Color("#f6cf78") if is_armed else (Color("#e58942") if bool(eff.get("is_variant", false)) else Color("#394660"))
		_style_button(sk_btn, bg, bd)
		sk_btn.pressed.connect(func() -> void:
			if combat_manager != null:
				combat_manager.handle_skill_button_click(h_uid, skill_id)
		)
		sk_btn.mouse_entered.connect(func() -> void:
			_hovered_skill_id = skill_id
			_refresh_ability_description_box()
		)
		sk_btn.mouse_exited.connect(func() -> void:
			if _hovered_skill_id == skill_id:
				_hovered_skill_id = ""
				_refresh_ability_description_box()
		)
		slot_box.add_child(sk_btn)
		_skill_btn_map[skill_id] = sk_btn

		if active_hero["unlocked_variants"].has(skill_id):
			var is_v: bool = bool(active_hero["active_variants"].get(skill_id, false))
			var tgl := Button.new()
			tgl.text = "★" if is_v else "☆"
			tgl.tooltip_text = "Switch to Base Skill" if is_v else "Equip Unlocked Variant"
			tgl.custom_minimum_size = Vector2(26, 0)
			tgl.add_theme_font_size_override("font_size", 12)
			_style_button(tgl, Color("#281f14"), Color("#d6a24a"), Color("#f6d88b"))
			tgl.pressed.connect(func() -> void:
				if combat_manager != null:
					combat_manager.toggle_skill_variant(h_uid, skill_id)
			)
			slot_box.add_child(tgl)

	_refresh_ability_description_box()


func _refresh_ability_description_box() -> void:
	if ability_desc_panel == null:
		return
	if GameState.mode != "combat" or GameState.modal_open:
		ability_desc_panel.visible = false
		return

	var shown_hero: Dictionary = {}
	var shown_sid: String = ""
	var is_armed: bool = false

	if not GameState.pending_skill.is_empty():
		shown_hero = GameState.get_hero_by_uid(str(GameState.pending_skill.get("hero_uid", "")))
		shown_sid = str(GameState.pending_skill.get("skill_id", ""))
		is_armed = true
	elif _hovered_skill_id != "":
		var active_hero := GameState.get_hero_by_uid(GameState.active_hero_uid)
		if not active_hero.is_empty() and active_hero.get("skills", []).has(_hovered_skill_id):
			shown_hero = active_hero
			shown_sid = _hovered_skill_id

	if shown_hero.is_empty() or shown_sid == "":
		ability_desc_panel.visible = false
		return

	var eff := SkillInterpreter.get_effective_skill(DataLoader, shown_hero, shown_sid)
	if eff.is_empty():
		ability_desc_panel.visible = false
		return

	var rng_val: int = int(eff.get("range", 0))
	var t_mode: String = str(eff.get("target", ""))
	var t_lbl: String = str(GameState.TARGET_LABELS.get(t_mode, t_mode))
	var cd_val: int = int(eff.get("cooldown", 0))
	var cd_str: String = "  •  CD %dt" % cd_val if cd_val > 0 else ""
	var rng_str: String = "Rng %d" % rng_val if rng_val > 0 else t_lbl
	var var_star: String = " ★" if bool(eff.get("is_variant", false)) else ""

	ability_desc_title.text = "%s%s  —  %d AP  •  %s%s" % [
		str(eff.get("name", shown_sid)),
		var_star,
		int(eff.get("ap_cost", 1)),
		rng_str,
		cd_str
	]

	var body_text: String = str(eff.get("description", ""))
	if is_armed:
		if t_mode == "minion_command":
			var m_uid: String = str(GameState.pending_skill.get("minion_uid", ""))
			if m_uid.is_empty():
				body_text += "\n▸ Step 1: Click a friendly Skeleton to issue the attack order."
			else:
				var mn := GameState.get_minion_by_uid(m_uid)
				body_text += "\n▸ Step 2: Click an Enemy for %s to strike!" % str(mn.get("name", "Skeleton"))
		elif t_mode == "single_minion":
			body_text += "\n▸ Click a friendly Skeleton to detonate it in a 5x5 blast."
		elif t_mode == "empty_tile":
			body_text += "\n▸ Click any highlighted empty tile in range to summon."

	ability_desc_body.text = body_text

	var tags_arr: Array = eff.get("tags", [])
	var tags_str: String = ", ".join(tags_arr) if not tags_arr.is_empty() else "none"
	ability_desc_meta.text = "Tags: %s%s" % [tags_str, "   •   ARMED (Esc to cancel)" if is_armed else ""]

	ability_desc_panel.visible = true
	call_deferred("_position_ability_desc_panel", shown_sid)


func _position_ability_desc_panel(skill_id: String) -> void:
	if ability_desc_panel == null or not ability_desc_panel.visible:
		return
	var panel_w: float = 390.0
	var vp_w: float = 1280.0
	if get_viewport() != null:
		vp_w = maxf(640.0, get_viewport().get_visible_rect().size.x)
	var max_left: float = maxf(12.0, vp_w - 252.0 - panel_w)
	var target_left: float = 12.0
	if _skill_btn_map.has(skill_id):
		var btn: Control = _skill_btn_map[skill_id]
		if is_instance_valid(btn) and btn.is_inside_tree():
			var rect := btn.get_global_rect()
			if rect.size.x > 0.0:
				target_left = clampf(rect.position.x + rect.size.x * 0.5 - panel_w * 0.5, 12.0, max_left)
	ability_desc_panel.offset_left = target_left
	ability_desc_panel.offset_right = target_left + panel_w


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
		await get_tree().create_timer(4.0).timeout
		if seq == _toast_seq and toast_panel != null:
			toast_panel.visible = false


# ==============================================================================
# MODALS (SPONSOR REWARD, 2-STAGE 1-OF-5 LEVEL-UP + STAT DRAFT, SQUAD 1-3, OUTCOME)
# ==============================================================================

func _close_modal() -> void:
	if modal_backdrop != null:
		modal_backdrop.visible = false
	GameState.modal_open = false


func _open_reward_modal() -> void:
	if ability_desc_panel != null:
		ability_desc_panel.visible = false
	modal_card.custom_minimum_size = Vector2(760, 0)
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
		btn.custom_minimum_size = Vector2(210, 115)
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
	if ability_desc_panel != null:
		ability_desc_panel.visible = false
	modal_card.custom_minimum_size = Vector2(960, 0)
	_clear_children(modal_body)
	_clear_children(modal_footer)
	modal_title.text = "LEVEL %d — STAGE 1/2: ABILITY DRAFT (%s)" % [int(hero["level"]), hero["name"]]

	var habit_parts: Array[String] = []
	if combat_manager != null:
		for pair in combat_manager.evo.get_hero_top_tags(hero, 4):
			habit_parts.append("%s x%d" % [pair[0], pair[1]])
	var habits_str: String = ", ".join(habit_parts) if not habit_parts.is_empty() else "Balanced Starter"
	modal_subtitle.text = "Habits: %s  •  Pick 1 of %d Abilities/Upgrades (Class-Weighted; Stat Increase follows next):" % [habits_str, choices.size()]

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	modal_body.add_child(grid)

	var h_uid: String = str(hero["uid"])
	for idx in range(choices.size()):
		var c: Dictionary = choices[idx]
		var rarity: String = str(c.get("rarity", "Common"))
		var rcol := _rarity_color(rarity)
		var chips: Array = c.get("bonus_chips", [])
		var chip_line: String = " | ".join(chips) if not chips.is_empty() else ""

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(290, 140)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "[%s] %s\n%s\n\n%s\n%s%s" % [
			rarity.to_upper(),
			c.get("category_label", "Ability Upgrade"),
			c["name"],
			c.get("description", ""),
			c.get("reason", ""),
			("\n" + chip_line) if chip_line != "" else ""
		]
		btn.add_theme_font_size_override("font_size", 11)
		var bg_col := Color("#1a2030") if not bool(c.get("is_cross_class", false)) else Color("#181f24")
		_style_button(btn, bg_col, rcol, Color("#edf2fa"))
		var choice_i: int = idx
		btn.pressed.connect(func() -> void:
			_close_modal()
			if combat_manager != null:
				combat_manager.apply_level_up_choice(h_uid, choice_i)
		)
		grid.add_child(btn)

	modal_backdrop.visible = true


func _open_stat_up_modal(hero: Dictionary, choices: Array) -> void:
	if ability_desc_panel != null:
		ability_desc_panel.visible = false
	modal_card.custom_minimum_size = Vector2(780, 0)
	_clear_children(modal_body)
	_clear_children(modal_footer)
	modal_title.text = "LEVEL %d — STAGE 2/2: STAT CONDITIONING (%s)" % [int(hero["level"]), hero["name"]]
	modal_subtitle.text = "Ability secured! Now choose 1 of %d permanent stat increases for %s:" % [choices.size(), hero["name"]]

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	modal_body.add_child(row)

	var h_uid: String = str(hero["uid"])
	for idx in range(choices.size()):
		var sc: Dictionary = choices[idx]
		var grants: Dictionary = sc.get("grants", {})
		var stat_tags: Array[String] = []
		if int(grants.get("hp_bonus", 0)) > 0:
			stat_tags.append("+%d Max HP" % int(grants["hp_bonus"]))
		if int(grants.get("power_bonus", 0)) > 0:
			stat_tags.append("+%d Power" % int(grants["power_bonus"]))
		if int(grants.get("move_bonus", 0)) > 0:
			stat_tags.append("+%d Move" % int(grants["move_bonus"]))
		if int(grants.get("start_block_bonus", 0)) > 0:
			stat_tags.append("+%d Start Block" % int(grants["start_block_bonus"]))

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(225, 132)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.text = "[STAT TRAINING]\n%s\n\n%s\n\n%s" % [
			str(sc.get("name", "Stat Boost")),
			str(sc.get("description", "")),
			" | ".join(stat_tags)
		]
		btn.add_theme_font_size_override("font_size", 11)
		_style_button(btn, Color("#152126"), Color("#52b788"), Color("#e8f5ef"))
		var choice_i: int = idx
		btn.pressed.connect(func() -> void:
			_close_modal()
			if combat_manager != null:
				combat_manager.apply_stat_up_choice(h_uid, choice_i)
		)
		row.add_child(btn)

	modal_backdrop.visible = true


func _open_squad_modal() -> void:
	if ability_desc_panel != null:
		ability_desc_panel.visible = false
	modal_card.custom_minimum_size = Vector2(760, 0)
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
	if ability_desc_panel != null:
		ability_desc_panel.visible = false
	modal_card.custom_minimum_size = Vector2(760, 0)
	_clear_children(modal_body)
	_clear_children(modal_footer)
	var is_win: bool = (kind == "victory")
	modal_title.text = "CRYPTFALL CONQUERED — BROADCAST VICTORY!" if is_win else "BROADCAST TERMINATED — SQUAD DEFEATED"
	modal_subtitle.text = "The System AI applauds your ratings spike." if is_win else "Better luck on the next crawl, crawler."

	var stats := Label.new()
	stats.text = "Floor Reached: %d / %d\nEncounters Cleared (Floor): %d / %d\nTotal Combat Turns: %d\nRelics Collected: %d\nAchievements Unlocked: %d\nFinal Broadcast Viewers: %d" % [
		GameState.floor_index + 1,
		DataLoader.floors.size(),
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
