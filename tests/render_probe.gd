extends SceneTree
## Captura uma imagem da largada com variações de pós-processo, para diagnóstico visual.
## Uso: godot --path . -s res://tests/render_probe.gd -- <nome> [sdfgi] [noglow] [nossao] [side]
##        [car1|car2|car3] [open] [hour=20.5] [aerial] [at=x,z]
## "open" usa o mundo aberto; "aerial" fotografa de cima; "at=x,z" leva o carro à estrada mais próxima.

var _scene: Node
var _frames: int = 0
var _name: String = "probe"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_name = args[0]
	var path := "res://scenes/world/open_world.tscn" if args.has("open") else "res://scenes/world/test_track.tscn"
	_scene = (load(path) as PackedScene).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 2:
		var args := OS.get_cmdline_user_args()
		for arg in args:
			if arg.begins_with("car") and arg.length() == 4:
				_scene.call("_switch_vehicle", int(arg.substr(3)) - 1)
				(_scene.get("_vehicle") as VehicleController).reset_to((_scene as DrivingSession).get_spawn_transform())
		var lighting_node := _scene.get_node_or_null("WorldLighting")
		if lighting_node == null:
			lighting_node = _scene.get_node("DayNight")
		var lighting := lighting_node as WorldLighting
		var env := lighting.world_environment.environment
		env.glow_enabled = not args.has("noglow")
		env.ssao_enabled = not args.has("nossao")
		env.sdfgi_enabled = args.has("sdfgi")
	if _frames == 3:
		_apply_world_args(OS.get_cmdline_user_args())
	if _frames >= 2 and OS.get_cmdline_user_args().has("side"):
		# Vista lateral: orbita a câmera e impede o retorno automático.
		var camera := _scene.get_node("ChaseCamera") as ChaseCamera
		camera.set("_orbit_yaw", 1.45)
		camera.set("_orbit_pitch", 0.08)
		camera.set("_orbit_idle", -100.0)
	if _frames == 150:
		print("PERF %s: %d FPS | %d draw calls | %d mil triângulos | VRAM %d MB" % [_name,
			Engine.get_frames_per_second(),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576])
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/output"))
		root.get_texture().get_image().save_png("res://tests/output/%s.png" % _name)
		quit()
		return true
	return false


func _apply_world_args(args: PackedStringArray) -> void:
	var world := _scene as OpenWorld
	for arg in args:
		if arg.begins_with("hour=") and _scene.has_node("DayNight"):
			var cycle := _scene.get_node("DayNight") as DayNightCycle
			cycle.time_running = false
			cycle.set_hour(float(arg.substr(5)))
		elif arg.begins_with("at=") and world != null:
			var xz := arg.substr(3).split(",")
			var target := Vector2(float(xz[0]), float(xz[1]))
			var closest: Array = world.network.closest_point(Vector3(target.x, 0.0, target.y))
			var road: RoadNetwork.Road = closest[0]
			var spot := world.road_transform(road.name, target, 1.9)
			world.streamer.load_around_now(spot.origin, 300.0)
			world.get_vehicle().reset_to(spot)
			(_scene.get_node("ChaseCamera") as ChaseCamera).snap_to_target()
	if args.has("aerial"):
		var camera := Camera3D.new()
		camera.far = 5000.0
		_scene.add_child(camera)
		var car := (_scene as DrivingSession).get_vehicle().global_position
		camera.global_position = car + Vector3(-120.0, 160.0, 220.0)
		camera.look_at(car + Vector3(60.0, 0.0, -150.0), Vector3.UP)
		camera.current = true
