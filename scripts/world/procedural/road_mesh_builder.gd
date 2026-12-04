class_name RoadMeshBuilder
extends RefCounted
## Gera malhas de estrada a partir de um Curve3D. Reutilizável no mundo aberto (Fase 3).
##  - build_road_mesh: faixa de rolagem (UV.x = 0..1 através, UV.y = metros ao longo).
##  - build_embankment_mesh: taludes laterais descendo até abaixo do chão.
## Ordem dos vértices: horária vista de cima (face frontal no Godot).


class CurveFrames:
	var positions := PackedVector3Array()
	var rights := PackedVector3Array()
	var normals := PackedVector3Array()
	var distances := PackedFloat32Array()
	var length: float = 0.0
	var closed: bool = false

	func size() -> int:
		return positions.size()

	func segment_count() -> int:
		return size() if closed else size() - 1


static func sample_frames(curve: Curve3D, step: float, closed: bool) -> CurveFrames:
	var frames := CurveFrames.new()
	frames.closed = closed
	frames.length = curve.get_baked_length()
	var count := maxi(int(floor(frames.length / step)), 2)
	var real_step := frames.length / float(count)
	var sample_count := count if closed else count + 1

	for i in sample_count:
		var distance := float(i) * real_step
		var position := curve.sample_baked(distance, true)
		var behind := curve.sample_baked(_wrap_offset(distance - 0.5, frames.length, closed), true)
		var ahead := curve.sample_baked(_wrap_offset(distance + 0.5, frames.length, closed), true)
		var tangent := (ahead - behind).normalized()
		var right := tangent.cross(Vector3.UP).normalized()
		var normal := right.cross(tangent).normalized()
		frames.positions.append(position)
		frames.rights.append(right)
		frames.normals.append(normal)
		frames.distances.append(distance)
	return frames


static func build_road_mesh(frames: CurveFrames, width: float, height_offset: float) -> ArrayMesh:
	return build_road_mesh_range(frames, width, height_offset, 0, frames.segment_count())


## Só os segmentos [first_segment, end_segment): para dividir estradas longas em trechos
## (cada trecho é descartado do desenho quando fora da câmera).
static func build_road_mesh_range(frames: CurveFrames, width: float, height_offset: float,
		first_segment: int, end_segment: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := width * 0.5
	var count := frames.size()

	for i in range(first_segment, mini(end_segment, frames.segment_count())):
		var j := (i + 1) % count
		var lift := Vector3.UP * height_offset
		var p0 := frames.positions[i] + lift
		var p1 := frames.positions[j] + lift
		var l0 := p0 - frames.rights[i] * half
		var r0 := p0 + frames.rights[i] * half
		var l1 := p1 - frames.rights[j] * half
		var r1 := p1 + frames.rights[j] * half
		var d0 := frames.distances[i]
		var d1 := frames.length if (frames.closed and j == 0) else frames.distances[j]
		var n0 := frames.normals[i]
		var n1 := frames.normals[j]

		_vertex(st, l0, n0, Vector2(0.0, d0))
		_vertex(st, l1, n1, Vector2(0.0, d1))
		_vertex(st, r0, n0, Vector2(1.0, d0))

		_vertex(st, r0, n0, Vector2(1.0, d0))
		_vertex(st, l1, n1, Vector2(0.0, d1))
		_vertex(st, r1, n1, Vector2(1.0, d1))

	st.generate_tangents()
	return st.commit()


## slope: avanço horizontal por metro de queda. depth: profundidade abaixo de y=0.
static func build_embankment_mesh(frames: CurveFrames, width: float, height_offset: float,
		slope: float, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := width * 0.5
	var count := frames.size()

	for i in frames.segment_count():
		var j := (i + 1) % count
		var lift := Vector3.UP * height_offset
		var l0 := frames.positions[i] + lift - frames.rights[i] * half
		var r0 := frames.positions[i] + lift + frames.rights[i] * half
		var l1 := frames.positions[j] + lift - frames.rights[j] * half
		var r1 := frames.positions[j] + lift + frames.rights[j] * half

		var lb0 := _foot(l0, -frames.rights[i], slope, depth)
		var lb1 := _foot(l1, -frames.rights[j], slope, depth)
		var rb0 := _foot(r0, frames.rights[i], slope, depth)
		var rb1 := _foot(r1, frames.rights[j], slope, depth)

		# Lado direito: borda da pista (interna) → pé do talude (externa).
		_triangle(st, r0, r1, rb0)
		_triangle(st, rb0, r1, rb1)
		# Lado esquerdo: pé do talude (externa) → borda da pista (interna).
		_triangle(st, lb0, lb1, l0)
		_triangle(st, l0, lb1, l1)

	st.generate_tangents()
	return st.commit()


static func _foot(edge: Vector3, outward: Vector3, slope: float, depth: float) -> Vector3:
	var drop := edge.y + depth
	var foot := edge + outward * drop * slope
	foot.y = -depth
	return foot


static func _vertex(st: SurfaceTool, position: Vector3, normal: Vector3, uv: Vector2) -> void:
	st.set_normal(normal)
	st.set_uv(uv)
	st.add_vertex(position)


static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Com ordem horária vista de frente, a normal frontal é (c - a) × (b - a).
	var normal := (c - a).cross(b - a).normalized()
	for vertex: Vector3 in [a, b, c]:
		st.set_normal(normal)
		st.set_uv(Vector2(vertex.x, vertex.z) * 0.1)
		st.add_vertex(vertex)


static func _wrap_offset(offset: float, length: float, closed: bool) -> float:
	if closed:
		return fposmod(offset, length)
	return clampf(offset, 0.0, length)
