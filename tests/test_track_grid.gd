extends SceneTree
## Headless logic tests. Run:
##   godot --headless --path . --script res://tests/test_track_grid.gd

var failures := 0


func _init() -> void:
	_test_link_and_erase()
	_test_undo_redo()
	_test_heights()
	_test_routing()
	_test_buildings()
	_test_save_load()
	if failures == 0:
		print("ALL TESTS PASSED")
	else:
		print("%d TEST(S) FAILED" % failures)
	quit(1 if failures > 0 else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", what)


func _line(g: TrackGrid, cells: Array) -> Array:
	var errs := []
	g.begin_stroke()
	for i in cells.size() - 1:
		errs.append(g.link(cells[i], cells[i + 1]))
	g.end_stroke()
	return errs


func _test_link_and_erase() -> void:
	var g := TrackGrid.new(5, 5)
	_line(g, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)])
	check(g.mask(Vector2i(1, 0)) == (1 << TrackGrid.E) | (1 << TrackGrid.W), "straight mask")
	check(g.connected(Vector2i(0, 0), Vector2i(2, 0)), "line connects ends")
	g.begin_stroke()
	g.erase(Vector2i(1, 0))
	g.end_stroke()
	check(not g.connected(Vector2i(0, 0), Vector2i(2, 0)), "erase breaks line")
	check(g.mask(Vector2i(0, 0)) == 0, "lone neighbour track cleared")
	check(g.link(Vector2i(0, 0), Vector2i(2, 2)) != "", "non-adjacent link refused")


func _test_undo_redo() -> void:
	var g := TrackGrid.new(5, 5)
	_line(g, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)])
	_line(g, [Vector2i(1, 1), Vector2i(2, 1)])
	check(g.track_count() == 4, "two strokes, four cells")
	g.undo()
	check(g.track_count() == 3, "undo removes second stroke only")
	check(not g.has_side(Vector2i(1, 1), TrackGrid.E), "undo restores side")
	g.begin_stroke()
	g.raise(Vector2i(4, 4), 1)
	g.end_stroke()
	check(g.ground(Vector2i(4, 4)) == 1, "raise land")
	g.undo()
	check(g.ground(Vector2i(4, 4)) == 0, "undo terrain")
	g.redo()
	check(g.ground(Vector2i(4, 4)) == 1, "redo terrain")


func _test_heights() -> void:
	# Water in the middle becomes a level bridge.
	var g := TrackGrid.new(5, 1)
	g.terrain[Vector2i(2, 0)] = TrackGrid.WATER
	var errs := _line(g, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)])
	check(errs.all(func(e): return e == ""), "bridge over water allowed")
	check(g.is_raised(Vector2i(2, 0)) and g.level(Vector2i(2, 0)) == 0, "bridge stays level")

	# A tall hill: the line goes in as a tunnel instead of climbing.
	var h := TrackGrid.new(5, 1)
	h.terrain[Vector2i(2, 0)] = 3
	_line(h, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)])
	check(h.level(Vector2i(2, 0)) == 1, "climbs one step per cell")
	check(h.is_tunnel(Vector2i(2, 0)), "tunnel into the hill")
	check(h.raise(Vector2i(2, 0), 1) != "", "cannot dig under existing track")

	# Joining two existing lines more than one step apart is refused.
	var s := TrackGrid.new(3, 1)
	s.levels[Vector2i(0, 0)] = 0
	s.masks[Vector2i(0, 0)] = 0
	s.terrain[Vector2i(1, 0)] = 3
	_line(s, [Vector2i(1, 0), Vector2i(2, 0)])
	check(s.level(Vector2i(1, 0)) == 3, "track on hilltop")
	check(s.link(Vector2i(0, 0), Vector2i(1, 0)) != "", "too steep refused")


func _test_routing() -> void:
	var g := TrackGrid.new(5, 5)
	_line(g, [Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 1)])
	_line(g, [Vector2i(1, 1), Vector2i(1, 2)])
	var c := Vector2i(1, 1)
	check(g.is_switch(c), "three sides make a switch")
	check(g.choose_exit(c, TrackGrid.W) == TrackGrid.E, "switch default goes straight")
	g.toggle_switch(c)
	check(g.choose_exit(c, TrackGrid.W) == TrackGrid.S, "toggled switch takes branch")
	check(g.choose_exit(Vector2i(0, 1), TrackGrid.E) == TrackGrid.E, "dead end turns back")


func _test_buildings() -> void:
	var g := TrackGrid.new(4, 1)
	check(g.place(Vector2i(0, 0), TrackGrid.Build.STATION) != "", "station needs track")
	g.place(Vector2i(1, 0), TrackGrid.Build.TREE)
	check(g.link(Vector2i(0, 0), Vector2i(1, 0)) == "", "track clears a tree")
	check(g.build(Vector2i(1, 0)) == TrackGrid.Build.NONE, "tree removed")
	g.place(Vector2i(3, 0), TrackGrid.Build.HOUSE)
	check(g.link(Vector2i(2, 0), Vector2i(3, 0)) != "", "houses block track")
	check(g.place(Vector2i(0, 0), TrackGrid.Build.DEPOT) == "", "depot on track")


func _test_save_load() -> void:
	var g := TrackGrid.new(8, 6)
	g.generate(3)
	_line(g, [Vector2i(3, 3), Vector2i(4, 3)])
	var data := g.to_dict()
	var copy := TrackGrid.new()
	check(copy.from_dict(JSON.parse_string(JSON.stringify(data))), "load ok")
	check(copy.to_dict() == data, "save/load round trip")
