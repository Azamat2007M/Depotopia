extends SceneTree
## Builds a small sample railway in a fixed world, runs the trains for a few
## seconds and saves build/screenshot.png. Needs a display (xvfb-run works):
##   godot --path . --rendering-driver opengl3 --script res://tests/screenshot.gd

var main: Node
var frames := 0


func _initialize() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://world.json"))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 3:
		_build_sample()
	if frames == 240:
		var img := root.get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
		img.save_png("res://build/screenshot.png")
		print("saved; trains: ", main.trains.size(), " tracks: ", main.grid.track_count())
		quit(0)
	return false


func _build_sample() -> void:
	var g: TrackGrid = main.grid
	g.generate(7)
	main._renderer.rebuild_all()
	var loop: Array[Vector2i] = []
	for x in range(6, 18):
		loop.append(Vector2i(x, 5))
	for y in range(6, 13):
		loop.append(Vector2i(17, y))
	for x in range(16, 5, -1):
		loop.append(Vector2i(x, 12))
	for y in range(11, 4, -1):
		loop.append(Vector2i(6, y))
	g.begin_stroke()
	var fails := 0
	for i in loop.size() - 1:
		if g.link(loop[i], loop[i + 1]) != "":
			fails += 1
	for c in [Vector2i(9, 8), Vector2i(10, 8), Vector2i(11, 8), Vector2i(10, 9), Vector2i(12, 9)]:
		g.erase(c)
		if g.ground(c) < 0:
			g.raise(c, 1)
		g.place(c, TrackGrid.Build.HOUSE)
	g.place(Vector2i(12, 12), TrackGrid.Build.STATION)
	g.place(Vector2i(9, 5), TrackGrid.Build.DEPOT)
	g.end_stroke()
	print("link failures: ", fails)
	main._spawn_train(Vector2i(9, 5))
	main._spawn_train(Vector2i(17, 9))
