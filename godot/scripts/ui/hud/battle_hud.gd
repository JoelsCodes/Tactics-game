class_name BattleHud
extends CanvasLayer
## The battle HUD for a 16:9 screen (laid out at 1920x1080, scaling with the window):
##   top left        a TURN banner and the Objectives
##   top center      the turn queue, with a message line under it; Rotate at the top right
##   bottom left     the selected or targeted unit's card (hidden when nothing else is selected); above it the damage
##                   prediction panel slides out from the left edge when a tile is aimed (ForecastPanel)
##   bottom center   the command palette
##   bottom right    the acting unit's card
## and the result panel in the middle at the end. It only shows things and reports button presses;
## BattleStage decides what they do.

signal return_pressed

## Screen space the HUD's center column covers at 1080p (turn order above, palette below), so the camera
## can frame the battlefield between them. The status cards sit in the bottom corners, beside it.
const TOP_BAND := 150
const BOTTOM_BAND := 262
const FORECAST_X := 24.0  ## the prediction panel rests at the left edge, above the Target card
const CARD_HEIGHT := 236  ## how tall the Target card (plaque and panel) stands at 1080p

var root: Control
var turn_order: TurnOrderBar
var palette: CommandPalette
var card: UnitStatusCard  ## the acting unit
var target_card: UnitStatusCard  ## a selected or targeted unit
var forecast: ForecastPanel  ## the damage prediction, above the target card
var message: Label
var result_panel: PanelContainer
var result_title: Label
var result_text: Label
var return_button: Button
var turn_label: Label  ## "TURN n" on the banner
var objective_label: Label
var tile_label: Label  ## the tile under the pointer: its height and what its ground does
var objective_panel: PanelContainer
const OBJECTIVE_WIDTH := 440.0
const OBJECTIVE_GAP := 12.0  ## the space kept between the Objectives and the turn order bar
var result: ResultScreen  ## the end-of-battle show (it owns result_panel, result_title, result_text and return_button)
var gauge: MomentumGauge  ## top right: Momentum, the Surge button and the battle speed
var callouts: CalloutLayer  ## big words over the fight, the start banner, the screen flash
var bars: UnitBars  ## the HP bars over the units
var feed: SkillFeed  ## skill training: the progress strip and the SKILL MASTERED card
var animate := true  ## off in tests: the result show is in its final state at once


func _ready() -> void:
	layer = 10
	root = Control.new()
	root.theme = HudStyle.hud_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	bars = UnitBars.new()
	root.add_child(bars)

	var top := MarginContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_margins(top, 24, 18)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top)
	var top_col := VBoxContainer.new()
	top_col.add_theme_constant_override("separation", 8)
	top_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(top_col)
	turn_order = TurnOrderBar.new()
	top_col.add_child(turn_order)
	message = Label.new()
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.add_theme_font_size_override("font_size", HudStyle.FONT)
	message.add_theme_constant_override("outline_size", 6)
	message.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	top_col.add_child(message)
	_build_turn_banner()

	var bottom := MarginContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_margins(bottom, 24, 24)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_child(row)
	var left := Control.new()  # keeps its width when the target card is hidden, so the palette stays centered
	left.custom_minimum_size.x = UnitStatusCard.WIDTH
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)
	target_card = UnitStatusCard.new()
	target_card.caption = "Target"
	target_card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	target_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	left.add_child(target_card)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_SHRINK_END
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(center)
	palette = CommandPalette.new()
	center.add_child(palette)
	card = UnitStatusCard.new()
	card.caption = "Acting"
	card.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(card)

	forecast = ForecastPanel.new()
	forecast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	forecast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	forecast.offset_left = FORECAST_X
	forecast.offset_right = FORECAST_X + ForecastPanel.WIDTH
	forecast.offset_bottom = -(24 + CARD_HEIGHT + 10)
	root.add_child(forecast)
	forecast.set_home(FORECAST_X)
	gauge = MomentumGauge.new()
	gauge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	gauge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	gauge.offset_right = -24
	gauge.offset_left = -24 - MomentumGauge.WIDTH
	gauge.offset_top = 18
	root.add_child(gauge)
	callouts = CalloutLayer.new()
	root.add_child(callouts)
	feed = SkillFeed.new()
	root.add_child(feed)
	feed.anchor = card
	result = ResultScreen.new()
	root.add_child(result)
	result_panel = result.panel
	result_title = result.title
	result_text = result.plain
	return_button = result.button
	result.continue_pressed.connect(func(): return_pressed.emit())
	result_panel.hide()
	get_tree().node_added.connect(_wire_button)
	_wire_buttons(root)
	HudStyle.frost_panels(self)  # the game shows blurred through the panels' glass


