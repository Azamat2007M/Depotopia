class_name Hud
extends CanvasLayer
## Paper-and-cardboard style interface, built in code for the prototype.
## Later this moves to scenes with a proper Theme resource and icons.

signal tool_selected(tool: int)
signal undo_pressed
signal redo_pressed
signal pause_toggled
signal new_world_pressed

const PAPER := Color(0.99, 0.95, 0.86)
const INK := Color(0.27, 0.2, 0.14)
const ACCENT := Color(0.85, 0.45, 0.25)
const MUTED := Color(0.55, 0.47, 0.38)

const TOOL_NAMES := ["Рельсы", "Стереть", "Поднять", "Опустить", "Дерево", "Дом", "Станция", "Депо"]
const TOOL_HINTS := [
	"Ведите пальцем или мышью, чтобы проложить рельсы. Нажмите на стрелку, чтобы переключить её.",
	"Ведите по клеткам, чтобы убрать рельсы и постройки.",
	"Нажмите на клетку, чтобы поднять землю. Из воды получится остров, из холма гора.",
	"Нажмите на клетку, чтобы опустить землю. Ниже земли будет вода.",
	"Сажайте деревья на свободную землю.",
	"Ставьте дома на свободную землю, чтобы вырос городок.",
	"Поставьте станцию на рельсы: поезда будут там останавливаться.",
	"Поставьте депо на рельсы: из него выедет поезд. Нажмите на депо ещё раз, чтобы выпустить ещё один.",
]

var _hint: Label
var _toast: Label
var _tool_buttons: Array[Button] = []
var _undo: Button
var _redo: Button
var _pause: Button
var _toast_tween: Tween


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Hint for the current tool, top left.
	var card := _panel()
	card.position = Vector2(16, 16)
	root.add_child(card)
	var col := VBoxContainer.new()
	card.add_child(col)
	var title := _label(22, INK)
	title.text = "Depotopia"
	col.add_child(title)
	_hint = _label(15, MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	_hint.custom_minimum_size = Vector2(340, 0)
	col.add_child(_hint)

	# History and world controls, top right.
	var top := _panel()
	top.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top.position += Vector2(-16, 16)
	root.add_child(top)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	top.add_child(trow)
	_undo = _button("Отменить")
	_undo.pressed.connect(func(): undo_pressed.emit())
	trow.add_child(_undo)
	_redo = _button("Вернуть")
	_redo.pressed.connect(func(): redo_pressed.emit())
	trow.add_child(_redo)
	_pause = _button("Пауза")
	_pause.pressed.connect(func(): pause_toggled.emit())
	trow.add_child(_pause)
	var fresh := _button("Новый мир")
	fresh.pressed.connect(func(): new_world_pressed.emit())
	trow.add_child(fresh)

	# Building tools, bottom centre.
	var bar := _panel()
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.position.y -= 16
	root.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)
	for i in TOOL_NAMES.size():
		var b := _button(TOOL_NAMES[i])
		b.toggle_mode = true
		b.pressed.connect(func(): tool_selected.emit(i))
		row.add_child(b)
		_tool_buttons.append(b)

	# Short messages, centre top.
	_toast = _label(18, INK)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.position.y = 96
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_constant_override("outline_size", 8)
	_toast.add_theme_color_override("font_outline_color", PAPER)
	_toast.modulate.a = 0.0
	root.add_child(_toast)


func set_tool(t: int) -> void:
	for i in _tool_buttons.size():
		_tool_buttons[i].set_pressed_no_signal(i == t)
	_hint.text = TOOL_HINTS[t]


func set_paused(paused: bool) -> void:
	_pause.text = "Пуск" if paused else "Пауза"


func set_history(can_undo: bool, can_redo: bool) -> void:
	_undo.disabled = not can_undo
	_redo.disabled = not can_redo


func flash(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(12)
	sb.shadow_color = Color(0.3, 0.2, 0.1, 0.25)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 3)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _label(size: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(84, 52)
	b.add_theme_font_size_override("font_size", 16)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(10)
		sb.set_content_margin_all(8)
		match state:
			"normal":
				sb.bg_color = Color(0.95, 0.88, 0.74)
			"hover":
				sb.bg_color = Color(0.98, 0.92, 0.8)
			"pressed", "hover_pressed":
				sb.bg_color = ACCENT
			"disabled":
				sb.bg_color = Color(0.92, 0.88, 0.8)
			"focus":
				sb.draw_center = false
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", MUTED.lightened(0.3))
	return b
