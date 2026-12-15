class_name WorldRenderer
extends Node3D
## Draws the diorama from TrackGrid data: terrain columns, rails, bridges,
## tunnels and buildings. Each cell has its own node, rebuilt when it changes.
## Everything is generated in code, so the web build ships almost no assets.

const RAIL_GAUGE := 0.11
const RAIL_W := 0.035
const RAIL_H := 0.04
const SLEEPER_STEP := 0.125
const SAMPLES := 10
const BASE_Y := -0.4

const GRASS := [Color(0.42, 0.6, 0.3), Color(0.39, 0.57, 0.28), Color(0.45, 0.63, 0.33)]
const HIGH_GRASS := Color(0.5, 0.6, 0.36)
const ROCK := Color(0.58, 0.55, 0.5)
const SNOW := Color(0.95, 0.95, 0.97)
const SOIL := Color(0.5, 0.36, 0.24)
const RAIL_COLOR := Color(0.55, 0.52, 0.5)
const SLEEPER_COLOR := Color(0.45, 0.3, 0.2)
const BRIDGE_COLOR := Color(0.62, 0.45, 0.3)
const PILLAR_COLOR := Color(0.6, 0.58, 0.55)
const PORTAL_COLOR := Color(0.12, 0.1, 0.1)
const STONE := Color(0.7, 0.66, 0.6)
const SWITCH_ON := Color(0.95, 0.65, 0.2)
const SWITCH_OFF := Color(0.4, 0.75, 0.45)
const ROOFS := [Color(0.75, 0.3, 0.25), Color(0.3, 0.45, 0.65), Color(0.35, 0.55, 0.4), Color(0.85, 0.6, 0.3)]
const WALLS := [Color(0.95, 0.9, 0.8), Color(0.92, 0.82, 0.7), Color(0.85, 0.88, 0.9)]

var grid: TrackGrid
var _cells: Dictionary = {}  # Vector2i -> Node3D
var _vertex_mat: StandardMaterial3D
var _mats := {}


func setup(g: TrackGrid) -> void:
	grid = g
	_vertex_mat = StandardMaterial3D.new()
	_vertex_mat.vertex_color_use_as_albedo = true
	_vertex_mat.roughness = 0.85
	_vertex_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid.cells_changed.connect(_on_cells_changed)
	rebuild_all()


func rebuild_all() -> void:
	for n in _cells.values():
		n.queue_free()
	_cells.clear()
	for y in grid.height:
		for x in grid.width:
			_rebuild(Vector2i(x, y))


func _on_cells_changed(cells: Array) -> void:
	var todo := {}
	for c in cells:
		todo[c] = true
		for d in TrackGrid.DIR_VEC:
			todo[c + d] = true
	for c in todo:
		if grid.in_bounds(c):
			_rebuild(c)


func _rebuild(c: Vector2i) -> void:
	if _cells.has(c):
		_cells[c].queue_free()
		_cells.erase(c)
	var node := Node3D.new()
	add_child(node)
	_cells[c] = node
	_build_ground(node, c)
	if grid.mask(c) != 0:
		_build_track(node, c)
	match grid.build(c):
		TrackGrid.Build.TREE:
			_build_tree(node, c)
		TrackGrid.Build.HOUSE:
			_build_house(node, c)
		TrackGrid.Build.STATION:
			_build_station(node, c)
		TrackGrid.Build.DEPOT:
			_build_depot(node, c)


# ---------- terrain ----------

func _build_ground(node: Node3D, c: Vector2i) -> void:
	var h := grid.ground(c)
	if h == TrackGrid.WATER:
		return
	var top := h * TrackGrid.LEVEL_H
	var centre := Vector3(c.x + 0.5, 0, c.y + 0.5)
	var colour: Color = GRASS[absi(hash(c)) % GRASS.size()]
	if h == 2:
		colour = HIGH_GRASS
	elif h == 3:
		colour = ROCK
	elif h >= 4:
		colour = SNOW
	_box(node, Vector3(1.0, 0.06, 1.0), centre + Vector3(0, top - 0.03, 0), colour)
	var soil_h := top - 0.06 - BASE_Y
	_box(node, Vector3(0.995, soil_h, 0.995), centre + Vector3(0, BASE_Y + soil_h * 0.5, 0),
			ROCK if h >= 3 else SOIL)


