extends SceneTree
## Ferramenta de diagnóstico: lista os nós de malha de um modelo importado com AABBs globais.
## Uso: godot --headless --path . -s res://tests/inspect_model.gd -- res://caminho/modelo.glb [filtro]

var _done := false


func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	var args := OS.get_cmdline_user_args()
	var filter := ""
	if args.size() > 1 and not args[-1].begins_with("res://"):
		filter = args[-1].to_lower()
	for path in args:
		if not path.begins_with("res://"):
			continue
		var scene := load(path) as PackedScene
		var node := scene.instantiate() as Node3D
		root.add_child(node)
		var total := AABB()
		var first := true
		var tris := 0
		print("=== ", path)
		for mesh_node: Node in node.find_children("*", "MeshInstance3D", true, false):
			var mi := mesh_node as MeshInstance3D
			var aabb := mi.global_transform * mi.get_aabb()
			var faces := mi.mesh.get_faces().size() / 3
			tris += faces
			total = aabb if first else total.merge(aabb)
			first = false
			var label := String(mi.get_parent().get_parent().name) + "/" + String(mi.name)
			if filter == "" or label.to_lower().contains(filter):
				print("  %-60s tris %6d centro %s tam %s" % [label.right(60), faces,
					aabb.get_center().snapped(Vector3.ONE * 0.01), aabb.size.snapped(Vector3.ONE * 0.01)])
		print("  TOTAL tris %d | AABB pos %s tam %s" % [tris,
			total.position.snapped(Vector3.ONE * 0.01), total.size.snapped(Vector3.ONE * 0.01)])
		node.free()
	quit()
	return true
