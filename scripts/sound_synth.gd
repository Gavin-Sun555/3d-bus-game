class_name SoundSynth
extends Node

var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _mix_rate := 22050.0

var speed_mps := 0.0
var traction_effort := 0.0
var is_electric := false
var weather_rain_intensity := 0.0
var weather_rain_muffled := false
var muted := false
var _menu_silenced := true

enum TtsLang {
	BILINGUAL = 0,
	ZH_ONLY = 1,
	EN_ONLY = 2,
}

var master_volume := 0.85
var sfx_enabled := true
var sfx_volume := 0.85
var tts_enabled := true
var tts_volume := 85
var tts_lang_mode: int = TtsLang.BILINGUAL
var _zh_voice_id := ""
var _en_voice_id := ""

var _engine_phase := 0.0
var _rumble_phase := 0.0
var _horn_timer := -1.0
var _chime_timer := -1.0
var _hiss_timer := -1.0
var _click_timer := -1.0
var _noise_seed := 1337
var _rain_smooth := 0.0
var _rain_seed_l := 918273
var _rain_seed_r := 456789
var _rain_lp_l := 0.0
var _rain_lp_r := 0.0
var _rain_hp_l := 0.0
var _rain_hp_r := 0.0
var _rain_sub_l := 0.0
var _rain_sub_r := 0.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = _mix_rate
	gen.buffer_length = 0.08
	_player = AudioStreamPlayer.new()
	_player.stream = gen
	_player.volume_db = -7.0
	add_child(_player)
	_player.play()
	_player.stream_paused = _menu_silenced
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback

	var zh_v := DisplayServer.tts_get_voices_for_language("zh")
	if not zh_v.is_empty():
		_zh_voice_id = zh_v[0]
	var en_v := DisplayServer.tts_get_voices_for_language("en")
	if not en_v.is_empty():
		_en_voice_id = en_v[0]


func set_menu_silenced(silent: bool) -> void:
	_menu_silenced = silent
	if silent:
		speed_mps = 0.0
		traction_effort = 0.0
		_horn_timer = -1.0
		_chime_timer = -1.0
		_hiss_timer = -1.0
		_click_timer = -1.0
		_rain_smooth = 0.0
		if DisplayServer.get_name() != "headless":
			DisplayServer.tts_stop()
	if _player != null:
		_player.stream_paused = silent


func play_notch_click() -> void:
	if not _menu_silenced and sfx_enabled:
		_click_timer = 0.0


func play_horn() -> void:
	if not _menu_silenced and sfx_enabled:
		_horn_timer = 0.0


func play_door_chime() -> void:
	if not _menu_silenced and sfx_enabled:
		_chime_timer = 0.0


func play_air_brake_hiss() -> void:
	if not _menu_silenced and sfx_enabled:
		_hiss_timer = 0.0


func advance_distance(_ds: float) -> void:
	pass


func announce_station(zh_text: String, en_text: String = "") -> void:
	if _menu_silenced or muted or not tts_enabled or master_volume <= 0.01:
		return
	if DisplayServer.get_name() == "headless":
		return
	_chime_timer = 0.0
	var vol := clampi(int(round(master_volume * float(tts_volume))), 0, 100)
	if vol <= 0:
		return
	DisplayServer.tts_stop()
	var v_zh := _zh_voice_id if not _zh_voice_id.is_empty() else _en_voice_id
	var v_en := _en_voice_id if not _en_voice_id.is_empty() else v_zh
	if (tts_lang_mode == TtsLang.BILINGUAL or tts_lang_mode == TtsLang.ZH_ONLY) and not v_zh.is_empty() and not zh_text.is_empty():
		DisplayServer.tts_speak(zh_text, v_zh, vol, 1.0, 1.02, 0, false)
	if (tts_lang_mode == TtsLang.BILINGUAL or tts_lang_mode == TtsLang.EN_ONLY) and not v_en.is_empty() and not en_text.is_empty():
		DisplayServer.tts_speak(en_text, v_en, vol, 1.0, 1.0, 0, false)