# ---------- track ----------

func _build_track(node: Node3D, c: Vector2i) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := grid.sides(c)
	if sides.size() == 1:
		_route_mesh(st, c, sides[0], sides[0])
		_buffer_mesh(st, c, sides[0])
	else:
		for i in sides.size():
			for j in range(i + 1, sides.size()):
				_route_mesh(st, c, sides[i], sides[j])
	if grid.is_raised(c):
		_bridge_mesh(st, c)
	if grid.is_tunnel(c):
		_portal_mesh(st, c)
	if grid.is_switch(c):
		_switch_mesh(st, c)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _vertex_mat
	node.add_child(mi)


func _route_points(c: Vector2i, a: int, b: int) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	var steps := SAMPLES if a != b else SAMPLES / 2
	for i in steps + 1:
		var t := float(i) / steps * (0.5 if a == b else 1.0)
		var p := TrackGrid.route_point(c, a, b, t)
		pts.append(Vector3(p.x, grid.route_y(c, a, b, t), p.y))
	return pts


func _route_mesh(st: SurfaceTool, c: Vector2i, a: int, b: int) -> void:
	var pts := _route_points(c, a, b)
	var walked := 0.0
	var next_sleeper := SLEEPER_STEP * 0.5
	for i in pts.size() - 1:
		var p0 := pts[i]
		var p1 := pts[i + 1]
		var seg := p0.distance_to(p1)
		var side := _flat_side(p0, p1)
		while next_sleeper <= walked + seg:
			var at := p0.lerp(p1, (next_sleeper - walked) / seg)
			_beam(st, at - side * 0.16, at + side * 0.16, 0.06, 0.025, SLEEPER_COLOR, 0.0)
			next_sleeper += SLEEPER_STEP
		walked += seg
		for s in [-1.0, 1.0]:
			var off: Vector3 = side * RAIL_GAUGE * s
			_beam(st, p0 + off, p1 + off, RAIL_W, RAIL_H, RAIL_COLOR, 0.025)


func _flat_side(p0: Vector3, p1: Vector3) -> Vector3:
	var f := p1 - p0
	f.y = 0
	return f.normalized().cross(Vector3.UP)


func _buffer_mesh(st: SurfaceTool, c: Vector2i, entry: int) -> void:
	var p := TrackGrid.route_point(c, entry, entry, 0.5)
	var dir := Vector3(TrackGrid.DIR_VEC[entry].x, 0, TrackGrid.DIR_VEC[entry].y)
	var at := Vector3(p.x, grid.level(c) * TrackGrid.LEVEL_H, p.y) - dir * 0.05
	var side := dir.cross(Vector3.UP)
	_beam(st, at - side * 0.18, at + side * 0.18, 0.08, 0.14, Color(0.75, 0.25, 0.2), 0.0)


func _bridge_mesh(st: SurfaceTool, c: Vector2i) -> void:
	var y := grid.level(c) * TrackGrid.LEVEL_H
	var centre := Vector3(c.x + 0.5, y, c.y + 0.5)
	var sides := grid.sides(c)
	var deck := BRIDGE_COLOR if grid.is_water(c) else STONE
	if sides.has(TrackGrid.E) or sides.has(TrackGrid.W):
		_beam(st, centre - Vector3(0.5, 0, 0), centre + Vector3(0.5, 0, 0), 0.46, 0.07, deck, -0.07)
	if sides.has(TrackGrid.N) or sides.has(TrackGrid.S):
		_beam(st, centre - Vector3(0, 0, 0.5), centre + Vector3(0, 0, 0.5), 0.46, 0.07, deck, -0.07)
	var floor_y := BASE_Y if grid.is_water(c) else grid.ground(c) * TrackGrid.LEVEL_H
	var tall := y - 0.07 - floor_y
	if tall <= 0.01:
		return
	for corner in [Vector3(-0.17, 0, -0.17), Vector3(0.17, 0, -0.17), Vector3(-0.17, 0, 0.17), Vector3(0.17, 0, 0.17)]:
		var base: Vector3 = Vector3(c.x + 0.5, floor_y, c.y + 0.5) + corner
		_beam(st, base - Vector3(0.04, 0, 0), base + Vector3(0.04, 0, 0), 0.08, tall, PILLAR_COLOR, 0.0)


