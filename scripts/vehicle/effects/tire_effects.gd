class_name TireEffects
extends Node3D
## Efeitos visuais dos pneus. Só lê o estado das rodas.
##
## - Marcas de pneu: segmentos escuros no asfalto quando a roda derrapa, patina ou trava.
##   Um único MultiMesh em anel (MAX_SEGMENTS): custo fixo, marcas antigas são reaproveitadas.
## - Fumaça (asfalto) e poeira (terra/cascalho/grama): um emissor GPUParticles3D por roda,
##   com poucas partículas. Desligados no preset gráfico Baixo.
##
## O nó é top_level: as marcas e as partículas ficam no mundo, não "grudadas" no carro.

const MAX_SEGMENTS := 1600
const MARK_MIN_INTENSITY := 0.25
const MARK_SEGMENT_LENGTH := 0.3
const MARK_LIFT := 0.02
const MARK_ALPHA := 0.55
const SMOKE_MIN_INTENSITY := 0.35
const SMOKE_AMOUNT := [0, 24, 48]
const SMOKE_COLOR := Color(0.88, 0.88, 0.9)
const DUST_COLOR := Color(0.62, 0.5, 0.36)
const GRASS_DUST_COLOR := Color(0.5, 0.48, 0.34)

var _vehicle: VehicleController
var _marks: MultiMesh
var _next_segment := 0
var _segments_used := 0
var _last_points: Array[Vector3] = []
var _has_last: Array[bool] = []
var _emitters: Array[GPUParticles3D] = []
var _emitter_materials: Array[ParticleProcessMaterial] = []


func setup(vehicle: VehicleController) -> void:
	_vehicle = vehicle
	top_level = true
	global_transform = Transform3D.IDENTITY
	_build_marks()
	var smoke_amount := int(SMOKE_AMOUNT[GraphicsManager.get_instance().current])
	for i in vehicle.wheels.size():
		_last_points.append(Vector3.ZERO)
		_has_last.append(false)
		if smoke_amount > 0:
			_build_emitter(smoke_amount)
	vehicle.vehicle_reset.connect(_on_vehicle_reset)


func _physics_process(_delta: float) -> void:
	if _vehicle == null or not is_instance_valid(_vehicle):
		return
	for i in _vehicle.wheels.size():
		var wheel := _vehicle.wheels[i]
		var intensity := wheel.get_slip_intensity()
		_update_marks(i, wheel, intensity)
		if i < _emitters.size():
			_update_emitter(i, wheel, intensity)


func clear_marks() -> void:
	_marks.visible_instance_count = 0
	_next_segment = 0
	_segments_used = 0


# ---------------------------------------------------------------------------
# Marcas de pneu
# ---------------------------------------------------------------------------

func _build_marks() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.03, 0.03, 0.03)
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.95
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = material

	_marks = MultiMesh.new()
	_marks.transform_format = MultiMesh.TRANSFORM_3D
	_marks.use_colors = true
	_marks.mesh = quad
	_marks.instance_count = MAX_SEGMENTS
	_marks.visible_instance_count = 0

	var instance := MultiMeshInstance3D.new()
	instance.name = "SkidMarks"
	instance.multimesh = _marks
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# As marcas se espalham pela pista toda: AABB grande evita que sumam por culling.
	instance.custom_aabb = AABB(Vector3(-5000, -500, -5000), Vector3(10000, 1000, 10000))
	add_child(instance)


func _update_marks(index: int, wheel: RaycastWheel, intensity: float) -> void:
	var marking := wheel.in_contact and intensity > MARK_MIN_INTENSITY \
		and not SurfaceTypes.is_loose(wheel.surface)
	if not marking:
		_has_last[index] = false
		return
	var point := wheel.contact_point + wheel.contact_normal * MARK_LIFT
	if not _has_last[index]:
		_last_points[index] = point
		_has_last[index] = true
		return
	var segment := point - _last_points[index]
	var length := segment.length()
	if length < MARK_SEGMENT_LENGTH:
		return
	if length > 3.0:
		# Salto (teletransporte ou roda no ar): recomeça a marca.
		_last_points[index] = point
		return
	_add_segment(_last_points[index], point, wheel.contact_normal, wheel.width * 0.85, intensity)
	_last_points[index] = point


