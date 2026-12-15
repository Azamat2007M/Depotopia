class_name TrackGrid
extends RefCounted
## The whole sandbox world as data: terrain height, track and buildings per
## cell, with undo/redo and save/load. No nodes, so it is easy to test.
##
## Terrain height: -1 is water, 0..MAX_HEIGHT is land.
## Track level: the height the rails run at in a cell. It normally equals the
## terrain, but stays level over water (a bridge), runs below a hill
## (a tunnel) or above a valley (a viaduct).

signal cells_changed(cells: Array)

enum { N = 0, E = 1, S = 2, W = 3 }
enum Build { NONE, TREE, HOUSE, STATION, DEPOT }

const DIR_VEC: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const WATER := -1
const MAX_HEIGHT := 4
const LEVEL_H := 0.3          # world units per height step
const MAX_HISTORY := 300

var width: int
var height: int
var terrain: Dictionary = {}       # Vector2i -> int, missing = 0
var masks: Dictionary = {}         # Vector2i -> int bitmask of connected sides
var levels: Dictionary = {}        # Vector2i -> int track level
var builds: Dictionary = {}        # Vector2i -> int (Build)
var switch_state: Dictionary = {}  # Vector2i -> int

var _undo: Array = []
var _redo: Array = []
var _stroke: Dictionary = {}
var _stroke_open := false


func _init(w: int = 24, h: int = 18) -> void:
	width = w
	height = h


static func opposite(d: int) -> int:
	return (d + 2) % 4


static func dir_between(a: Vector2i, b: Vector2i) -> int:
	var diff := b - a
	for d in 4:
		if DIR_VEC[d] == diff:
			return d
	return -1


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func ground(c: Vector2i) -> int:
	return terrain.get(c, 0)


func is_water(c: Vector2i) -> bool:
	return ground(c) == WATER


func mask(c: Vector2i) -> int:
	return masks.get(c, 0)


func level(c: Vector2i) -> int:
	return levels.get(c, maxi(ground(c), 0))


func build(c: Vector2i) -> int:
	return builds.get(c, Build.NONE)


func has_side(c: Vector2i, d: int) -> bool:
	return (mask(c) >> d) & 1 == 1


func sides(c: Vector2i) -> Array[int]:
	var out: Array[int] = []
	for d in 4:
		if has_side(c, d):
			out.append(d)
	return out


func track_count() -> int:
	return masks.size()


func is_tunnel(c: Vector2i) -> bool:
	return masks.has(c) and level(c) < ground(c)


## Bridge over water or viaduct over low ground.
func is_raised(c: Vector2i) -> bool:
	return masks.has(c) and level(c) > ground(c)


# ---------- history ----------

func begin_stroke() -> void:
	_stroke = {}
	_stroke_open = true


func end_stroke() -> bool:
	if not _stroke_open:
		return false
	_stroke_open = false
	var before := _stroke
	_stroke = {}
	var after := {}
	var changed := false
	for c in before:
		after[c] = _cell_state(c)
		if after[c] != before[c]:
			changed = true
	if changed:
		_undo.append({"before": before, "after": after})
		if _undo.size() > MAX_HISTORY:
			_undo.pop_front()
		_redo.clear()
	return changed


func _cell_state(c: Vector2i) -> Array:
	return [terrain.get(c, 0), masks.get(c, 0), levels.get(c, null), builds.get(c, 0), switch_state.get(c, 0)]


func _set_state(c: Vector2i, s: Array) -> void:
	_put(terrain, c, s[0], 0)
	_put(masks, c, s[1], 0)
	if s[2] == null:
		levels.erase(c)
	else:
		levels[c] = s[2]
	_put(builds, c, s[3], 0)
	_put(switch_state, c, s[4], 0)


static func _put(d: Dictionary, c: Vector2i, v: Variant, empty: Variant) -> void:
	if v == empty:
		d.erase(c)
	else:
		d[c] = v


func _remember(c: Vector2i) -> void:
	if _stroke_open and not _stroke.has(c):
		_stroke[c] = _cell_state(c)


func can_undo() -> bool:
	return not _undo.is_empty()


func can_redo() -> bool:
	return not _redo.is_empty()


func undo() -> void:
	if _undo.is_empty():
		return
	var cmd: Dictionary = _undo.pop_back()
	_apply(cmd["before"])
	_redo.append(cmd)


