class_name TerrainMesh
extends Node3D
## Smooth low-poly landscape built from TrackGrid heights.
## Each cell is split into SUB x SUB quads: the middle of a cell stays flat
## at its height (so rails, houses and stations sit on level ground), and the
## outer ring slopes to meet the neighbour. Shading is flat (faceted look),
## colours come from height and slope, and concave spots get a little baked
## darkening as a cheap ambient occlusion. Water is one plane with a shader
## that reads a small height texture to draw shallow water and shore foam.

const SUB := 4
const SEABED := -0.42
const WATER_Y := -0.1
const SKIRT_Y := -0.55
const H_MIN := -0.6
const H_RANGE := 2.2

const SAND := Color(0.86, 0.76, 0.55)
const WET_SAND := Color(0.45, 0.5, 0.42)
const GRASS_A := Color(0.34, 0.58, 0.22)
const GRASS_B := Color(0.46, 0.66, 0.25)
const MEADOW := Color(0.55, 0.62, 0.3)
const ROCK := Color(0.6, 0.56, 0.5)
const ROCK_DARK := Color(0.48, 0.44, 0.4)
const SNOW := Color(0.96, 0.96, 0.98)
const SOIL := Color(0.52, 0.38, 0.26)
const SOIL_DARK := Color(0.4, 0.29, 0.2)

var grid: TrackGrid
var _land: MeshInstance3D
var _water: MeshInstance3D
var _water_mat: ShaderMaterial
var _heights := PackedFloat32Array()
var _nx := 0
var _nz := 0
var _noise := FastNoiseLite.new()
var _last_ground := PackedInt32Array()


func setup(g: TrackGrid) -> void:
	grid = g
	_noise.frequency = 0.18
	_noise.seed = 3
	_land = MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	_land.material_override = m
	add_child(_land)
	_water = MeshInstance3D.new()
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = load("res://shaders/water.gdshader")
	_water.material_override = _water_mat
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)
	rebuild()


## Rebuilds only when some ground height really changed.
func refresh() -> void:
	var now := _ground_snapshot()
	if now != _last_ground:
		rebuild()


func _ground_snapshot() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(grid.width * grid.height)
	for y in grid.height:
		for x in grid.width:
			out[y * grid.width + x] = grid.ground(Vector2i(x, y))
	return out


func rebuild() -> void:
	_last_ground = _ground_snapshot()
	_compute_heights()
	_land.mesh = _build_land()
	_build_water()