func _process(_delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return

	var dt := 1.0 / _mix_rate
	var spd := absf(speed_mps)
	var spd_ratio := clampf(spd / 20.0, 0.0, 1.0)
	var gain := master_volume * sfx_volume
	var target_rain := clampf(weather_rain_intensity, 0.0, 1.0)
	var rain_lp_a := 0.19 if weather_rain_muffled else 0.36
	var rain_base_gain := 0.095 if weather_rain_muffled else 0.128

	# Bus powertrain frequency: electric whine vs low diesel engine rumble
	var eng_freq := (180.0 + spd * 24.0) if is_electric else (46.0 + spd * 5.2 + maxf(0.0, traction_effort) * 26.0)
	var eng_amp := (0.045 * spd_ratio) if is_electric else (0.042 + maxf(0.0, traction_effort) * 0.036)

	for _i in range(frames):
		if muted or _menu_silenced or not sfx_enabled or gain <= 0.005:
			_rain_smooth = 0.0
			_playback.push_frame(Vector2.ZERO)
			continue

		var sample := 0.0
		_engine_phase = fmod(_engine_phase + eng_freq * dt, 1.0)
		if is_electric:
			sample += (sin(_engine_phase * TAU) * 0.72 + sin(_engine_phase * TAU * 2.0) * 0.28) * eng_amp
		else:
			sample += (sin(_engine_phase * TAU) * 0.65 + sin(_engine_phase * TAU * 2.0) * 0.25 + sin(_engine_phase * TAU * 3.0) * 0.10) * eng_amp

		# Tire-on-asphalt road hum
		if spd_ratio > 0.02:
			_rumble_phase = fmod(_rumble_phase + (55.0 + spd * 2.4) * dt, 1.0)
			sample += sin(_rumble_phase * TAU) * spd_ratio * 0.026

		# Dual-tone bus air horn
		if _horn_timer >= 0.0:
			var env := clampf(1.0 - _horn_timer / 0.45, 0.0, 1.0)
			sample += (sin(_horn_timer * TAU * 340.0) * 0.55 + sin(_horn_timer * TAU * 425.0) * 0.45) * env * 0.24
			_horn_timer += dt
			if _horn_timer > 0.45:
				_horn_timer = -1.0

		# Pneumatic air-brake & kneeling hiss ("psshhhh!")
		if _hiss_timer >= 0.0:
			_noise_seed = (_noise_seed * 1103515245 + 12345) & 0x7fffffff
			var wn := (float(_noise_seed % 2000) / 1000.0) - 1.0
			sample += wn * exp(-_hiss_timer * 4.2) * 0.11
			_hiss_timer += dt
			if _hiss_timer > 0.65:
				_hiss_timer = -1.0

		# Door chime
		if _chime_timer >= 0.0:
			var freq := 659.25 if _chime_timer < 0.22 else 523.25
			var tc := _chime_timer if _chime_timer < 0.22 else (_chime_timer - 0.22)
			sample += sin(_chime_timer * TAU * freq) * exp(-tc * 6.5) * 0.15
			_chime_timer += dt
			if _chime_timer > 0.52:
				_chime_timer = -1.0

		if _click_timer >= 0.0:
			if _click_timer < 0.025:
				sample += sin(_click_timer * TAU * 860.0) * exp(-_click_timer * 140.0) * 0.18
			_click_timer += dt
			if _click_timer > 0.03:
				_click_timer = -1.0

		var sl := sample
		var sr := sample
		if target_rain > 0.001 or _rain_smooth > 0.001:
			_rain_smooth += (target_rain - _rain_smooth) * 0.00022
			_rain_seed_l = (_rain_seed_l * 1103515245 + 12345) & 0x7fffffff
			_rain_seed_r = (_rain_seed_r * 1664525 + 1013904223) & 0x7fffffff
			var wl := (float(_rain_seed_l % 2000) / 1000.0) - 1.0
			var wr := (float(_rain_seed_r % 2000) / 1000.0) - 1.0
			_rain_lp_l += (wl - _rain_lp_l) * rain_lp_a
			_rain_lp_r += (wr - _rain_lp_r) * rain_lp_a
			_rain_hp_l += (_rain_lp_l - _rain_hp_l) * 0.048
			_rain_hp_r += (_rain_lp_r - _rain_hp_r) * 0.048
			_rain_sub_l += (wl - _rain_sub_l) * 0.032
			_rain_sub_r += (wr - _rain_sub_r) * 0.032
			var rg := _rain_smooth * rain_base_gain
			sl += ((_rain_lp_l - _rain_hp_l) * 0.85 + _rain_sub_l * 0.68) * rg
			sr += ((_rain_lp_r - _rain_hp_r) * 0.85 + _rain_sub_r * 0.68) * rg

		_playback.push_frame(Vector2(clampf(sl * gain, -0.88, 0.88), clampf(sr * gain, -0.88, 0.88)))