func redo() -> void:
	if _redo.is_empty():
		return
	var cmd: Dictionary = _redo.pop_back()
	_apply(cmd["after"])
	_undo.append(cmd)


func _apply(state: Dictionary) -> void:
	for c in state:
		_set_state(c, state[c])
	cells_changed.emit(state.keys())


# ---------- track editing ----------

## Joins two neighbouring cells with track. Returns "" on success or a short
## reason it was not possible (shown to the player).
func link(a: Vector2i, b: Vector2i) -> String:
	var d := dir_between(a, b)
	if d < 0 or not in_bounds(a) or not in_bounds(b):
		return "out"
	if has_side(a, d) and has_side(b, opposite(d)):
		return ""
	for c in [a, b]:
		if build(c) == Build.HOUSE:
			return "Здесь стоит дом"
	var la := _level_for_new(a, -1)
	var lb := _level_for_new(b, la)
	if absi(la - lb) > 1:
		return "Слишком круто: рельсы поднимаются на одну ступень за клетку"
	_remember(a)
	_remember(b)
	for c in [a, b]:
		if build(c) == Build.TREE:
			builds.erase(c)  # trees make way for the railway
	if not masks.has(a):
		levels[a] = la
	if not masks.has(b):
		levels[b] = lb
	masks[a] = mask(a) | (1 << d)
	masks[b] = mask(b) | (1 << opposite(d))
	cells_changed.emit([a, b])
	return ""


## Track level a new cell gets when rails arrive from a cell at `from_level`
## (-1 when it is the first cell of a stroke).
func _level_for_new(c: Vector2i, from_level: int) -> int:
	if masks.has(c):
		return level(c)
	var g := maxi(ground(c), 0)
	if from_level < 0:
		return g
	if is_water(c):
		return from_level  # bridges stay level
	return clampi(g, from_level - 1, from_level + 1)


## Removes everything built in a cell (track and buildings).
func erase(c: Vector2i) -> bool:
	if not masks.has(c) and build(c) == Build.NONE:
		return false
	var touched: Array = [c]
	_remember(c)
	for d in sides(c):
		var n: Vector2i = c + DIR_VEC[d]
		if has_side(n, opposite(d)):
			_remember(n)
			masks[n] = mask(n) & ~(1 << opposite(d))
			if masks[n] == 0:
				_clear_track(n)
			touched.append(n)
	_clear_track(c)
	builds.erase(c)
	cells_changed.emit(touched)
	return true


func _clear_track(c: Vector2i) -> void:
	masks.erase(c)
	levels.erase(c)
	switch_state.erase(c)
	if build(c) in [Build.STATION, Build.DEPOT]:
		builds.erase(c)


func is_switch(c: Vector2i) -> bool:
	return sides(c).size() == 3


func toggle_switch(c: Vector2i) -> bool:
	if not is_switch(c):
		return false
	_remember(c)
	switch_state[c] = (switch_state.get(c, 0) + 1) % 2
	cells_changed.emit([c])
	return true


# ---------- terrain and buildings ----------

func raise(c: Vector2i, by: int) -> String:
	if not in_bounds(c):
		return "out"
	if masks.has(c):
		return "Сначала уберите рельсы с этой клетки"
	var h := clampi(ground(c) + by, WATER, MAX_HEIGHT)
	if h == ground(c):
		return ""
	_remember(c)
	_put(terrain, c, h, 0)
	if h == WATER:
		builds.erase(c)
	cells_changed.emit([c])
	return ""


func place(c: Vector2i, kind: int) -> String:
	if not in_bounds(c):
		return "out"
	if kind in [Build.STATION, Build.DEPOT]:
		if not masks.has(c) or is_tunnel(c) or is_raised(c):
			return "Станцию и депо ставят на рельсы на земле"
	elif masks.has(c) or is_water(c):
		return "Дома и деревья ставят на свободную землю"
	if build(c) == kind:
		return ""
	_remember(c)
	builds[c] = kind
	cells_changed.emit([c])
	return ""


# ---------- train routing ----------

