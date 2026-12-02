class_name RibbonTab
extends Button
## A bookmark ribbon hanging from the top of the screen (Dec 2026 menu redesign): dark lacquer when idle, rising a little on hover, and
## dropping down in parchment with a gilt diamond when it is the page shown. A toggle button, so keyboard, pad and mouse all work.

const DROP := 14.0
var _drop := 0.0


func _init() -> void:
	toggle_mode = true
	focus_mode = Control.FOCUS_ALL
	custom_minimum_size = Vector2(150, 72)
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(st, StyleBoxEmpty.new())
	add_theme_font_override("font", MenuKit.font(true))
	add_theme_font_size_override("font_size", 16)
	for k in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		add_theme_color_override(k, Color(0, 0, 0, 0))  # the label is drawn by the ribbon itself (it moves with it)


func _process(delta: float) -> void:
	var to := DROP if button_pressed else (6.0 if is_hovered() or has_focus() else 0.0)
	if absf(_drop - to) > 0.05:
		_drop = lerpf(_drop, to, 1.0 - exp(-14.0 * delta))
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y - DROP + _drop
	var notch := 12.0
	var pts := PackedVector2Array([Vector2(0, -2), Vector2(w, -2), Vector2(w, h), Vector2(w / 2.0, h - notch), Vector2(0, h)])
	var on := button_pressed
	var face := MenuKit.PAPER if on else Color("#171922")
	draw_colored_polygon(pts, face)
	var edge := MenuKit.GOLD if on or has_focus() else Color("#2e3040")
	pts.append(Vector2(0, -2))
	draw_polyline(pts, edge, 1.5 if on else 1.0, true)
	if on:
		draw_colored_polygon(PackedVector2Array([Vector2(w / 2.0, h - notch - 14), Vector2(w / 2.0 + 4, h - notch - 10), Vector2(w / 2.0, h - notch - 6), Vector2(w / 2.0 - 4, h - notch - 10)]), MenuKit.GOLD.darkened(0.15))
	var f := MenuKit.font(true)
	var col := MenuKit.INK if on else (MenuKit.GOLD_BRIGHT if is_hovered() or has_focus() else MenuKit.PARCHMENT_DIM)
	draw_string(f, Vector2(0, h * 0.5 - 2), text.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, w, 15, col)
