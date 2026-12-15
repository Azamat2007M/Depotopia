class_name CameraRig
extends Node3D
## Orbit camera for a tabletop diorama: pan, zoom, rotate in 90° steps.
## Mouse: right or middle drag pans, wheel zooms, Q/E rotate.
## Touch: two-finger drag pans, pinch zooms.

var target := Vector3.ZERO
var distance := 11.0
var yaw := 0.0
var pitch := deg_to_rad(52.0)
var bounds := Rect2(0, 0, 12, 10)

var _yaw_goal := 0.0
var _panning := false
var _touches := {}
var _pinch_start := 0.0
var _dist_at_pinch := 0.0
@onready var cam: Camera3D = Camera3D.new()


func _ready() -> void:
	cam.fov = 40.0
	add_child(cam)
	_apply()


func focus(rect: Rect2) -> void:
	bounds = rect
	target = Vector3(rect.get_center().x, 0, rect.get_center().y)
	distance = maxf(rect.size.x, rect.size.y) * 0.85
	_apply()


func _process(delta: float) -> void:
	yaw = lerp_angle(yaw, _yaw_goal, 1.0 - exp(-10.0 * delta))
	_apply()


func _apply() -> void:
	var offset := Vector3(0, sin(pitch), cos(pitch)) * distance
	offset = offset.rotated(Vector3.UP, yaw)
	cam.position = target + offset
	cam.look_at(target, Vector3.UP)


func rotate_step(dir: int) -> void:
	_yaw_goal += dir * PI / 2.0


func _pan(screen_delta: Vector2) -> void:
	var scale := distance * 0.0016
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	target -= (right * screen_delta.x + fwd * screen_delta.y) * scale
	target.x = clampf(target.x, bounds.position.x, bounds.end.x)
	target.z = clampf(target.z, bounds.position.y, bounds.end.y)


func _zoom(factor: float) -> void:
	distance = clampf(distance * factor, 4.0, 32.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_panning = mb.pressed
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(0.9)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.1)
	elif event is InputEventMouseMotion and _panning:
		_pan((event as InputEventMouseMotion).relative)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_Q:
			rotate_step(-1)
		elif event.keycode == KEY_E:
			rotate_step(1)
	elif event is InputEventPanGesture:
		_pan((event as InputEventPanGesture).delta * 20.0)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / (event as InputEventMagnifyGesture).factor)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
		else:
			_touches.erase(st.index)
		if _touches.size() == 2:
			_pinch_start = _touch_spread()
			_dist_at_pinch = distance
	elif event is InputEventScreenDrag and _touches.size() >= 2:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		_pan(sd.relative * 0.5)
		var spread := _touch_spread()
		if _pinch_start > 1.0 and spread > 1.0:
			distance = clampf(_dist_at_pinch * _pinch_start / spread, 4.0, 32.0)


func _touch_spread() -> float:
	var pts := _touches.values()
	return (pts[0] as Vector2).distance_to(pts[1])


## True while two fingers are down, so the game should not draw track.
func is_multi_touch() -> bool:
	return _touches.size() >= 2