## Which side a train leaves a cell by, having entered from `entry`.
## Returns `entry` itself when the train must turn back (dead end).
func choose_exit(c: Vector2i, entry: int) -> int:
	var exits: Array[int] = []
	for d in sides(c):
		if d != entry:
			exits.append(d)
	if exits.is_empty():
		return entry
	if exits.size() == 1:
		return exits[0]
	var straight := opposite(entry)
	if sides(c).size() == 4 and exits.has(straight):
		return straight  # crossing: go straight over
	# A switch: state 0 prefers going straight, state 1 takes the other track.
	if exits.has(straight):
		exits.erase(straight)
		exits.push_front(straight)
	return exits[switch_state.get(c, 0) % exits.size()]


## (x, z) point at fraction t on the route through cell `c` from side `entry`
## to side `exit`. Cell (0,0) is centred at (0.5, 0.5).
static func route_point(c: Vector2i, entry: int, exit: int, t: float) -> Vector2:
	var centre := Vector2(c.x + 0.5, c.y + 0.5)
	var a := centre + Vector2(DIR_VEC[entry]) * 0.5
	var b := centre + Vector2(DIR_VEC[exit]) * 0.5
	if entry == exit:  # dead end: in towards the centre and back out
		var stop := centre - Vector2(DIR_VEC[entry]) * 0.1
		return a.lerp(stop, t * 2.0) if t < 0.5 else stop.lerp(a, (t - 0.5) * 2.0)
	if exit == opposite(entry):
		return a.lerp(b, t)
	var u := 1.0 - t
	return a * u * u + centre * 2.0 * u * t + b * t * t


static func route_length(entry: int, exit: int) -> float:
	if exit == opposite(entry):
		return 1.0
	return 0.8


## Rail height at the edge of cell `c` on side `d`: halfway to the neighbour,
## so slopes are smooth.
func edge_y(c: Vector2i, d: int) -> float:
	var n: Vector2i = c + DIR_VEC[d]
	var l := float(level(c))
	if has_side(c, d) and has_side(n, opposite(d)):
		l = (l + level(n)) * 0.5
	return l * LEVEL_H


func route_y(c: Vector2i, entry: int, exit: int, t: float) -> float:
	if entry == exit:
		return float(level(c)) * LEVEL_H
	return lerpf(edge_y(c, entry), edge_y(c, exit), t)


func connected(a: Vector2i, b: Vector2i) -> bool:
	if not masks.has(a) or not masks.has(b):
		return false
	var seen := {a: true}
	var queue: Array[Vector2i] = [a]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_front()
		if c == b:
			return true
		for d in sides(c):
			var n: Vector2i = c + DIR_VEC[d]
			if not seen.has(n) and has_side(n, opposite(d)):
				seen[n] = true
				queue.append(n)
	return false


# ---------- world generation and saving ----------

func clear_all() -> void:
	terrain.clear()
	masks.clear()
	levels.clear()
	builds.clear()
	switch_state.clear()
	_undo.clear()
	_redo.clear()


## A gentle starting archipelago, the same every time for a given seed.
func generate(seed_value: int = 7) -> void:
	clear_all()
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.09
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var centre := Vector2(width, height) * 0.5
	for y in height:
		for x in width:
			var c := Vector2i(x, y)
			var edge := (Vector2(x + 0.5, y + 0.5) - centre) / centre
			var v := noise.get_noise_2d(x, y) * 1.4 + 0.45 - edge.length_squared() * 0.9
			var h := WATER
			if v > 0.0:
				h = 0
			if v > 0.28:
				h = 1
			if v > 0.48:
				h = 2
			if v > 0.64:
				h = 3
			if v > 0.78:
				h = 4
			_put(terrain, c, h, 0)
			if h >= 0 and rng.randf() < 0.1 + 0.1 * h:
				builds[c] = Build.TREE


func to_dict() -> Dictionary:
	var cells := []
	for y in height:
		for x in width:
			var c := Vector2i(x, y)
			var s := _cell_state(c)
			if s != [0, 0, null, 0, 0]:
				cells.append([x, y] + s)
	return {"version": 1, "width": width, "height": height, "cells": cells}


func from_dict(data: Dictionary) -> bool:
	if int(data.get("version", 0)) != 1:
		return false
	clear_all()
	width = int(data["width"])
	height = int(data["height"])
	for row in data["cells"]:
		var lvl: Variant = row[4]
		_set_state(Vector2i(int(row[0]), int(row[1])),
				[int(row[2]), int(row[3]), null if lvl == null else int(lvl), int(row[5]), int(row[6])])
	return true