func _add_segment(from: Vector3, to: Vector3, normal: Vector3, mark_width: float, intensity: float) -> void:
	var along := to - from
	along = (along - normal * along.dot(normal))
	var length := along.length()
	if length < 0.001:
		return
	along /= length
	var across := normal.cross(along).normalized()
	var segment_basis := Basis(across * mark_width, normal, along * (length + 0.05))
	_marks.set_instance_transform(_next_segment, Transform3D(segment_basis, (from + to) * 0.5))
	_marks.set_instance_color(_next_segment, Color(1, 1, 1, clampf(intensity, 0.0, 1.0) * MARK_ALPHA))
	_next_segment = (_next_segment + 1) % MAX_SEGMENTS
	_segments_used = mini(_segments_used + 1, MAX_SEGMENTS)
	_marks.visible_instance_count = _segments_used


# ---------------------------------------------------------------------------
# Fumaça e poeira
# ---------------------------------------------------------------------------

func _build_emitter(amount: int) -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(0.15, 0.05, 0.2)
	process.direction = Vector3.UP
	process.spread = 60.0
	process.initial_velocity_min = 0.4
	process.initial_velocity_max = 1.6
	process.gravity = Vector3(0.0, 0.5, 0.0)
	process.damping_min = 0.8
	process.damping_max = 1.5
	process.scale_min = 0.7
	process.scale_max = 1.3
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.4))
	growth.add_point(Vector2(1.0, 2.6))
	var growth_texture := CurveTexture.new()
	growth_texture.curve = growth
	process.scale_curve = growth_texture
	var fade := Gradient.new()
	fade.set_offset(0, 0.0)
	fade.set_color(0, Color(1, 1, 1, 0.0))
	fade.set_offset(1, 1.0)
	fade.set_color(1, Color(1, 1, 1, 0.0))
	fade.add_point(0.12, Color(1, 1, 1, 0.5))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	process.color = SMOKE_COLOR

	var puff := GradientTexture2D.new()
	puff.width = 64
	puff.height = 64
	puff.fill = GradientTexture2D.FILL_RADIAL
	puff.fill_from = Vector2(0.5, 0.5)
	puff.fill_to = Vector2(1.0, 0.5)
	var puff_gradient := Gradient.new()
	puff_gradient.set_color(0, Color(1, 1, 1, 1))
	puff_gradient.set_color(1, Color(1, 1, 1, 0))
	puff.gradient = puff_gradient

	var draw_material := StandardMaterial3D.new()
	draw_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	draw_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_material.vertex_color_use_as_albedo = true
	draw_material.albedo_texture = puff
	draw_material.roughness = 1.0
	draw_material.proximity_fade_enabled = true
	draw_material.proximity_fade_distance = 0.6
	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	quad.material = draw_material

	var emitter := GPUParticles3D.new()
	emitter.amount = amount
	emitter.lifetime = 2.2
	emitter.local_coords = false
	emitter.emitting = false
	emitter.process_material = process
	emitter.draw_pass_1 = quad
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.visibility_aabb = AABB(Vector3(-25, -5, -25), Vector3(50, 20, 50))
	add_child(emitter)
	_emitters.append(emitter)
	_emitter_materials.append(process)


func _update_emitter(index: int, wheel: RaycastWheel, intensity: float) -> void:
	var emitter := _emitters[index]
	var ratio := 0.0
	var color := SMOKE_COLOR
	if wheel.in_contact:
		if SurfaceTypes.is_loose(wheel.surface):
			var speed := _vehicle.linear_velocity.length()
			ratio = clampf(speed / 25.0, 0.0, 1.0) * 0.7 + intensity * 0.3
			if speed < 4.0 and intensity < 0.3:
				ratio = 0.0
			if wheel.surface == &"grass":
				ratio *= 0.4
				color = GRASS_DUST_COLOR
			else:
				color = DUST_COLOR
		elif intensity > SMOKE_MIN_INTENSITY:
			ratio = (intensity - SMOKE_MIN_INTENSITY) / (1.0 - SMOKE_MIN_INTENSITY)
	if ratio > 0.02:
		emitter.global_position = wheel.contact_point + Vector3.UP * 0.15
		emitter.amount_ratio = ratio
		_emitter_materials[index].color = color
		emitter.emitting = true
	else:
		emitter.emitting = false


func _on_vehicle_reset() -> void:
	for i in _has_last.size():
		_has_last[i] = false
