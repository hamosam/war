class_name SoundFX
extends Node
## 외부 오디오 에셋 없이도 즉석에서 PCM 파형(Square/Saw/Noise)을 생성하여
## 8비트 승리 팡파르(3초 후 뚝 끊김), 마을 대피 사이렌, 타자기 효과음, 평화 불꽃놀이 차임을 재생합니다.

const SAMPLE_RATE: int = 22050
const INTRO_BGM_PATH: String = "res://assets/audio/intro_bgm.mp3"
const MID_BGM_PATH: String = "res://assets/audio/mid_bgm.mp3"
const LATE_BGM_PATH: String = "res://assets/audio/late_bgm.mp3"
const WAR_CANNON_PATH: String = "res://assets/audio/war_cannon.mp3"
const AIR_RAID_SIREN_PATH: String = "res://assets/audio/air_raid_siren.mp3"

var _player: AudioStreamPlayer
var _blip_player: AudioStreamPlayer
var _bgm_player: AudioStreamPlayer
var _war_sfx_player: AudioStreamPlayer
var _siren_player: AudioStreamPlayer
var _bgm_tween: Tween
var _siren_tween: Tween
var _last_siren_msec: int = -999999
var _bgm_want_playing: bool = false
var _current_bgm_path: String = ""
var _web_audio_unlocked: bool = false


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.volume_db = -8.0
	add_child(_player)

	_blip_player = AudioStreamPlayer.new()
	_blip_player.volume_db = -15.0
	add_child(_blip_player)

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.volume_db = -10.0
	add_child(_bgm_player)

	_war_sfx_player = AudioStreamPlayer.new()
	_war_sfx_player.volume_db = -4.0
	add_child(_war_sfx_player)

	_siren_player = AudioStreamPlayer.new()
	_siren_player.volume_db = -6.0
	add_child(_siren_player)


func _input(event: InputEvent) -> void:
	if not _bgm_want_playing or not _bgm_player:
		return
	var is_gesture := false
	if event is InputEventMouseButton and event.pressed:
		is_gesture = true
	elif event is InputEventScreenTouch and event.pressed:
		is_gesture = true
	elif event is InputEventKey and event.pressed and not event.echo:
		is_gesture = true
	if not is_gesture:
		return
	if not _bgm_player.playing:
		_bgm_player.play()
		_web_audio_unlocked = true
	elif OS.has_feature("web") and not _web_audio_unlocked:
		# 웹 브라우저 자동재생 정책으로 무음 대기 중일 수 있어 첫 터치/클릭 시 재생 재개
		_web_audio_unlocked = true
		_bgm_player.play()


func stop_all() -> void:
	if _player and _player.playing:
		_player.stop()
	if _blip_player and _blip_player.playing:
		_blip_player.stop()
	if _war_sfx_player and _war_sfx_player.playing:
		_war_sfx_player.stop()
	if _siren_tween and _siren_tween.is_valid():
		_siren_tween.kill()
	if _siren_player and _siren_player.playing:
		_siren_player.stop()
	stop_intro_bgm(0.0)


func play_air_raid_siren(volume_db: float = -6.0, play_duration: float = 6.5, cooldown_sec: float = 18.0) -> void:
	if not _siren_player:
		return
	var now_msec := Time.get_ticks_msec()
	if (now_msec - _last_siren_msec) < int(cooldown_sec * 1000.0):
		return
	if _siren_player.stream == null:
		var loaded := ResourceLoader.load(AIR_RAID_SIREN_PATH)
		if loaded is AudioStreamMP3:
			loaded.loop = false
			_siren_player.stream = loaded
		elif loaded is AudioStream:
			_siren_player.stream = loaded
	if _siren_player.stream == null:
		return
	_last_siren_msec = now_msec
	if _siren_tween and _siren_tween.is_valid():
		_siren_tween.kill()
	_siren_player.volume_db = volume_db
	_siren_player.play()
	_siren_tween = create_tween()
	_siren_tween.tween_interval(maxf(1.0, play_duration - 1.5))
	_siren_tween.tween_property(_siren_player, "volume_db", -40.0, 1.5)
	_siren_tween.tween_callback(func():
		if _siren_player and _siren_player.playing:
			_siren_player.stop()
	)


func play_war_cannon(volume_db: float = -4.0) -> void:
	if not _war_sfx_player:
		return
	if _war_sfx_player.stream == null:
		var loaded := ResourceLoader.load(WAR_CANNON_PATH)
		if loaded is AudioStreamMP3:
			loaded.loop = false
			_war_sfx_player.stream = loaded
		elif loaded is AudioStream:
			_war_sfx_player.stream = loaded
	if _war_sfx_player.stream == null:
		return
	_war_sfx_player.volume_db = volume_db
	_war_sfx_player.play()


func play_intro_bgm() -> void:
	play_bgm(INTRO_BGM_PATH)


func play_bgm(path: String) -> void:
	_bgm_want_playing = true
	if not _bgm_player:
		return
	if _bgm_tween and _bgm_tween.is_valid():
		_bgm_tween.kill()
	if _current_bgm_path == path and _bgm_player.stream != null and _bgm_player.playing:
		_bgm_player.volume_db = -10.0
		return
	if _current_bgm_path != path or _bgm_player.stream == null:
		_bgm_player.stop()
		_current_bgm_path = path
		var loaded := ResourceLoader.load(path)
		if loaded is AudioStreamMP3:
			loaded.loop = true
			_bgm_player.stream = loaded
		elif loaded is AudioStream:
			_bgm_player.stream = loaded
	if _bgm_player.stream == null:
		return
	_bgm_player.volume_db = -24.0
	_bgm_player.play()
	_bgm_tween = create_tween()
	_bgm_tween.tween_property(_bgm_player, "volume_db", -10.0, 0.8)


