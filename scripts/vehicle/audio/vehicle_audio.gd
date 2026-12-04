class_name VehicleAudio
extends Node3D
## Som do veículo. Só lê o estado do VehicleController; não altera a simulação.
##
## Motor (duas camadas):
##  - Gravação real em loop com pitch proporcional ao RPM (timbre de motor de verdade).
##  - Síntese em tempo real (AudioStreamGenerator) na frequência de explosões do motor:
##    f = RPM/60 × cilindros/2. Dá a "voz" de cada carro (4, 6, 12 cilindros) e
##    mantém o som crível em giro alto, onde só esticar a gravação soaria artificial.
## Pneus: cantada no asfalto proporcional à derrapagem; ruído de piso solto.
## Ambiente: vento pela velocidade. Impactos: batidas e pancadas de suspensão.

const ENGINE_LOOP := "res://assets/audio/engine/engine_loop_2600rpm.wav"
const TIRE_SQUEAL := "res://assets/audio/tires/tire_squeal_loop.wav"
const WIND := "res://assets/audio/ambience/wind.wav"
const SURFACE_LOOPS := {
	&"dirt": "res://assets/audio/surfaces/dirt1.wav",
	&"gravel": "res://assets/audio/surfaces/gravel.wav",
	&"grass": "res://assets/audio/surfaces/grass.wav",
	&"sand": "res://assets/audio/surfaces/gravel.wav",
}
const CRASHES := [
	"res://assets/audio/impacts/crash_01.wav",
	"res://assets/audio/impacts/crash_03.wav",
	"res://assets/audio/impacts/crash_06.wav",
	"res://assets/audio/impacts/crash_08.wav",
	"res://assets/audio/impacts/crash_11.wav",
]
const BUMPS := ["res://assets/audio/impacts/bump_front.wav", "res://assets/audio/impacts/bump_rear.wav"]

const SYNTH_RATE := 22050.0
const SYNTH_BUFFER_S := 0.08
const HARMONICS := [1.0, 0.55, 0.32, 0.2, 0.12]
const BUMP_COMPRESSION_SPEED := 1.6

var _vehicle: VehicleController
var _engine_loop: AudioStreamPlayer3D
var _engine_synth: AudioStreamPlayer3D
var _synth_playback: AudioStreamGeneratorPlayback
var _tires: AudioStreamPlayer3D
var _surface: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _impacts: AudioStreamPlayer3D
var _surface_streams := {}
var _crash_streams: Array[AudioStream] = []
var _bump_streams: Array[AudioStream] = []

# Estado da síntese (suavizado por amostra para não estalar).
var _phase := 0.0
var _synth_freq := 30.0
var _synth_gain := 0.0
var _synth_bright := 0.3
var _cycle_jitter := 1.0
var _rng := RandomNumberGenerator.new()

var _throttle_smooth := 0.0
var _previous_compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _impact_cooldown := 0.0
var _gear_dip := 0.0


func setup(vehicle: VehicleController) -> void:
	_vehicle = vehicle
	_engine_loop = _make_player("EngineLoop", _looping(ENGINE_LOOP), -6.0, 12.0)
	_engine_synth = _make_player("EngineSynth", _make_generator(), -9.0, 12.0)
	_tires = _make_player("TireSqueal", _looping(TIRE_SQUEAL), -80.0, 10.0)
	_surface = _make_player("SurfaceNoise", null, -80.0, 10.0)
	_wind = _make_player("Wind", _looping(WIND), -80.0, 8.0)
	_impacts = _make_player("Impacts", null, 0.0, 14.0)
	for key: StringName in SURFACE_LOOPS:
		_surface_streams[key] = _looping(SURFACE_LOOPS[key])
	for path: String in CRASHES:
		_crash_streams.append(load(path) as AudioStream)
	for path: String in BUMPS:
		_bump_streams.append(load(path) as AudioStream)

	for player in [_engine_loop, _engine_synth, _tires, _wind]:
		(player as AudioStreamPlayer3D).play()
	_synth_playback = _engine_synth.get_stream_playback() as AudioStreamGeneratorPlayback
	_vehicle.gear_changed.connect(_on_gear_changed)
	_vehicle.vehicle_reset.connect(_on_vehicle_reset)
	_vehicle.impact.connect(_on_impact)


func _on_vehicle_reset() -> void:
	_impact_cooldown = 0.5


func _on_impact(strength: float) -> void:
	if _crash_streams.is_empty():
		return
	_play_impact(_crash_streams[_rng.randi() % _crash_streams.size()], strength)
	_impact_cooldown = 0.25


func _physics_process(delta: float) -> void:
	if _vehicle == null or _vehicle.drivetrain == null:
		return
	_update_engine(delta)
	_update_tires()
	_update_wind()
	_detect_suspension_bumps(delta)


func _process(_delta: float) -> void:
	if _synth_playback != null:
		_fill_synth()


# ---------------------------------------------------------------------------
# Motor
# ---------------------------------------------------------------------------

func _update_engine(delta: float) -> void:
	var config := _vehicle.config
	var rpm := _vehicle.get_rpm()
	var rpm_norm := clampf((rpm - config.idle_rpm) / maxf(config.max_rpm - config.idle_rpm, 1.0), 0.0, 1.0)
	_throttle_smooth = move_toward(_throttle_smooth, _vehicle.throttle_applied, delta * 6.0)
	_gear_dip = move_toward(_gear_dip, 0.0, delta * 5.0)
	var load_factor := _throttle_smooth * (1.0 - _gear_dip)

	# Camada gravada: pitch pelo giro; mais alta com carga (acelerando).
	_engine_loop.pitch_scale = clampf(rpm / config.engine_sample_rpm, 0.45, 2.6)
	_engine_loop.volume_db = linear_to_db(lerpf(0.35, 0.9, load_factor) * lerpf(0.75, 1.0, rpm_norm))

	# Camada sintetizada: frequência de explosões e brilho (harmônicos) pela carga.
	_synth_freq = rpm / 60.0 * float(config.engine_cylinders) * 0.5
	_synth_bright = lerpf(0.25, 1.0, load_factor)
	_synth_gain = lerpf(0.18, 0.55, load_factor) * lerpf(0.6, 1.0, rpm_norm)


func _fill_synth() -> void:
	var frames := _synth_playback.get_frames_available()
	if frames <= 0:
		return
	var roughness := _vehicle.config.engine_roughness
	var buffer := PackedVector2Array()
	buffer.resize(frames)
	var freq := _synth_freq
	var gain := _synth_gain
	var bright := _synth_bright
	for i in frames:
		_phase += freq / SYNTH_RATE
		if _phase >= 1.0:
			_phase -= 1.0
			# Cada explosão varia um pouco: motor real nunca é perfeitamente regular.
			_cycle_jitter = 1.0 + _rng.randf_range(-0.35, 0.35) * roughness
		var angle := TAU * _phase
		var sample := 0.0
		for h in HARMONICS.size():
			var weight: float = HARMONICS[h] * (1.0 if h < 2 else bright)
			sample += sin(angle * float(h + 1)) * weight
		# Sub-harmônico ("ronco") e estalo de escape a cada explosão.
		sample += sin(angle * 0.5) * 0.35 * roughness
		sample += _rng.randf_range(-1.0, 1.0) * exp(-_phase * 9.0) * 0.45 * roughness * bright
		sample *= gain * _cycle_jitter * 0.32
		buffer[i] = Vector2(sample, sample)
	_synth_playback.push_buffer(buffer)


func _on_gear_changed(_gear: int) -> void:
	# Corte de torque na troca: o som "respira" por um instante.
	_gear_dip = 0.7


# ---------------------------------------------------------------------------
# Pneus, vento e impactos
# ---------------------------------------------------------------------------

func _update_tires() -> void:
	var squeal := 0.0
	var loose_speed := 0.0
	var loose_surface: StringName = &""
	var speed := _vehicle.linear_velocity.length()
	for wheel in _vehicle.wheels:
		if not wheel.in_contact:
			continue
		if SurfaceTypes.is_loose(wheel.surface):
			loose_surface = wheel.surface
			loose_speed = speed
			continue
		squeal = maxf(squeal, wheel.get_slip_intensity())
	_tires.volume_db = linear_to_db(maxf(squeal * 0.8, 0.0001))
	_tires.pitch_scale = lerpf(0.9, 1.08, squeal)

	if loose_surface != &"" and _surface_streams.has(loose_surface):
		var stream: AudioStream = _surface_streams[loose_surface]
		if _surface.stream != stream:
			_surface.stream = stream
			_surface.play()
		var level := clampf(loose_speed / 25.0, 0.0, 1.0)
		_surface.volume_db = linear_to_db(maxf(level * 0.7, 0.0001))
		_surface.pitch_scale = lerpf(0.8, 1.2, level)
	elif _surface.playing:
		_surface.volume_db = move_toward(_surface.volume_db, -80.0, 4.0)
		if _surface.volume_db <= -60.0:
			_surface.stop()


func _update_wind() -> void:
	var speed := _vehicle.linear_velocity.length()
	var level := clampf((speed - 8.0) / 60.0, 0.0, 1.0)
	_wind.volume_db = linear_to_db(maxf(level * level * 0.8, 0.0001))
	_wind.pitch_scale = lerpf(0.8, 1.4, level)


func _detect_suspension_bumps(delta: float) -> void:
	_impact_cooldown = maxf(_impact_cooldown - delta, 0.0)
	for i in _vehicle.wheels.size():
		var wheel := _vehicle.wheels[i]
		var compression_speed := (wheel.compression - _previous_compression[i]) / delta
		_previous_compression[i] = wheel.compression
		if _impact_cooldown <= 0.0 and compression_speed > BUMP_COMPRESSION_SPEED and not _bump_streams.is_empty():
			var stream: AudioStream = _bump_streams[0 if wheel.axle == RaycastWheel.Axle.FRONT else 1]
			_play_impact(stream, clampf(compression_speed / 5.0, 0.2, 0.8))
			_impact_cooldown = 0.15


func _play_impact(stream: AudioStream, strength: float) -> void:
	_impacts.stream = stream
	_impacts.volume_db = linear_to_db(strength)
	_impacts.pitch_scale = _rng.randf_range(0.92, 1.08)
	_impacts.play()


# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------

func _make_player(player_name: String, stream: AudioStream, volume_db: float, unit_size: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = player_name
	player.stream = stream
	player.volume_db = volume_db
	player.unit_size = unit_size
	player.max_distance = 400.0
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(player)
	return player


func _make_generator() -> AudioStreamGenerator:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = SYNTH_RATE
	generator.buffer_length = SYNTH_BUFFER_S
	return generator


## Carrega um WAV e o configura para repetir sem emenda.
func _looping(path: String) -> AudioStream:
	var source := load(path) as AudioStreamWAV
	if source == null:
		return load(path) as AudioStream
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = int(stream.get_length() * float(stream.mix_rate))
	return stream
