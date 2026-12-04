class_name BuildingMeshBuilder
extends RefCounted
## Geometria de construções simples (casa com telhado de duas águas, galpão, torre).
## Vários prédios são somados em DOIS SurfaceTools — paredes e telhados — e viram duas
## malhas para a cidade inteira: poucos draw calls, ótimo para GPU integrada.
##
## Paredes: UV em metros (u ao longo, v altura), UV2.x = comprimento da parede,
## cor do vértice = tinta da casa (rgb) + semente das janelas (a). Ver building.gdshader.
## Ordem dos vértices: horária vista de fora (face frontal no Godot).

var walls := SurfaceTool.new()
var roofs := SurfaceTool.new()


func _init() -> void:
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	roofs.begin(Mesh.PRIMITIVE_TRIANGLES)


## Casa/prédio: caixa de paredes + telhado de duas águas com cumeeira ao longo do
## maior lado. `xform` posiciona o centro da base (chão) e a rotação.
func add_house(xform: Transform3D, width: float, depth: float, wall_height: float,
		roof_height: float, color: Color, seed_value: float, overhang: float = 0.45) -> void:
	var local := xform
	var w := width
	var d := depth
	if depth > width:
		# Cumeeira sempre no eixo X local: gira 90° e troca as medidas.
		local = xform * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
		w = depth
		d = width
	var tint := Color(color.r, color.g, color.b, seed_value)
	_add_box_walls(local, w, d, wall_height, tint)
	if roof_height > 0.01:
		_add_gable_roof(local, w, d, wall_height, roof_height, overhang, tint)
	else:
		_add_flat_top(local, w, d, wall_height, tint)


## Bloco sem telhado inclinado (torre, platibanda, caixa d'água).
func add_block(xform: Transform3D, width: float, depth: float, height: float, color: Color,
		seed_value: float) -> void:
	var tint := Color(color.r, color.g, color.b, seed_value)
	_add_box_walls(xform, width, depth, height, tint)
	_add_flat_top(xform, width, depth, height, tint)


func commit_walls(material: Material) -> ArrayMesh:
	walls.generate_tangents()
	var mesh := walls.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, material)
	return mesh


func commit_roofs(material: Material) -> ArrayMesh:
	roofs.generate_tangents()
	var mesh := roofs.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, material)
	return mesh


# ---------------------------------------------------------------------------

func _add_box_walls(xform: Transform3D, w: float, d: float, h: float, tint: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	# [normal, centro da parede, comprimento]
	var faces := [
		[Vector3.BACK, Vector3(0, 0, hd), w],
		[Vector3.FORWARD, Vector3(0, 0, -hd), w],
		[Vector3.RIGHT, Vector3(hw, 0, 0), d],
		[Vector3.LEFT, Vector3(-hw, 0, 0), d],
	]
	for face: Array in faces:
		var normal: Vector3 = face[0]
		var center: Vector3 = face[1]
		var length: float = face[2]
		var right := Vector3.UP.cross(normal)
		var bl := center - right * length * 0.5
		var br := center + right * length * 0.5
		var tr := br + Vector3.UP * h
		var tl := bl + Vector3.UP * h
		_wall_quad(xform, bl, br, tr, tl, normal, length, h, tint)


func _add_gable_roof(xform: Transform3D, w: float, d: float, wall_h: float, roof_h: float,
		overhang: float, tint: Color) -> void:
	var hw := w * 0.5 + overhang
	var hd := d * 0.5 + overhang
	var top := wall_h + roof_h
	# Lado sul (+Z) e lado norte (-Z): vistos de fora, de cima.
	_roof_quad(xform, Vector3(-hw, wall_h, hd), Vector3(hw, wall_h, hd),
		Vector3(hw, top, 0), Vector3(-hw, top, 0))
	_roof_quad(xform, Vector3(hw, wall_h, -hd), Vector3(-hw, wall_h, -hd),
		Vector3(-hw, top, 0), Vector3(hw, top, 0))
	# Oitões (triângulos das empenas) com a cor da parede.
	var gx := w * 0.5
	var gd := d * 0.5
	_wall_triangle(xform, Vector3(gx, wall_h, gd), Vector3(gx, top, 0), Vector3(gx, wall_h, -gd),
		Vector3.RIGHT, tint)
	_wall_triangle(xform, Vector3(-gx, wall_h, -gd), Vector3(-gx, top, 0), Vector3(-gx, wall_h, gd),
		Vector3.LEFT, tint)


func _add_flat_top(xform: Transform3D, w: float, d: float, h: float, tint: Color) -> void:
	var hw := w * 0.5
	var hd := d * 0.5
	var a := Vector3(-hw, h, hd)
	var b := Vector3(hw, h, hd)
	var c := Vector3(hw, h, -hd)
	var e := Vector3(-hw, h, -hd)
	# Laje lisa usa a cor da parede (sem janelas: UV2.x = 0).
	for tri: Array in [[a, e, c], [a, c, b]]:
		for v: Vector3 in tri:
			walls.set_normal(xform.basis * Vector3.UP)
			walls.set_color(tint)
			walls.set_uv(Vector2(v.x, v.z))
			walls.set_uv2(Vector2.ZERO)
			walls.add_vertex(xform * v)


func _wall_quad(xform: Transform3D, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3,
		normal: Vector3, length: float, h: float, tint: Color) -> void:
	var corners := [bl, br, tr, tl]
	var uvs := [Vector2(0, 0), Vector2(length, 0), Vector2(length, h), Vector2(0, h)]
	for index in [0, 3, 2, 0, 2, 1]:
		walls.set_normal((xform.basis * normal).normalized())
		walls.set_color(tint)
		walls.set_uv(uvs[index])
		walls.set_uv2(Vector2(length, h))
		walls.add_vertex(xform * (corners[index] as Vector3))


func _wall_triangle(xform: Transform3D, a: Vector3, apex: Vector3, b: Vector3, normal: Vector3,
		tint: Color) -> void:
	for v: Vector3 in [a, apex, b]:
		walls.set_normal((xform.basis * normal).normalized())
		walls.set_color(tint)
		walls.set_uv(Vector2(v.x + v.z, v.y))
		walls.set_uv2(Vector2.ZERO)
		walls.add_vertex(xform * v)


func _roof_quad(xform: Transform3D, bl: Vector3, br: Vector3, tr: Vector3, tl: Vector3) -> void:
	var normal := (br - bl).cross(tl - bl).normalized()
	var slope := bl.distance_to(tl)
	var length := bl.distance_to(br)
	var corners := [bl, br, tr, tl]
	var uvs := [Vector2(0, slope), Vector2(length, slope), Vector2(length, 0), Vector2(0, 0)]
	for index in [0, 3, 2, 0, 2, 1]:
		roofs.set_normal((xform.basis * normal).normalized())
		roofs.set_uv(uvs[index])
		roofs.add_vertex(xform * (corners[index] as Vector3))
