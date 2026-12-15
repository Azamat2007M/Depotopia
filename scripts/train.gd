class_name Train
extends Node3D
## A small toy train that follows the track graph cell by cell.

signal entered_cell(train: Train, cell: Vector2i)

const WAGON_GAP := 0.42
const TRAIL_STEP := 0.02

@export var speed := 1.4  # cells per second
var grid: TrackGrid
var cell: Vector2i
var entry := 0
var exit := 0
var t := 0.0
var running := true
var visited: Dictionary = {}
var wait := 0.0  # seconds left standing at a station
var _stop_pending := false

var _cars: Array[Node3D] = []
var _trail: Array[Vector3] = []


func setup(g: TrackGrid, start: Vector2i, colour: Color, wagons: int = 2) -> void:
	grid = g
	cell = start
	var s := grid.sides(start)
	entry = s[0] if not s.is_empty() else TrackGrid.W
	exit = grid.choose_exit(cell, entry)
	_cars.append(_make_loco(colour))
	for i in wagons:
		_cars.append(_make_wagon(colour.lightened(0.35 + 0.1 * i)))
	for car in _cars:
		add_child(car)
	var p := _head()
	for i in 80:
		_trail.append(p)
	entered_cell.emit.call_deferred(self, cell)


func _physics_process(delta: float) -> void:
	if not running or grid == null:
		return
	if grid.mask(cell) == 0:
		return  # track removed under us: wait until it is rebuilt
	if wait > 0.0:
		wait -= delta
		return
	t += delta * speed / TrackGrid.route_length(entry, exit)
	while t >= 1.0:
		t -= 1.0
		_advance()
	if _stop_pending and t >= 0.5:
		_stop_pending = false
		wait = 1.6
	_record(_head())
	_place_cars()


func _advance() -> void:
	var next: Vector2i = cell + TrackGrid.DIR_VEC[exit]
	var back := TrackGrid.opposite(exit)
	if grid.has_side(cell, exit) and grid.has_side(next, back):
		cell = next
		entry = back
	else:
		# Dead end or broken track: turn round inside this cell.
		entry = exit
	exit = grid.choose_exit(cell, entry)
	visited[cell] = true
	_stop_pending = grid.build(cell) == TrackGrid.Build.STATION
	entered_cell.emit(self, cell)


func _head() -> Vector3:
	var p := TrackGrid.route_point(cell, entry, exit, t)
	return Vector3(p.x, grid.route_y(cell, entry, exit, t) + 0.05, p.y)


func _record(p: Vector3) -> void:
	if _trail.is_empty() or _trail[0].distance_to(p) >= TRAIL_STEP:
		_trail.push_front(p)
		if _trail.size() > 200:
			_trail.pop_back()


func _sample_trail(dist: float) -> Vector3:
	var walked := 0.0
	for i in _trail.size() - 1:
		var seg := _trail[i].distance_to(_trail[i + 1])
		if walked + seg >= dist and seg > 0.0:
			return _trail[i].lerp(_trail[i + 1], (dist - walked) / seg)
		walked += seg
	return _trail[-1]


func _place_cars() -> void:
	for i in _cars.size():
		var front := _sample_trail(i * WAGON_GAP)
		var back := _sample_trail(i * WAGON_GAP + 0.2)
		var car := _cars[i]
		car.global_position = (front + back) * 0.5
		if front.distance_to(back) > 0.001:
			car.look_at(front + (front - back), Vector3.UP)


func _make_loco(colour: Color) -> Node3D:
	var root := Node3D.new()
	_box(root, Vector3(0.22, 0.14, 0.34), Vector3(0, 0.1, 0.02), colour)
	_box(root, Vector3(0.24, 0.2, 0.14), Vector3(0, 0.17, 0.12), colour.darkened(0.2))
	_box(root, Vector3(0.26, 0.03, 0.17), Vector3(0, 0.285, 0.12), Color(0.2, 0.2, 0.22))
	var chimney := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.04
	cyl.bottom_radius = 0.03
	cyl.height = 0.1
	chimney.mesh = cyl
	chimney.position = Vector3(0, 0.22, -0.1)
	chimney.material_override = _mat(Color(0.2, 0.2, 0.22))
	root.add_child(chimney)
	_wheels(root)
	return root


func _make_wagon(colour: Color) -> Node3D:
	var root := Node3D.new()
	_box(root, Vector3(0.22, 0.13, 0.3), Vector3(0, 0.1, 0), colour)
	_box(root, Vector3(0.18, 0.05, 0.26), Vector3(0, 0.19, 0), Color(0.93, 0.86, 0.68))
	_wheels(root)
	return root


func _wheels(root: Node3D) -> void:
	for z in [-0.1, 0.1]:
		_box(root, Vector3(0.26, 0.06, 0.06), Vector3(0, 0.03, z), Color(0.15, 0.15, 0.17))


func _box(root: Node3D, size: Vector3, pos: Vector3, colour: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = _mat(colour)
	root.add_child(mi)


static var _mat_cache := {}


static func _mat(colour: Color) -> StandardMaterial3D:
	if not _mat_cache.has(colour):
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = 0.6
		_mat_cache[colour] = m
	return _mat_cache[colour]