## Dark arch where the line enters a hill from open ground.
func _portal_mesh(st: SurfaceTool, c: Vector2i) -> void:
	var y := grid.level(c) * TrackGrid.LEVEL_H
	for d in grid.sides(c):
		var n: Vector2i = c + TrackGrid.DIR_VEC[d]
		if grid.is_tunnel(n):
			continue
		var dir := Vector3(TrackGrid.DIR_VEC[d].x, 0, TrackGrid.DIR_VEC[d].y)
		var at := Vector3(c.x + 0.5, y, c.y + 0.5) + dir * 0.51
		var side := dir.cross(Vector3.UP)
		_beam(st, at - side * 0.3, at + side * 0.3, 0.05, 0.42, STONE, -0.02)
		_beam(st, at - side * 0.2 + dir * 0.01, at + side * 0.2 + dir * 0.01, 0.05, 0.32, PORTAL_COLOR, -0.02)


func _switch_mesh(st: SurfaceTool, c: Vector2i) -> void:
	var gap := 0
	for d in 4:
		if not grid.has_side(c, d):
			gap = d
	var y := grid.level(c) * TrackGrid.LEVEL_H
	var dir := Vector3(TrackGrid.DIR_VEC[gap].x, 0, TrackGrid.DIR_VEC[gap].y)
	var at := Vector3(c.x + 0.5, y, c.y + 0.5) + dir * 0.36
	var col := SWITCH_ON if grid.switch_state.get(c, 0) % 2 == 1 else SWITCH_OFF
	_beam(st, at - Vector3(0.05, 0, 0), at + Vector3(0.05, 0, 0), 0.1, 0.16, col, 0.0)


# ---------- buildings ----------

func _cell_top(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, maxi(grid.ground(c), 0) * TrackGrid.LEVEL_H, c.y + 0.5)


func _build_tree(node: Node3D, c: Vector2i) -> void:
	var at := _cell_top(c)
	var hsh := absi(hash(c))
	var jitter := Vector3((hsh % 7 - 3) * 0.04, 0, (hsh / 7 % 7 - 3) * 0.04)
	at += jitter
	var s := 0.85 + (hsh % 5) * 0.08
	_box(node, Vector3(0.08, 0.2, 0.08) * s, at + Vector3(0, 0.1 * s, 0), Color(0.45, 0.3, 0.2))
	var crown := MeshInstance3D.new()
	if hsh % 3 == 0:
		var ball := SphereMesh.new()
		ball.radius = 0.22 * s
		ball.height = 0.4 * s
		ball.radial_segments = 8
		ball.rings = 4
		crown.mesh = ball
		crown.position = at + Vector3(0, 0.36 * s, 0)
		crown.material_override = _mat(Color(0.4, 0.62, 0.3))
	else:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.24 * s
		cone.height = 0.5 * s
		cone.radial_segments = 7
		crown.mesh = cone
		crown.position = at + Vector3(0, 0.42 * s, 0)
		crown.material_override = _mat(Color(0.28, 0.52, 0.32) if grid.ground(c) < 3 else Color(0.25, 0.45, 0.35))
	node.add_child(crown)


