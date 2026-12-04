class_name ImpostorVegetation
extends RefCounted
## Monta vegetação a partir de impostores gerados por tools/impostor_baker.gd.
##
## - Cada espécie vira uma malha de dois planos cruzados (4 triângulos).
## - As instâncias são agrupadas em setores (chunks) de CHUNK_SIZE metros; cada setor
##   é um MultiMeshInstance3D com distância de visibilidade própria, então grama e
##   arbustos distantes simplesmente não são desenhados.

const SHADER := preload("res://shaders/foliage_impostor.gdshader")
const IMPOSTOR_DIR := "res://assets/environments/impostors/"
const CHUNK_SIZE := 128.0


class Species:
	var mesh: ArrayMesh
	var material: ShaderMaterial
	var visibility_end: float
	var cast_shadows: bool


## Carrega <id>.png + <id>.json. Retorna null se o impostor não existir.
static func load_species(id: String, visibility_end: float, cast_shadows: bool,
		tint: Color = Color.WHITE, wind_strength: float = 0.06) -> Species:
	var texture_path := IMPOSTOR_DIR + id + ".png"
	var meta_path := IMPOSTOR_DIR + id + ".json"
	if not ResourceLoader.exists(texture_path) or not FileAccess.file_exists(meta_path):
		push_warning("ImpostorVegetation: impostor '%s' não encontrado." % id)
		return null
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
	var width := float(meta.get("width_m", 1.0))
	var height := float(meta.get("height_m", 1.0))
	var ground_offset := float(meta.get("ground_offset_m", 0.0))

	var species := Species.new()
	species.mesh = _crossed_quads(width, height, ground_offset)
	species.material = ShaderMaterial.new()
	species.material.shader = SHADER
	species.material.set_shader_parameter("albedo_texture", load(texture_path))
	species.material.set_shader_parameter("tint", tint)
	species.material.set_shader_parameter("wind_strength", wind_strength)
	species.mesh.surface_set_material(0, species.material)
	species.visibility_end = visibility_end
	species.cast_shadows = cast_shadows
	return species


## Distribui as transformações em setores e cria um MultiMeshInstance3D por setor.
static func build_chunks(parent: Node3D, node_name: String, species: Species,
		transforms: Array[Transform3D], colors: PackedColorArray) -> void:
	var buckets := {}
	for i in transforms.size():
		var origin := transforms[i].origin
		var key := Vector2i(floori(origin.x / CHUNK_SIZE), floori(origin.z / CHUNK_SIZE))
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(i)

	var container := Node3D.new()
	container.name = node_name
	parent.add_child(container)
	for key: Vector2i in buckets:
		var indices: Array = buckets[key]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = species.mesh
		multimesh.instance_count = indices.size()
		for j in indices.size():
			var index: int = indices[j]
			multimesh.set_instance_transform(j, transforms[index])
			multimesh.set_instance_color(j, colors[index] if index < colors.size() else Color.WHITE)
		var instance := MultiMeshInstance3D.new()
		instance.name = "Chunk_%d_%d" % [key.x, key.y]
		instance.multimesh = multimesh
		instance.visibility_range_end = species.visibility_end
		instance.visibility_range_end_margin = species.visibility_end * 0.1
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if species.cast_shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		container.add_child(instance)


static func _crossed_quads(width: float, height: float, ground_offset: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := width * 0.5
	var bottom := -ground_offset
	var top := height - ground_offset
	for axis: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		var a := -axis * half + Vector3.UP * top
		var b := axis * half + Vector3.UP * top
		var c := axis * half + Vector3.UP * bottom
		var d := -axis * half + Vector3.UP * bottom
		_vertex(st, a, Vector2(0, 0))
		_vertex(st, b, Vector2(1, 0))
		_vertex(st, c, Vector2(1, 1))
		_vertex(st, a, Vector2(0, 0))
		_vertex(st, c, Vector2(1, 1))
		_vertex(st, d, Vector2(0, 1))
	return st.commit()


static func _vertex(st: SurfaceTool, position: Vector3, uv: Vector2) -> void:
	st.set_normal(Vector3.UP)
	st.set_uv(uv)
	st.add_vertex(position)
