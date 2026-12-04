extends SceneTree
## Gera "impostores": fotografa um modelo pesado (ex.: árvore de 1M de triângulos)
## numa textura PNG com transparência. No jogo, a vegetação usa planos cruzados com
## essa textura — aparência fotográfica com custo de 4 triângulos por árvore.
##
## Uso (precisa de renderização, não use --headless):
##   godot --path . -s res://tools/impostor_baker.gd -- <modelo.gltf> <saida.png> [resolucao]
## Também grava <saida>.json com as dimensões reais (m) do plano.

const DEFAULT_RESOLUTION := 1024

var _viewport: SubViewport
var _frames := 0
var _output := ""
var _meta := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Uso: -- <modelo> <saida.png> [resolucao]")
		quit(1)
		return
	_output = args[1]
	var resolution := int(args[2]) if args.size() > 2 else DEFAULT_RESOLUTION

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(resolution, resolution)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)

	var model := (load(args[0]) as PackedScene).instantiate() as Node3D
	_viewport.add_child(model)
	_meta["model"] = args[0]
	_pending_model = model


var _pending_model: Node3D


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 2:
		_setup_capture(_pending_model)
	if _frames == 12:
		var image := _viewport.get_texture().get_image()
		image.save_png(_output)
		var file := FileAccess.open(_output.get_basename() + ".json", FileAccess.WRITE)
		file.store_string(JSON.stringify(_meta, "\t"))
		file.close()
		print("Impostor salvo: %s %s" % [_output, JSON.stringify(_meta)])
		quit()
		return true
	return false


func _setup_capture(model: Node3D) -> void:
	var box := _model_aabb(model)
	var center := box.get_center()
	var frame_width := maxf(box.size.x, box.size.z) * 1.02
	var frame_height := box.size.y * 1.02
	# A imagem segue a proporção do objeto (grama é larga e baixa; árvore, quase quadrada).
	var resolution := _viewport.size.x
	_viewport.size = Vector2i(resolution, maxi(int(resolution * frame_height / frame_width), 32))

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = frame_height
	camera.near = 0.05
	camera.far = box.size.length() * 4.0
	camera.position = center + Vector3(0, 0, box.size.length() * 1.5)
	_viewport.add_child(camera)
	camera.look_at(center, Vector3.UP)
	camera.current = true

	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.1
	sun.rotation_degrees = Vector3(-40, 25, 0)
	_viewport.add_child(sun)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.8, 0.85)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	# Plano no jogo: largura x altura em metros; base do modelo em 'ground_offset'.
	_meta["width_m"] = frame_width
	_meta["height_m"] = frame_height
	_meta["ground_offset_m"] = box.position.y - (center.y - frame_height * 0.5)


func _model_aabb(node: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for item: Node in node.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := item as MeshInstance3D
		var box := mesh_instance.global_transform * mesh_instance.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result
