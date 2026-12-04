class_name RoadVisualBuilder
extends Node3D
## Malhas e colisão das estradas do mundo aberto, em trechos de SEGMENTS_PER_PIECE
## segmentos (~128 m): cada trecho é um nó próprio, descartado do desenho quando fora
## da câmera. Rodovia e ruas usam o asfalto com sinalização; estrada de terra usa
## o shader de terreno com laterita.

const SEGMENTS_PER_PIECE := 64
## A pista fica um pouco acima do terreno escavado (que fica UNDER_ROAD abaixo).
const SURFACE_LIFT := 0.0
## Estradas secundárias ficam 2 cm abaixo: nos cruzamentos a principal fica por cima.
const MINOR_ROAD_DROP := 0.02

const ROAD_SHADER := preload("res://shaders/road_asphalt.gdshader")
const TERRAIN_SHADER := preload("res://shaders/terrain_ground.gdshader")

var _materials := {}


func build(network: RoadNetwork) -> void:
	_create_materials()
	for i in network.roads.size():
		var road := network.roads[i]
		var lift := SURFACE_LIFT - (MINOR_ROAD_DROP if i > 0 else 0.0)
		_build_road(road, lift)


func _build_road(road: RoadNetwork.Road, lift: float) -> void:
	var container := Node3D.new()
	container.name = road.name.replace(" ", "_")
	add_child(container)
	var material: Material = _materials[road.type]
	var surface: StringName = &"dirt" if road.type == WorldLayout.RoadType.DIRT else &"asphalt"
	var width := road.half_width * 2.0
	var segments := road.frames.segment_count()
	var piece := 0
	for first in range(0, segments, SEGMENTS_PER_PIECE):
		var mesh := RoadMeshBuilder.build_road_mesh_range(road.frames, width, lift,
			first, first + SEGMENTS_PER_PIECE)
		if mesh.get_surface_count() == 0:
			continue
		mesh.surface_set_material(0, material)
		var body := StaticBody3D.new()
		body.name = "Piece%d" % piece
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta(&"surface", surface)
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(instance)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(mesh.get_faces())
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		container.add_child(body)
		piece += 1


func _create_materials() -> void:
	var asphalt := _texture_set("asphalt_02")
	var highway := _asphalt_material(asphalt, 14.0, 1.4, 0.2, 0.0)
	_materials[WorldLayout.RoadType.HIGHWAY] = highway
	_materials[WorldLayout.RoadType.MOUNTAIN] = _asphalt_material(asphalt, 9.0, 0.35, 0.15, 0.0)
	# Rua: calçadas de 2,2 m dos dois lados, sem faixa de borda.
	_materials[WorldLayout.RoadType.STREET] = _asphalt_material(asphalt, 14.0, 0.0, 0.0, 2.2)

	var soil := _texture_set("red_laterite_soil_stones")
	var dirt := ShaderMaterial.new()
	dirt.shader = TERRAIN_SHADER
	dirt.set_shader_parameter("use_textures", true)
	dirt.set_shader_parameter("albedo_texture", soil[0])
	dirt.set_shader_parameter("normal_texture", soil[1])
	dirt.set_shader_parameter("roughness_texture", soil[2])
	dirt.set_shader_parameter("texture_size_m", 4.0)
	dirt.set_shader_parameter("tint", Color(0.95, 0.9, 0.88))
	dirt.set_shader_parameter("macro_variation", 0.15)
	_materials[WorldLayout.RoadType.DIRT] = dirt


func _asphalt_material(textures: Array, width: float, edge_offset: float, edge_width: float,
		sidewalk: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ROAD_SHADER
	material.set_shader_parameter("use_textures", true)
	material.set_shader_parameter("albedo_texture", textures[0])
	material.set_shader_parameter("normal_texture", textures[1])
	material.set_shader_parameter("roughness_texture", textures[2])
	material.set_shader_parameter("texture_size_m", 3.0)
	material.set_shader_parameter("road_width", width)
	material.set_shader_parameter("edge_line_offset", edge_offset)
	material.set_shader_parameter("edge_line_width", edge_width)
	material.set_shader_parameter("sidewalk_width", sidewalk)
	return material


static func _texture_set(id: String) -> Array:
	var base := "res://assets/textures/%s/%s_" % [id, id]
	return [load(base + "albedo.jpg"), load(base + "normal.jpg"), load(base + "roughness.jpg")]
