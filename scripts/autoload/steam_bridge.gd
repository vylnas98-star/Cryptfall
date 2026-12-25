extends Node
## Autoload singleton (`SteamBridge`) — Steamworks achievement hook ready for GodotSteam GDExtension.
## Automatically forwards GameState.achievement_unlocked to Steam when running a Steam export,
## and cleanly no-ops in standard/headless Godot builds.

var steam_available: bool = false
var steam_initialized: bool = false
var _steam: Object = null


func _ready() -> void:
	GameState.achievement_unlocked.connect(_on_achievement_unlocked)
	if Engine.has_singleton("Steam"):
		_steam = Engine.get_singleton("Steam")
		steam_available = (_steam != null)
		if steam_available and _steam.has_method("steamInitEx"):
			var init_res: Variant = _steam.call("steamInitEx")
			steam_initialized = (init_res is Dictionary and int(init_res.get("status", 1)) == 0)


func _process(_delta: float) -> void:
	if steam_initialized and _steam != null and _steam.has_method("run_callbacks"):
		_steam.call("run_callbacks")


func _on_achievement_unlocked(ach: Dictionary) -> void:
	var ach_id: String = str(ach.get("id", ""))
	if ach_id.is_empty():
		return
	if steam_initialized and _steam != null:
		if _steam.has_method("setAchievement"):
			_steam.call("setAchievement", ach_id)
		if _steam.has_method("storeStats"):
			_steam.call("storeStats")