func stop_intro_bgm(fade_sec: float = 0.7) -> void:
	_bgm_want_playing = false
	if not _bgm_player:
		return
	if _bgm_tween and _bgm_tween.is_valid():
		_bgm_tween.kill()
	if not _bgm_player.playing:
		return
	if fade_sec <= 0.05:
		_bgm_player.stop()
		return
	_bgm_tween = create_tween()
	_bgm_tween.tween_property(_bgm_player, "volume_db", -45.0, fade_sec)
	_bgm_tween.tween_callback(func():
		if not _bgm_want_playing and _bgm_player:
			_bgm_player.stop()
	)


func play_typewriter_blip(pitch_hz: float = 660.0) -> void:
	var stream := _build_square_tone([{"freq": pitch_hz, "dur": 0.025}], 0.25)
	_blip_player.stream = stream
	_blip_player.play()


func play_peace_chime() -> void:
	var notes := [
		{"freq": 523.25, "dur": 0.08}, # C5
		{"freq": 659.25, "dur": 0.08}, # E5
		{"freq": 783.99, "dur": 0.10}, # G5
		{"freq": 1046.50, "dur": 0.18} # C6
	]
	_player.stream = _build_square_tone(notes, 0.35)
	_player.play()


func play_skill_unlock() -> void:
	var notes := [
		{"freq": 440.0, "dur": 0.07},
		{"freq": 554.37, "dur": 0.07},
		{"freq": 659.25, "dur": 0.14}
	]
	_player.stream = _build_square_tone(notes, 0.35)
	_player.play()


func play_war_alarm(archetype: int) -> void:
	var notes: Array = []
	match archetype:
		ThemeProfile.Archetype.AGRI_WELFARE:
			# 마을 대피 사이렌
			notes = [
				{"freq": 480.0, "dur": 0.16},
				{"freq": 640.0, "dur": 0.16},
				{"freq": 480.0, "dur": 0.16},
				{"freq": 640.0, "dur": 0.20}
			]
		ThemeProfile.Archetype.INDUSTRY_WAR:
			# 강철 비상 클랙슨
			notes = [
				{"freq": 220.0, "dur": 0.14},
				{"freq": 0.0, "dur": 0.04},
				{"freq": 220.0, "dur": 0.14},
				{"freq": 165.0, "dur": 0.22}
			]
		ThemeProfile.Archetype.TECH_TRADE:
			# 디지털 시스템 에러 비프
			notes = [
				{"freq": 1200.0, "dur": 0.06},
				{"freq": 320.0, "dur": 0.08},
				{"freq": 1440.0, "dur": 0.06},
				{"freq": 240.0, "dur": 0.18}
			]
		_:
			# 독재 확성기 진군 나팔
			notes = [
				{"freq": 392.0, "dur": 0.12},
				{"freq": 392.0, "dur": 0.12},
				{"freq": 523.25, "dur": 0.24}
			]
	_player.stream = _build_square_tone(notes, 0.42)
	_player.play()


## <잿빛 왕관 — 전쟁의 영수증> 전용: 3초간 경쾌한 8비트 승리 팡파르 연주 후 뚝 끊김!
func play_8bit_victory_fanfare() -> void:
	var notes := [
		{"freq": 523.25, "dur": 0.14}, # C5
		{"freq": 523.25, "dur": 0.14}, # C5
		{"freq": 523.25, "dur": 0.14}, # C5
		{"freq": 523.25, "dur": 0.36}, # C5
		{"freq": 415.30, "dur": 0.32}, # G#4
		{"freq": 466.16, "dur": 0.32}, # A#4
		{"freq": 523.25, "dur": 0.22}, # C5
		{"freq": 466.16, "dur": 0.12}, # A#4
		{"freq": 523.25, "dur": 0.85}, # C5 (길게 울리다가 3초 시점에 뚝 끊김)
	]
	_player.stream = _build_square_tone(notes, 0.45)
	_player.play()


func _build_square_tone(notes: Array, amplitude: float = 0.35) -> AudioStreamWAV:
	var total_samples := 0
	for n: Dictionary in notes:
		total_samples += int(float(n.get("dur", 0.1)) * float(SAMPLE_RATE))

	var data := PackedByteArray()
	data.resize(total_samples * 2) # 16-bit signed PCM

	var write_idx := 0
	var phase := 0.0
	for n: Dictionary in notes:
		var freq: float = float(n.get("freq", 440.0))
		var dur: float = float(n.get("dur", 0.1))
		var count := int(dur * float(SAMPLE_RATE))
		for i in range(count):
			var sample_val := 0.0
			if freq > 10.0:
				phase += freq / float(SAMPLE_RATE)
				var frac: float = phase - floorf(phase)
				# 부드러운 레트로 파형 (사인파 + 약한 삼각파 혼합) 및 어택/릴리즈 엔벨로프로 틱 소리 제거
				var sine_w := sin(frac * TAU)
				var tri_w := 1.0 - 4.0 * absf(frac - 0.5)
				sample_val = (sine_w * 0.65 + tri_w * 0.35) * amplitude
				var norm_t := float(i) / float(maxi(1, count))
				var attack := minf(1.0, float(i) / 80.0)
				var release := minf(1.0, float(count - i) / 140.0)
				var env := attack * release * (1.0 - norm_t * 0.35)
				sample_val *= env
			var pcm16 := clampi(int(sample_val * 32767.0), -32768, 32767)
			if pcm16 < 0:
				pcm16 += 65536
			data[write_idx] = pcm16 & 0xFF
			data[write_idx + 1] = (pcm16 >> 8) & 0xFF
			write_idx += 2

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav
