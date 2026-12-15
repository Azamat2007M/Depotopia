extends Node3D
## Relaxing railway sandbox: shape the islands, lay track, build depots,
## stations and towns, then watch the trains run. No goals, no timers.

enum Tool { RAILS, ERASE, RAISE, LOWER, TREE, HOUSE, STATION, DEPOT }

const TRAIN_COLOURS := [
	Color(0.8, 0.25, 0.22), Color(0.2, 0.45, 0.75), Color(0.25, 0.6, 0.35),
	Color(0.85, 0.65, 0.2), Color(0.55, 0.35, 0.65), Color(0.2, 0.2, 0.25),
]
const MAX_TRAINS := 12
const SAVE_PATH := "user://world.json"
const WORLD_W := 24
const WORLD_H := 18

var grid: TrackGrid
var tool := Tool.RAILS
var trains: Array[Train] = []

var _renderer: WorldRenderer
var _train_root: Node3D
var _drawing := false
var _moved := false
var _last_cell := Vector2i(-1, -1)
var _press_cell := Vector2i(-1, -1)
var _painted := {}
var _paused := false

@onready var rig: CameraRig = CameraRig.new()
@onready var hud: Hud = Hud.new()


func _ready() -> void:
	_setup_environment()
	add_child(rig)
	add_child(hud)
	hud.tool_selected.connect(_select_tool)
	hud.undo_pressed.connect(_undo)
	hud.redo_pressed.connect(_redo)
	hud.pause_toggled.connect(_toggle_pause)
	hud.new_world_pressed.connect(new_world)

	grid = TrackGrid.new(WORLD_W, WORLD_H)
	if not _load():
		grid.generate(randi())
	_build_table()
	_renderer = WorldRenderer.new()
	add_child(_renderer)
	_renderer.setup(grid)
	_train_root = Node3D.new()
	add_child(_train_root)
	grid.cells_changed.connect(func(_c): _refresh_history())
	for c in grid.builds:
		if grid.build(c) == TrackGrid.Build.DEPOT:
			_spawn_train(c)
	rig.focus(Rect2(0, 0, grid.width, grid.height))
	_select_tool(Tool.RAILS)
	_refresh_history()


func new_world() -> void:
	for tr in trains:
		tr.queue_free()
	trains.clear()
	grid.generate(randi())
	_renderer.rebuild_all()
	_save()
	_refresh_history()
	hud.flash("Новый мир готов")


# ---------- scene ----------

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.93, 0.85, 0.72)
	# Sky only lights the scene: blue from above, warm bounce from below.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.7, 0.9)
	sky_mat.sky_horizon_color = Color(0.95, 0.86, 0.74)
	sky_mat.ground_horizon_color = Color(0.85, 0.75, 0.6)
	sky_mat.ground_bottom_color = Color(0.55, 0.45, 0.35)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.42
	env.ambient_light_sky_contribution = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.glow_enabled = false
	env.glow_intensity = 0.2
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.2
	env.adjustment_contrast = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.88, 0.72)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	sun.shadow_blur = 1.6
	sun.shadow_opacity = 0.9
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 45.0
	sun.rotation_degrees = Vector3(-42, -40, 0)
	add_child(sun)


func _build_table() -> void:
	var w := float(grid.width)
	var h := float(grid.height)
	var top := TerrainMesh.SKIRT_Y
	_plane_box(Vector3(w + 3, 0.16, h + 3), Vector3(w / 2, top - 0.08, h / 2), Color(0.55, 0.37, 0.24))
	_plane_box(Vector3(w + 3.3, 0.05, h + 3.3), Vector3(w / 2, top - 0.19, h / 2), Color(0.42, 0.28, 0.18))


func _plane_box(size: Vector3, pos: Vector3, colour: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.9
	mi.material_override = m
	add_child(mi)


# ---------- input ----------

func _unhandled_input(event: InputEvent) -> void:
	if rig.is_multi_touch():
		_finish_stroke()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_press(cell_at(event.position))
		else:
			_on_release()
	elif event is InputEventMouseMotion and _drawing:
		_on_drag(cell_at(event.position))
	elif event is InputEventKey and event.pressed and not event.echo:
		var ctrl: bool = event.ctrl_pressed or event.meta_pressed
		if ctrl and event.keycode == KEY_Z and event.shift_pressed:
			_redo()
		elif ctrl and event.keycode == KEY_Z:
			_undo()
		elif ctrl and event.keycode == KEY_Y:
			_redo()
		elif event.keycode >= KEY_1 and event.keycode <= KEY_8:
			_select_tool(event.keycode - KEY_1)
		elif event.keycode == KEY_SPACE:
			_toggle_pause()


## The cell under a screen point, taking hills into account.
func cell_at(screen: Vector2) -> Vector2i:
	var cam := rig.cam
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	if dir.y >= 0.0:
		return Vector2i(-1, -1)
	var k := maxf(0.0, (from.y - (TrackGrid.MAX_HEIGHT + 1) * TrackGrid.LEVEL_H) / -dir.y)
	var last := Vector2i(-1, -1)
	while k < 200.0:
		var p := from + dir * k
		var c := Vector2i(floori(p.x), floori(p.z))
		if grid.in_bounds(c):
			last = c
			var top := maxi(grid.ground(c), 0) * TrackGrid.LEVEL_H
			if grid.masks.has(c):
				top = maxf(top, grid.level(c) * TrackGrid.LEVEL_H)
			if p.y <= top:
				return c
		if p.y < TerrainMesh.SKIRT_Y:
			break
		k += 0.04
	return last


func _on_press(c: Vector2i) -> void:
	if not grid.in_bounds(c):
		return
	_drawing = true
	_moved = false
	_press_cell = c
	_last_cell = c
	_painted = {}
	grid.begin_stroke()
	match tool:
		Tool.ERASE, Tool.RAISE, Tool.LOWER, Tool.TREE, Tool.HOUSE:
			_paint(c)
		Tool.STATION:
			_report(grid.place(c, TrackGrid.Build.STATION))
		Tool.DEPOT:
			if grid.build(c) == TrackGrid.Build.DEPOT:
				_spawn_train(c)
			else:
				var err := grid.place(c, TrackGrid.Build.DEPOT)
				_report(err)
				if err == "":
					_spawn_train(c)


func _on_drag(c: Vector2i) -> void:
	if not grid.in_bounds(c) or c == _last_cell:
		return
	_moved = true
	# Walk one cell at a time so a fast swipe leaves no gaps.
	while _last_cell != c:
		var step := c - _last_cell
		var next := _last_cell
		if absi(step.x) >= absi(step.y):
			next.x += signi(step.x)
		else:
			next.y += signi(step.y)
		if tool == Tool.RAILS:
			if not _report(grid.link(_last_cell, next)):
				_last_cell = c
				return
		elif tool in [Tool.ERASE, Tool.RAISE, Tool.LOWER, Tool.TREE, Tool.HOUSE]:
			_paint(next)
		_last_cell = next


func _paint(c: Vector2i) -> void:
	if _painted.has(c):
		return
	_painted[c] = true
	match tool:
		Tool.ERASE:
			grid.erase(c)
		Tool.RAISE:
			_report(grid.raise(c, 1))
		Tool.LOWER:
			_report(grid.raise(c, -1))
		Tool.TREE:
			_report(grid.place(c, TrackGrid.Build.TREE))
		Tool.HOUSE:
			_report(grid.place(c, TrackGrid.Build.HOUSE))


func _on_release() -> void:
	if _drawing and not _moved and tool == Tool.RAILS:
		grid.toggle_switch(_press_cell)
	_finish_stroke()


func _finish_stroke() -> void:
	if not _drawing:
		return
	_drawing = false
	if grid.end_stroke():
		_save()
	_refresh_history()


## Shows a refusal reason, if any. Returns true when the action went through.
func _report(err: String) -> bool:
	if err != "" and err != "out":
		hud.flash(err)
	return err == ""


func _select_tool(t: int) -> void:
	tool = t
	hud.set_tool(t)


func _undo() -> void:
	grid.undo()
	_save()
	_refresh_history()


func _redo() -> void:
	grid.redo()
	_save()
	_refresh_history()


func _toggle_pause() -> void:
	_paused = not _paused
	for tr in trains:
		tr.running = not _paused
	hud.set_paused(_paused)


func _refresh_history() -> void:
	hud.set_history(grid.can_undo(), grid.can_redo())


# ---------- trains ----------

func _spawn_train(c: Vector2i) -> void:
	if grid.mask(c) == 0:
		return
	if trains.size() >= MAX_TRAINS:
		hud.flash("Поездов уже много: %d" % MAX_TRAINS)
		return
	var tr := Train.new()
	_train_root.add_child(tr)
	tr.setup(grid, c, TRAIN_COLOURS[trains.size() % TRAIN_COLOURS.size()])
	tr.running = not _paused
	trains.append(tr)


# ---------- saving ----------

func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(grid.to_dict()))


func _load() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return data is Dictionary and grid.from_dict(data)
