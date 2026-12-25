extends Node
## Autoload singleton (`AudioManager`) — zero-external-asset procedural SFX synthesizer using AudioStreamGenerator.
## Listens to GameState.sfx_requested and GameState.achievement_unlocked; safely no-ops in headless mode.

var muted: bool = false
var _headless: bool = false
var _player: AudioStreamPlayer
var _gen: AudioStreamGenerator
var _playback: AudioStreamGeneratorPlayback


func _ready() -> void:
	_headless = (DisplayServer.get_name() == "headless")
	GameState.sfx_requested.connect(play_sfx)
	GameState.achievement_unlocked.connect(func(_ach: Dictionary) -> void: play_sfx("achievement"))

	if _headless:
		return

	_player = AudioStreamPlayer.new()
	_player.volume_db = -10.0
	_gen = AudioStreamGenerator.new()
	_gen.mix_rate = 22050.0
	_gen.buffer_length = 0.25
	_player.stream = _gen
	add_child(_player)


func toggle_mute() -> bool:
	muted = not muted
	return muted


func play_sfx(sfx_name: String) -> void:
	if muted or _headless or _player == null:
		return

	if not _player.playing:
		_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
	if _playback == null:
		return

	var sr: float = _gen.mix_rate
	var dur: float = 0.09
	var f_start: float = 440.0
	var f_end: float = 220.0
	var noise_mix: float = 0.0

	match sfx_name:
		"step":
			dur = 0.045
			f_start = 160.0
			f_end = 90.0
			noise_mix = 0.25
		"hit":
			dur = 0.11
			f_start = 240.0
			f_end = 85.0
			noise_mix = 0.45
		"heavy_hit":
			dur = 0.18
			f_start = 180.0
			f_end = 55.0
			noise_mix = 0.55
		"block":
			dur = 0.10
			f_start = 520.0
			f_end = 780.0
		"heal":
			dur = 0.16
			f_start = 420.0
			f_end = 680.0
		"summon":
			dur = 0.15
			f_start = 190.0
			f_end = 360.0
			noise_mix = 0.2
		"achievement":
			dur = 0.22
			f_start = 523.25
			f_end = 783.99
		"ui_click":
			dur = 0.04
			f_start = 620.0
			f_end = 480.0
		_:
			dur = 0.07
			f_start = 320.0
			f_end = 240.0

	var frames: int = mini(_playback.get_frames_available(), int(sr * dur))
	var phase: float = 0.0
	for i in range(frames):
		var t: float = float(i) / maxf(1.0, float(frames))
		var freq: float = lerpf(f_start, f_end, t)
		phase += TAU * freq / sr
		var env: float = (1.0 - t) * (1.0 - t)
		var tone: float = sin(phase) * (1.0 - noise_mix) + (randf() * 2.0 - 1.0) * noise_mix
		var sample: float = tone * env * 0.42
		_playback.push_frame(Vector2(sample, sample))