## Ground height at a world point (used for placing things and picking).
func height_at(x: float, z: float) -> float:
	var fx := clampf(x * SUB, 0, _nx - 1.001)
	var fz := clampf(z * SUB, 0, _nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(_h(i, j), _h(i + 1, j), tx)
	var b := lerpf(_h(i, j + 1), _h(i + 1, j + 1), tx)
	return lerpf(a, b, tz)


func _cell_y(c: Vector2i) -> float:
	var g := grid.ground(c)
	return SEABED if g == TrackGrid.WATER else g * TrackGrid.LEVEL_H


func _h(i: int, j: int) -> float:
	return _heights[j * _nx + i]


func _compute_heights() -> void:
	_nx = grid.width * SUB + 1
	_nz = grid.height * SUB + 1
	_heights.resize(_nx * _nz)
	for j in _nz:
		for i in _nx:
			var xs := [i / SUB - 1, i / SUB] if i % SUB == 0 else [i / SUB]
			var zs := [j / SUB - 1, j / SUB] if j % SUB == 0 else [j / SUB]
			var total := 0.0
			var count := 0
			var lowest := 99.0
			var keep_flat := false
			for cx in xs:
				for cz in zs:
					var c := Vector2i(cx, cz)
					if not grid.in_bounds(c):
						continue
					var y := _cell_y(c)
					total += y
					count += 1
					lowest = minf(lowest, y)
					if grid.mask(c) != 0 or grid.build(c) != TrackGrid.Build.NONE:
						keep_flat = true
			var h := total / maxi(count, 1)
			# A little roughness on open land makes the hills feel natural.
			if not keep_flat and lowest >= 0.0 and count == 1:
				h += _noise.get_noise_2d(i, j) * (0.025 + h * 0.05)
			_heights[j * _nx + i] = h


func _build_land() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var ao := _occlusion()
	for j in _nz - 1:
		for i in _nx - 1:
			var p00 := Vector3(float(i) / SUB, _h(i, j), float(j) / SUB)
			var p10 := Vector3(float(i + 1) / SUB, _h(i + 1, j), float(j) / SUB)
			var p01 := Vector3(float(i) / SUB, _h(i, j + 1), float(j + 1) / SUB)
			var p11 := Vector3(float(i + 1) / SUB, _h(i + 1, j + 1), float(j + 1) / SUB)
			var o := [ao[j * _nx + i], ao[j * _nx + i + 1], ao[(j + 1) * _nx + i], ao[(j + 1) * _nx + i + 1]]
			# Split along the diagonal that follows the terrain better.
			if absf(p00.y - p11.y) <= absf(p10.y - p01.y):
				_tri(verts, normals, colours, p00, p10, p11, [o[0], o[1], o[3]])
				_tri(verts, normals, colours, p00, p11, p01, [o[0], o[3], o[2]])
			else:
				_tri(verts, normals, colours, p00, p10, p01, [o[0], o[1], o[2]])
				_tri(verts, normals, colours, p10, p11, p01, [o[1], o[3], o[2]])
	_skirt(verts, normals, colours)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Darker where the ground around a point is higher than the point itself.
func _occlusion() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(_nx * _nz)
	for j in _nz:
		for i in _nx:
			var h := _h(i, j)
			var rise := 0.0
			for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var a := clampi(i + d.x, 0, _nx - 1)
				var b := clampi(j + d.y, 0, _nz - 1)
				rise += maxf(_h(a, b) - h, 0.0)
			out[j * _nx + i] = clampf(1.0 - rise * 0.35, 0.62, 1.0)
	return out


func _tri(verts: PackedVector3Array, normals: PackedVector3Array, colours: PackedColorArray,
		a: Vector3, b: Vector3, c: Vector3, ao: Array) -> void:
	var n := (c - a).cross(b - a).normalized()
	var mid := (a + b + c) / 3.0
	var low := minf(a.y, minf(b.y, c.y))
	var base := _surface_colour(mid, n, low)
	for k in 3:
		verts.append([a, b, c][k])
		normals.append(n)
		colours.append(base * float(ao[k]))


func _surface_colour(mid: Vector3, n: Vector3, low: float) -> Color:
	var y := mid.y
	if y < WATER_Y - 0.05:
		return WET_SAND
	if low < WATER_Y + 0.04:
		return SAND
	var steep := n.y < 0.72
	var v := _noise.get_noise_2d(mid.x * 9.0, mid.z * 9.0) * 0.5 + 0.5
	if y > TrackGrid.LEVEL_H * 3.6:
		return SNOW if n.y > 0.6 else ROCK
	if steep and y > TrackGrid.LEVEL_H * 1.2:
		return ROCK.lerp(ROCK_DARK, v)
	if y > TrackGrid.LEVEL_H * 2.5:
		return ROCK.lerp(MEADOW, 0.35 + v * 0.3)
	if steep:
		return GRASS_A.lerp(SOIL, 0.25)
	var grass := GRASS_A.lerp(GRASS_B, v)
	if y > TrackGrid.LEVEL_H * 1.5:
		grass = grass.lerp(MEADOW, 0.5)
	return grass


## Earth sides of the diorama, with soil layers.
func _skirt(verts: PackedVector3Array, normals: PackedVector3Array, colours: PackedColorArray) -> void:
	var edges := [
		[Vector2i(0, 0), Vector2i(1, 0), Vector3(0, 0, -1), 0],
		[Vector2i(0, _nz - 1), Vector2i(1, 0), Vector3(0, 0, 1), 0],
		[Vector2i(0, 0), Vector2i(0, 1), Vector3(-1, 0, 0), 1],
		[Vector2i(_nx - 1, 0), Vector2i(0, 1), Vector3(1, 0, 0), 1],
	]
	for e in edges:
		var start: Vector2i = e[0]
		var step: Vector2i = e[1]
		var n: Vector3 = e[2]
		var count := _nx - 1 if e[3] == 0 else _nz - 1
		for k in count:
			var a: Vector2i = start + step * k
			var b: Vector2i = a + step
			var top_a := Vector3(float(a.x) / SUB, _h(a.x, a.y), float(a.y) / SUB)
			var top_b := Vector3(float(b.x) / SUB, _h(b.x, b.y), float(b.y) / SUB)
			var mid_a := Vector3(top_a.x, minf(top_a.y, SEABED) - 0.04, top_a.z)
			var mid_b := Vector3(top_b.x, minf(top_b.y, SEABED) - 0.04, top_b.z)
			var bot_a := Vector3(top_a.x, SKIRT_Y, top_a.z)
			var bot_b := Vector3(top_b.x, SKIRT_Y, top_b.z)
			_quad(verts, normals, colours, top_a, top_b, mid_b, mid_a, n, SOIL)
			_quad(verts, normals, colours, mid_a, mid_b, bot_b, bot_a, n, SOIL_DARK)


func _quad(verts: PackedVector3Array, normals: PackedVector3Array, colours: PackedColorArray,
		a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color) -> void:
	if a.distance_to(d) < 0.001 and b.distance_to(c) < 0.001:
		return
	for p in [a, b, c, a, c, d]:
		verts.append(p)
		normals.append(n)
		colours.append(col)


func _build_water() -> void:
	var w := float(grid.width)
	var d := float(grid.height)
	var img := Image.create(_nx, _nz, false, Image.FORMAT_L8)
	for j in _nz:
		for i in _nx:
			var v := clampf((_h(i, j) - H_MIN) / H_RANGE, 0.0, 1.0)
			img.set_pixel(i, j, Color(v, v, v))
	var tex := ImageTexture.create_from_image(img)
	_water_mat.set_shader_parameter("height_tex", tex)
	_water_mat.set_shader_parameter("world_size", Vector2(w, d))
	_water_mat.set_shader_parameter("water_y", WATER_Y)
	_water_mat.set_shader_parameter("h_min", H_MIN)
	_water_mat.set_shader_parameter("h_range", H_RANGE)
	var pm := PlaneMesh.new()
	pm.size = Vector2(w, d)
	pm.subdivide_width = grid.width
	pm.subdivide_depth = grid.height
	_water.mesh = pm
	_water.position = Vector3(w / 2, WATER_Y, d / 2)