## Top left: an arrow-shaped TURN banner and an Objectives strip fading out to the right.
func _build_turn_banner() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(0, 18)
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	var banner := TextureRect.new()
	banner.texture = load(HudStyle.UI_DIR + "steel_banner.png")
	banner.custom_minimum_size = Vector2(436, 62)
	banner.stretch_mode = TextureRect.STRETCH_KEEP
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(banner)
	turn_label = Label.new()
	Typography.apply(turn_label, Typography.Role.HEADING)
	turn_label.add_theme_color_override("font_color", Color("#f0f6ff"))
	turn_label.position = Vector2(40, 10)
	turn_label.text = "TURN 1"
	banner.add_child(turn_label)
	var obj := PanelContainer.new()
	obj.add_theme_stylebox_override("panel", HudStyle.slim_panel(28, 12))
	obj.custom_minimum_size.x = OBJECTIVE_WIDTH
	obj.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	objective_panel = obj
	obj.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(obj)
	var oc := VBoxContainer.new()
	oc.add_theme_constant_override("separation", 4)
	obj.add_child(oc)
	var head := Label.new()
	head.text = "Objectives"
	Typography.apply(head, Typography.Role.SECTION)
	head.add_theme_font_override("font", HudStyle.font(false, true))
	head.add_theme_color_override("font_color", Color("#cfe6ff"))
	oc.add_child(head)
	objective_label = Label.new()
	objective_label.text = "◆  Defeat all enemies"
	Typography.apply(objective_label, Typography.Role.BODY)
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # a long objective takes more lines, never more width
	oc.add_child(objective_label)
	tile_label = Label.new()
	tile_label.add_theme_font_size_override("font_size", 17)
	tile_label.add_theme_color_override("font_color", Color("#cfe6ff"))
	tile_label.add_theme_constant_override("outline_size", 6)
	tile_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	tile_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile_label.visible = false
	var tile_pad := MarginContainer.new()
	tile_pad.add_theme_constant_override("margin_left", 28)
	tile_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile_pad.add_child(tile_label)
	box.add_child(tile_pad)
	turn_order.item_rect_changed.connect(_fit_objective)
	_fit_objective.call_deferred()


## The Objectives never reach the turn order bar (owner, Dec 1 2026): the panel stops short of the bar's left end and its text wraps.
func _fit_objective() -> void:
	var width := OBJECTIVE_WIDTH
	var left := turn_order.get_global_rect().position.x
	if turn_order.size.x > 0.0 and left > OBJECTIVE_GAP:
		width = minf(OBJECTIVE_WIDTH, left - OBJECTIVE_GAP)
	objective_panel.custom_minimum_size.x = width
	(objective_panel.get_parent() as Control).reset_size()


## The tile under the pointer ("" hides it): its height, and what ending a turn on its ground or casting at it there does (TerrainRules).
func show_tile(text: String) -> void:
	tile_label.text = text
	tile_label.visible = text != ""


## What `show_tile` says for the cell `c` of `grid`.
static func tile_text(grid: TacticalGrid, c: Vector2i) -> String:
	if grid == null or c == TacticalGrid.NO_CELL or not grid.in_bounds(c) or grid.is_void(c):
		return ""
	var out := "Height %s" % String.num(grid.height(c), 1).trim_suffix(".0")
	var r := TerrainRules.rule(grid, c)
	if r.is_empty():
		return out
	var effects: Array[String] = []
	if int(r.get("slow", 0)) > 0:
		effects.append("-%d Move next turn" % int(r.slow))
	var looks := {"spark": "Lightning", "fire": "Fire", "ice": "Ice"}
	for k in r.get("look", {}):
		var pct := roundi((float(r.look[k]) - 1.0) * 100.0)
		effects.append("%s %s%d%%" % [looks.get(k, k), "+" if pct > 0 else "", pct])
	return "%s  ·  %s: %s" % [out, r.name, ", ".join(effects)]


func set_turn(n: int) -> void:
	turn_label.text = "TURN %d" % n


func set_objective(text: String) -> void:
	objective_label.text = "◆  " + text


func say(text: String) -> void:
	message.text = text


## The damage prediction for the aimed tile (a DamageForecast; an empty one hides the panel).
func show_forecast(f: DamageForecast) -> void:
	forecast.show_forecast(f)


func hide_forecast() -> void:
	forecast.hide_forecast()


## The end-of-battle show (ResultScreen): the outcome, the grade and its feats, a row per unit with its XP, the rewards.
func show_result(summary: BattleSummary) -> void:
	palette.hide_palette()
	target_card.show_unit(null)
	hide_forecast()
	gauge.hide()
	bars.hide()
	feed.hide()
	card.show_unit(null)
	message.text = ""
	result.animate = animate
	result_panel.show()
	result.show_summary(summary)


## Every button of the HUD ticks when the mouse comes over it and clicks when pressed (CombatAudio: ui_hover, ui_click).
func _wire_buttons(n: Node) -> void:
	_wire_button(n)
	for c in n.get_children():
		_wire_buttons(c)


func _wire_button(n: Node) -> void:
	if not (n is BaseButton) or n.has_meta("ui_sound") or not is_ancestor_of(n):
		return
	n.set_meta("ui_sound", true)
	var b := n as BaseButton
	b.mouse_entered.connect(func():
		if not b.disabled and b.is_visible_in_tree():
			CombatAudio.play(self, "ui_hover"))
	if b != return_button:
		b.pressed.connect(func(): CombatAudio.play(self, "ui_click"))


func _margins(m: MarginContainer, x: int, y: int) -> void:
	m.add_theme_constant_override("margin_left", x)
	m.add_theme_constant_override("margin_right", x)
	m.add_theme_constant_override("margin_top", y)
	m.add_theme_constant_override("margin_bottom", y)