func _build_house(node: Node3D, c: Vector2i) -> void:
	var at := _cell_top(c)
	var hsh := absi(hash(c))
	var wall: Color = WALLS[hsh % WALLS.size()]
	var roof_col: Color = ROOFS[(hsh / 3) % ROOFS.size()]
	var turn := (hsh % 2) * 90.0
	var house := Node3D.new()
	house.position = at
	house.rotation_degrees.y = turn
	node.add_child(house)
	_box(house, Vector3(0.5, 0.32, 0.36), Vector3(0, 0.16, 0), wall)
	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.58, 0.22, 0.42)
	roof.mesh = prism
	roof.position = Vector3(0, 0.43, 0)
	roof.material_override = _mat(roof_col)
	house.add_child(roof)
	_box(house, Vector3(0.1, 0.16, 0.02), Vector3(0.1, 0.08, 0.185), Color(0.4, 0.28, 0.2))
	_box(house, Vector3(0.09, 0.09, 0.02), Vector3(-0.12, 0.18, 0.185), Color(1.0, 0.85, 0.5))


func _along_x(c: Vector2i) -> bool:
	return grid.has_side(c, TrackGrid.E) or grid.has_side(c, TrackGrid.W)


func _build_station(node: Node3D, c: Vector2i) -> void:
	var at := Vector3(c.x + 0.5, grid.level(c) * TrackGrid.LEVEL_H, c.y + 0.5)
	var station := Node3D.new()
	station.position = at
	station.rotation_degrees.y = 0.0 if _along_x(c) else 90.0
	node.add_child(station)
	_box(station, Vector3(0.9, 0.08, 0.22), Vector3(0, 0.04, 0.3), STONE)
	_box(station, Vector3(0.36, 0.26, 0.16), Vector3(0, 0.21, 0.36), Color(0.95, 0.9, 0.8))
	_box(station, Vector3(0.6, 0.03, 0.3), Vector3(0, 0.36, 0.3), Color(0.75, 0.3, 0.25))
	for x in [-0.25, 0.25]:
		_box(station, Vector3(0.03, 0.28, 0.03), Vector3(x, 0.22, 0.2), Color(0.3, 0.3, 0.32))


func _build_depot(node: Node3D, c: Vector2i) -> void:
	var at := Vector3(c.x + 0.5, grid.level(c) * TrackGrid.LEVEL_H, c.y + 0.5)
	var depot := Node3D.new()
	depot.position = at
	depot.rotation_degrees.y = 0.0 if _along_x(c) else 90.0
	node.add_child(depot)
	for z in [-0.24, 0.24]:
		_box(depot, Vector3(0.8, 0.42, 0.05), Vector3(0, 0.21, z), Color(0.72, 0.35, 0.28))
	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.58, 0.2, 0.86)
	roof.mesh = prism
	roof.position = Vector3(0, 0.52, 0)
	roof.rotation_degrees.y = 90.0
	roof.material_override = _mat(Color(0.3, 0.3, 0.34))
	depot.add_child(roof)


# ---------- helpers ----------

func _box(parent: Node3D, size: Vector3, pos: Vector3, colour: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(colour)
	parent.add_child(mi)


func _mat(colour: Color) -> StandardMaterial3D:
	if not _mats.has(colour):
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = 0.9
		_mats[colour] = m
	return _mats[colour]


## Adds a box along p0 -> p1, `w` wide and `h` tall, sitting `lift` above.
func _beam(st: SurfaceTool, p0: Vector3, p1: Vector3, w: float, h: float, col: Color, lift: float) -> void:
	var dir := p1 - p0
	if dir.length() < 0.0001:
		return
	var flat := Vector3(dir.x, 0, dir.z)
	var side := (flat.normalized() if flat.length() > 0.0001 else Vector3.RIGHT).cross(Vector3.UP) * (w * 0.5)
	var up := Vector3.UP * h
	var b0 := p0 + Vector3.UP * lift
	var b1 := p1 + Vector3.UP * lift
	var v := [
		b0 - side, b0 + side, b1 + side, b1 - side,
		b0 - side + up, b0 + side + up, b1 + side + up, b1 - side + up,
	]
	var faces := [
		[4, 5, 6, 7], [0, 3, 2, 1], [0, 1, 5, 4],
		[1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7],
	]
	st.set_color(col)
	for f in faces:
		st.add_vertex(v[f[0]])
		st.add_vertex(v[f[2]])
		st.add_vertex(v[f[1]])
		st.add_vertex(v[f[0]])
		st.add_vertex(v[f[3]])
		st.add_vertex(v[f[2]])
