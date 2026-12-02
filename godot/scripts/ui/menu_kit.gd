class_name MenuKit
extends RefCounted
## The look of the out-of-battle menus (Dec 2026 redesign, owner: "the same level of art and animation" as the chassis screen; mock-up
## "Hollowmark Menu Redesign"). A dark room lit by what you are looking at (backdrop: the wall, a colour wash, a floor, slow dust); content
## on parchment cards in ink with a hairline gilt edge (frame / panel_box: an InkCard, which inks whatever is put on it); lacquer cards on the
## wall for things you pick (steel_plate); Cinzel titles; wax seals; rows that hand over one after another (reveal).
## The constant names are the old ones so the many menus that use them need no change: GOLD is now the gilt, PARCHMENT the warm light text
## used on the wall. On a card the same colours are turned to ink automatically (InkCard.ink_of), so a menu writes its text once.
## Mouse, keyboard and controller all work through Godot's focus (ui_* actions include the gamepad).

# ---- on the wall
const NAVY := Color("#0b0c12")  ## the wall
const NAVY_2 := Color("#14161f")  ## a lacquer card on the wall
const CHARCOAL := Color("#101118")
const GOLD := Color("#c9a45c")  ## the gilt: headings, rules, rims
const GOLD_BRIGHT := Color("#f2e3bd")  ## the lit gilt: a selection, a name
const GOLD_DIM := Color("#4b4232")  ## an edge
const TEAL := Color("#e0c48a")  ## a warm accent (the old ice blue's role)
const TEAL_DIM := Color("#6e5c3a")
const PARCHMENT := Color("#ece6da")  ## light text on the wall
const PARCHMENT_DIM := Color("#a59d90")  ## muted text on the wall
const SHADOW := Color(0, 0, 0, 0.55)
const HP := Color("#6cbf7f")
const SP := Color("#5b9bd5")
const XP := Color("#d8b45f")
# ---- on a card (owner, Dec 2026: the parchment a little darker than the mock-up's, still warm)
const PAPER := Color("#d8cbaa")
const PAPER_LIGHT := Color("#e2d6b8")  ## a card on a card
const PAPER_DARK := Color("#c7b892")  ## a selected row, a pressed button
const PAPER_EDGE := Color("#9c8762")
const INK := Color("#2a2420")
const INK_DIM := Color("#65594b")

## Sizes come from Typography (one place); these names stay for the many menus that already use them.
const TITLE := 44
const HEADING := 28
const BODY := 19
const SMALL := 16
const ANIM := 0.14  ## seconds for hover, focus and selection tweens


## A parchment card's face. `raised` is a lighter card set on another card.
static func panel_box(raised := false, pad := 18) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = PAPER_LIGHT if raised else PAPER
	s.border_color = Color(PAPER_EDGE, 0.8) if raised else PAPER_EDGE
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	if not raised:
		s.shadow_color = Color(0, 0, 0, 0.45)
		s.shadow_size = 18
		s.shadow_offset = Vector2(0, 8)
	s.set_content_margin_all(pad)
	return s


## A button on the wall: dark lacquer with a gilt hairline; lit gilt on hover, focus and when pressed, dim when disabled.
static func button_box(state: String) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = {"normal": Color("#15171f"), "hover": Color("#1d1f2a"), "focus": Color("#1d1f2a"), "pressed": Color("#262331"), "disabled": Color("#111219")}.get(state, Color("#15171f"))
	s.border_color = {"normal": Color(GOLD, 0.35), "hover": GOLD, "focus": GOLD_BRIGHT, "pressed": GOLD_BRIGHT, "disabled": Color(GOLD_DIM, 0.5)}.get(state, GOLD)
	s.set_border_width_all(1)
	if state in ["pressed", "focus"]:
		s.border_width_bottom = 2
	s.set_corner_radius_all(2)
	s.content_margin_left = 26
	s.content_margin_right = 26
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


## A button on a card: no box, ink, a darker band and a gilt rule under it when lit.
static func paper_button_box(state: String) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = {"normal": Color(INK, 0.04), "hover": Color(INK, 0.1), "focus": Color(INK, 0.1), "pressed": Color(PAPER_DARK, 1.0), "disabled": Color(INK, 0.02)}.get(state, Color(INK, 0.04))
	s.border_color = {"normal": Color(INK, 0.3), "hover": Color(INK, 0.6), "focus": GOLD, "pressed": GOLD, "disabled": Color(INK, 0.12)}.get(state, Color(INK, 0.3))
	s.border_width_bottom = 2 if state in ["focus", "pressed", "hover"] else 1
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 9
	s.content_margin_bottom = 9
	return s


static func font(bold := false, display := false) -> Font:
	return HudStyle.font(bold, display)


## A flat focus outline for a card or a list row: a gilt edge, no fill.
static func focus_box() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = GOLD_BRIGHT
	s.set_border_width_all(2)
	s.set_corner_radius_all(2)
	return s


## The theme every menu uses: lacquer buttons on the wall, warm light text, parchment panels.
static func theme() -> Theme:
	var t := HudStyle.theme()  # keeps the existing type variations (HeadingLabel, SmallLabel) the sub-menus use
	for st in ["normal", "hover", "focus", "pressed", "disabled"]:
		t.set_stylebox(st, "Button", button_box(st))
	t.set_color("font_color", "Button", PARCHMENT)
	t.set_color("font_hover_color", "Button", GOLD_BRIGHT)
	t.set_color("font_focus_color", "Button", GOLD_BRIGHT)
	t.set_color("font_pressed_color", "Button", GOLD_BRIGHT)
	t.set_color("font_disabled_color", "Button", Color(PARCHMENT_DIM, 0.5))
	t.set_color("font_color", "Label", PARCHMENT)
	t.set_stylebox("panel", "PanelContainer", panel_box(false, 18))
	return t


## A lacquer card on the wall (a member, a choice): dark, with a gilt edge that lights when `lit`.
static func steel_plate(pad := 18, lit := false) -> StyleBox:
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#191b25") if lit else Color("#13141c", 0.92)
	s.border_color = GOLD if lit else Color("#2a2c38")
	s.set_border_width_all(1)
	if lit:
		s.border_width_left = 4
	s.set_corner_radius_all(2)
	s.set_content_margin_all(pad)
	return s


static func label(text: String, size := BODY, color := PARCHMENT, bold := false, display := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", font(bold, display))
	return l


## A section title in Cinzel with a hairline and a small diamond under it (gilt on the wall, ink on a card).
static func heading(text: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var l := Typography.label(text, Typography.Role.SECTION, GOLD)  # Cinzel Bold, mixed case
	v.add_child(l)
	v.add_child(Rule.new())
	return v


## A parchment card. Add content to `.body` (returned as the second element); whatever is put on it is inked (InkCard).
static func frame(raised := false, pad := 18) -> Array:
	var p := InkCard.new()
	p.add_theme_stylebox_override("panel", panel_box(raised, pad))
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	p.add_child(body)
	return [p, body]


## A stat as a brush stroke that paints itself in, with its caption and value (ink on a card).
static func stat_bar(caption: String, value: int, max_value: int, fill: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var cap := label(caption, SMALL, PARCHMENT_DIM, true)
	cap.custom_minimum_size.x = 34
	row.add_child(cap)
	var bar := Brush.new()
	bar.color = fill
	bar.value = clampf(float(value) / maxf(max_value, 1), 0.0, 1.0)
	bar.custom_minimum_size = Vector2(0, 16)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	var num := label("%d / %d" % [value, max_value] if max_value > 0 else "max", SMALL, PARCHMENT, true)
	num.custom_minimum_size.x = 92
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(num)
	return row


## A key hint for the footer: a small lacquer key cap with gilt letters, and what it does.
static func hint(key: String, what: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var cap := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#151821")
	s.border_color = Color("#4a4f63")
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	cap.add_theme_stylebox_override("panel", s)
	cap.add_child(label(key, SMALL, GOLD_BRIGHT, true))
	h.add_child(cap)
	h.add_child(label(what, SMALL, PARCHMENT_DIM))
	return h


## Brings a page in: its rows rise into place one after another (a container's children), or the page fades and slides (anything else).
static func reveal(c: Control, dx := 18.0) -> void:
	if not c.is_inside_tree():
		return
	var rows: Array = []
	var box := c
	while box.get_child_count() == 1 and box.get_child(0) is Container:  # a card's VBox: stagger its rows
		box = box.get_child(0)
	if box is BoxContainer:
		rows = box.get_children().filter(func(n): return n is Control and (n as Control).visible)
	if c.get_parent() is Container or not rows.is_empty():
		c.modulate.a = 0.0
		c.create_tween().tween_property(c, "modulate:a", 1.0, 0.22)
		stagger(rows)
		return
	c.modulate.a = 0.0
	var to := c.position
	c.position = to + Vector2(dx, 0)
	var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.35)
	tw.tween_property(c, "position", to, 0.45)


## Rows fade in one after another (in a container a row cannot be moved, so it fades; at most 14 are staggered).
static func stagger(rows: Array, step := 0.04) -> void:
	for i in rows.size():
		var r: Control = rows[i]
		r.modulate.a = 0.0
		r.create_tween().tween_property(r, "modulate:a", 1.0, 0.32).set_delay(0.06 + mini(i, 14) * step).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Gives a control a gentle brighten on hover and focus (immediate feedback for mouse, keyboard and pad).
static func liven(c: Control) -> void:
	var up := func():
		c.create_tween().tween_property(c, "modulate", Color(1.12, 1.1, 1.04), ANIM)
	var down := func():
		if not c.has_focus():
			c.create_tween().tween_property(c, "modulate", Color.WHITE, ANIM)
	c.mouse_entered.connect(up)
	c.focus_entered.connect(up)
	c.mouse_exited.connect(down)
	c.focus_exited.connect(func(): c.create_tween().tween_property(c, "modulate", Color.WHITE, ANIM))


## The room every menu sits in: a dark wall lit from the middle in `accent` (Room.set_accent changes it smoothly), a floor, slow dust.
static func backdrop(accent := GOLD) -> Control:
	var r := Room.new()
	r.accent = accent
	r._shown = accent
	return r


## A list in the kit's look on the wall (an InkCard re-inks it for a card).
static func style_list(l: ItemList) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.28)
	bg.border_color = Color(GOLD_DIM, 0.6)
	bg.set_border_width_all(1)
	bg.set_content_margin_all(10)
	l.add_theme_stylebox_override("panel", bg)
	l.add_theme_stylebox_override("focus", focus_box())
	var sel := StyleBoxFlat.new()
	sel.bg_color = Color("#221f28")
	sel.border_color = GOLD
	sel.border_width_left = 3
	sel.set_content_margin_all(9)
	l.add_theme_stylebox_override("selected", sel)
	l.add_theme_stylebox_override("selected_focus", sel)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(GOLD, 0.08)
	l.add_theme_stylebox_override("hovered", hov)
	var cur := StyleBoxFlat.new()
	cur.draw_center = false
	cur.border_color = Color(GOLD, 0.7)
	cur.set_border_width_all(1)
	l.add_theme_stylebox_override("cursor", cur)
	l.add_theme_stylebox_override("cursor_unfocused", StyleBoxEmpty.new())
	l.add_theme_color_override("font_color", PARCHMENT)
	l.add_theme_color_override("font_selected_color", GOLD_BRIGHT)
	l.add_theme_color_override("font_hovered_color", Color.WHITE)
	l.add_theme_color_override("guide_color", Color(GOLD_DIM, 0.18))
	l.add_theme_font_size_override("font_size", BODY)
	l.add_theme_constant_override("v_separation", 22)  # a list row is the text plus 22 px: about 50 px at 1080p
	l.add_theme_constant_override("line_separation", 4)
	l.focus_mode = Control.FOCUS_ALL


## The colour of a skill rank, E (plain) to S (bright gold, a reward).
static func rank_color(rank: int) -> Color:
	return [PARCHMENT_DIM, PARCHMENT, Color("#9fc3a6"), Color("#8fb8ff"), Color("#e9c777"), Color("#ffe3a0")][clampi(rank, 0, 5)]


## A member's identity plate for a menu's header: a gilt-rimmed portrait, name, role and level.
static func unit_plate(u: UnitData) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	if u == null:
		return h
	var frame := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color("#101118")
	s.border_color = GOLD if u.is_human() else TEAL
	s.set_border_width_all(2)
	s.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", s)
	var t := TextureRect.new()
	t.texture = UnitLook.portrait(UnitLook.sheet_for(u))
	t.custom_minimum_size = Vector2(60, 60)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	t.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.add_child(t)
	h.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(label(u.display_name, HEADING, GOLD_BRIGHT if u.is_human() else TEAL, true, true))
	v.add_child(label("%s  ·  LV %d" % [u.role_name(), u.level], SMALL + 1, PARCHMENT_DIM, true))
	h.add_child(v)
	return h


## The shell every sub-screen uses (Skills, Equipment): the room, a header with Back, the title and the member's plate, a gilt rule,
## the body row of cards and a footer of hints. Returns {back, title, subtitle, plate, body, footer, room}.
static func screen(root: Control, heading_text: String) -> Dictionary:
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = theme()
	var room := backdrop()
	root.add_child(room)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 18)
	root.add_child(margin)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 16)
	margin.add_child(page)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 22)
	var back := Button.new()
	back.text = "‹  Back"
	back.custom_minimum_size = Vector2(150, 50)
	liven(back)
	head.add_child(back)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := label(heading_text.to_upper(), TITLE - 8, GOLD_BRIGHT, true, true)
	t.clip_text = true
	titles.add_child(t)
	var sub := label("", SMALL + 1, TEAL, true)
	titles.add_child(sub)
	head.add_child(titles)
	var plate := HBoxContainer.new()
	head.add_child(plate)
	page.add_child(head)
	page.add_child(Rule.new())
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 22)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	page.add_child(Rule.new())
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 26)
	page.add_child(footer)
	return {"back": back, "title": t, "subtitle": sub, "plate": plate, "body": body, "footer": footer, "room": room}


## A parchment card in a screen's body with a heading; `width` 0 lets it share the free space (by `ratio`). Returns its content box.
static func column(body: Control, heading_text: String, width := 0, ratio := 1.0) -> VBoxContainer:
	var f := frame(false, 22)
	if width > 0:
		f[0].custom_minimum_size.x = width
	else:
		f[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
		f[0].size_flags_stretch_ratio = ratio
	body.add_child(f[0])
	if heading_text != "":
		f[1].add_child(heading(heading_text))
	return f[1]


## Puts a member's plate into a screen's header slot (replacing what was there).
static func set_plate(slot: Control, u: UnitData) -> void:
	for c in slot.get_children():
		c.queue_free()
	slot.add_child(unit_plate(u))


## Fills a footer with key hints: [[key, what], ...].
static func set_hints(footer: Control, hints: Array) -> void:
	for c in footer.get_children():
		c.queue_free()
	for h in hints:
		footer.add_child(hint(h[0], h[1]))


## The detail text of a menu: body text that wraps.
static func body_text() -> Label:
	var l := label("", BODY, PARCHMENT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## The main action button of a screen (Study, Equip): taller.
static func action_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 62)
	Typography.apply(b, Typography.Role.BODY_STRONG)
	b.add_theme_font_size_override("font_size", Typography.size(Typography.Role.BODY_STRONG) + 4)
	liven(b)
	return b


## A progress bar's look: a faint track and `fill`.
static func style_bar(b: ProgressBar, fill: Color) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.45)
	bg.border_color = Color(GOLD_DIM, 0.6)
	bg.set_border_width_all(1)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)


## A card in `parent` (fixed `width`, or 0 to share the free space) holding a VBox.
static func side_panel(parent: Control, width: int) -> VBoxContainer:
	var col := column(parent, "", width)
	col.add_theme_constant_override("separation", 12)
	return col


static func section(text: String) -> Control:
	return heading(text)


## A wax seal drawn on `ci`: an uneven disc in `c`, a pressed ring, a glint, and `text` in it.
static func draw_seal(ci: CanvasItem, at: Vector2, r: float, c: Color, a := 1.0, text := "") -> void:
	var pts := PackedVector2Array()
	for j in 28:
		var ang := TAU * j / 28.0
		pts.append(at + Vector2(cos(ang), sin(ang)) * r * (1.0 + 0.07 * sin(j * 2.7) + 0.05 * cos(j * 4.1)))
	ci.draw_colored_polygon(pts, Color(c, a))
	ci.draw_arc(at, r * 0.72, 0, TAU, 40, Color(c.lightened(0.25), 0.7 * a), 2.0)
	ci.draw_circle(at + Vector2(-r * 0.3, -r * 0.35), r * 0.18, Color(1, 1, 1, 0.16 * a))
	if text != "":
		ci.draw_string(font(true, true), at + Vector2(-r, r * 0.3), text, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r * 0.85), Color(c.lightened(0.6), a))


# ---------- the pieces ----------

## A parchment card that inks what is put on it: light text colours become ink (their hue kept for accents), buttons, lists, rules and bars
## take their paper looks. A menu writes its text once (in the wall colours) and it reads right on the card.
class InkCard extends PanelContainer:
	var _grain: Control

	func _ready() -> void:
		_grain = Grain.new()
		_grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_grain.show_behind_parent = false
		add_child(_grain, false, Node.INTERNAL_MODE_FRONT)
		_ink_all.call_deferred()
		child_entered_tree.connect(func(_n): _ink_all.call_deferred())
		get_tree().node_added.connect(_on_added)

	var _lists: Array = []
	var _poll := 0.0

	func _process(delta: float) -> void:  # a list on the card refilled since: ink its new items' colours
		_poll += delta
		if _poll < 0.2:
			return
		_poll = 0.0
		for l in _lists:
			if is_instance_valid(l):
				_ink_items(l)

	func _ink_items(l: ItemList) -> void:
		for i in l.item_count:
			var c := l.get_item_custom_fg_color(i)
			if c.a > 0.0 and c.get_luminance() >= 0.42:
				l.set_item_custom_fg_color(i, ink_of(c))

	func _exit_tree() -> void:
		if get_tree() != null and get_tree().node_added.is_connected(_on_added):
			get_tree().node_added.disconnect(_on_added)

	func _on_added(n: Node) -> void:
		if n is Control and is_ancestor_of(n):
			_ink.call_deferred(n)

	func _ink_all() -> void:
		for n in find_children("*", "Control", true, false):
			_ink(n)

	func _ink(n: Node) -> void:
		if not is_instance_valid(n) or n.has_meta("inked") or n.has_meta("no_ink"):
			return
		n.set_meta("inked", true)
		if n is InkCard and n != self:
			return  # a card on a card inks its own
		if _on_dark(n):
			return  # a dark plate set on the card (a portrait's frame, a badge) keeps its light text
		if n is Label:
			var l := n as Label
			l.add_theme_color_override("font_color", ink_of(l.get_theme_color("font_color")))
		elif n is ItemList:
			_ink_list(n)
		elif n is Button:  # Button, OptionButton, CheckBox...
			var b := n as Button
			for st in ["normal", "hover", "focus", "pressed", "disabled"]:
				var cur := b.get_theme_stylebox(st)
				if cur is StyleBoxFlat and (cur as StyleBoxFlat).bg_color.get_luminance() < 0.3 or cur is StyleBoxTexture:
					b.add_theme_stylebox_override(st, MenuKit.paper_button_box(st))
			b.add_theme_stylebox_override("hover_pressed", MenuKit.paper_button_box("pressed"))
			for k in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
				b.add_theme_color_override(k, ink_of(b.get_theme_color(k)) if k == "font_color" else INK)
			b.add_theme_color_override("font_disabled_color", Color(INK_DIM, 0.5))
		elif n is RichTextLabel:
			(n as RichTextLabel).add_theme_color_override("default_color", ink_of((n as RichTextLabel).get_theme_color("default_color")))
		elif n is ProgressBar:
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(INK, 0.12)
			(n as ProgressBar).add_theme_stylebox_override("background", bg)
		elif n is MenuKit.Rule:
			(n as MenuKit.Rule).ink = true
			(n as Control).queue_redraw()
		elif n is MenuKit.Brush:
			(n as MenuKit.Brush).on_paper = true
		elif n is ColorRect and (n as ColorRect).color.get_luminance() < 0.08 and (n as ColorRect).color.a > 0.5:
			(n as ColorRect).color = Color(INK, 0.16)  # a dark track (a bar's back) reads as a faint pencil line on paper

	## Whether `n` sits on a dark panel between it and this card (its text should stay light).
	func _on_dark(n: Node) -> bool:
		var p := n.get_parent()
		while p != null and p != self:
			if p is InkCard:
				return false
			if p is PanelContainer:
				var sb := (p as PanelContainer).get_theme_stylebox("panel")
				if sb is StyleBoxFlat and (sb as StyleBoxFlat).draw_center and (sb as StyleBoxFlat).bg_color.a > 0.5 and (sb as StyleBoxFlat).bg_color.get_luminance() < 0.3:
					return true
				if sb is StyleBoxTexture:
					return true
			p = p.get_parent()
		return false

	func _ink_list(l: ItemList) -> void:
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(INK, 0.04)
		bg.border_color = Color(INK, 0.22)
		bg.set_border_width_all(1)
		bg.set_content_margin_all(10)
		l.add_theme_stylebox_override("panel", bg)
		var sel := StyleBoxFlat.new()
		sel.bg_color = PAPER_DARK
		sel.border_color = GOLD.darkened(0.2)
		sel.border_width_left = 3
		sel.set_content_margin_all(9)
		l.add_theme_stylebox_override("selected", sel)
		l.add_theme_stylebox_override("selected_focus", sel)
		var hov := StyleBoxFlat.new()
		hov.bg_color = Color(INK, 0.07)
		l.add_theme_stylebox_override("hovered", hov)
		l.add_theme_color_override("font_color", INK)
		l.add_theme_color_override("font_selected_color", INK)
		l.add_theme_color_override("font_hovered_color", INK)
		l.add_theme_color_override("guide_color", Color(INK, 0.1))
		_ink_items(l)
		if not _lists.has(l):
			_lists.append(l)

	## A colour made for the wall, as ink on the card: light neutrals become ink (dim ones the faded ink), light accents keep their hue,
	## deepened; dark colours are left alone.
	static func ink_of(c: Color) -> Color:
		if c.get_luminance() < 0.42:
			return c
		if c.s < 0.22:
			return INK if c.v > 0.8 else INK_DIM
		return Color.from_hsv(c.h, clampf(c.s * 1.15, 0.3, 0.9), 0.36, c.a)


## The paper's grain on a card: faint fibres and a slightly darker edge.
class Grain extends Control:
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var n := int(size.x * size.y / 2600.0)
		for i in mini(n, 500):
			var x := _h(i) * size.x
			var y := _h(i + 997) * size.y
			draw_line(Vector2(x, y), Vector2(x + 5.0 + _h(i + 31) * 16.0, y + 0.4), Color(0.3, 0.22, 0.12, 0.06), 1.0)
		for j in 16:
			draw_rect(Rect2(Vector2(j, j), size - Vector2(j * 2, j * 2)), Color(0.35, 0.25, 0.1, 0.014), false, 1.0)

	static func _h(n: int) -> float:
		var x := sin(float(n) * 127.1 + 311.7) * 43758.5453
		return x - floor(x)


## The room: the wall, lit in the middle by `accent` (set_accent blends to a new one), a floor band, slow dust.
class Room extends Control:
	var accent := GOLD
	var light_at := Vector2(0.4, 0.42)  ## where the light falls, as a share of the screen
	var floor_at := 0.82  ## where the floor starts, as a share of the height
	var _shown := GOLD
	var _t := 0.0

	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)

	func set_accent(c: Color) -> void:
		accent = c

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_t += delta
		_shown = _shown.lerp(accent, 1.0 - exp(-4.0 * delta))
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), NAVY)
		var c := size * light_at
		for i in range(16, 0, -1):
			draw_circle(c, size.y * 0.075 * i, Color(_shown.r, _shown.g, _shown.b, 0.022))
		var fy := size.y * floor_at
		draw_rect(Rect2(0, fy, size.x, size.y - fy), Color(0.015, 0.016, 0.024, 0.9))
		draw_line(Vector2(0, fy), Vector2(size.x, fy), Color(_shown, 0.25), 1.0)
		for i in 44:
			var x := fmod(Grain._h(i) * size.x * 0.75 + sin(_t * 0.3 + i) * 10.0, size.x)
			var y := fposmod(Grain._h(i + 70) * fy - _t * (5.0 + Grain._h(i + 3) * 9.0), fy)
			draw_circle(Vector2(x, y), 1.0 + Grain._h(i + 9) * 1.6, Color(_shown.lightened(0.5), 0.1 + 0.08 * absf(sin(_t + i))))
		for i in 12:  # a soft vignette at the edges
			draw_rect(Rect2(Vector2(i * 12.0, i * 12.0), size - Vector2(i * 24.0, i * 24.0)), Color(0, 0, 0, 0.03 * (1.0 - float(i) / 12.0)), false, 12.0)


## A hairline with a small diamond in the middle: gilt on the wall, ink on a card.
class Rule extends Control:
	var ink := false

	func _ready() -> void:
		custom_minimum_size = Vector2(0, 10)
		resized.connect(queue_redraw)

	func _draw() -> void:
		var c := Color(INK, 0.3) if ink else Color(GOLD, 0.45)
		var mid := size.x / 2.0
		var y := size.y / 2.0
		draw_line(Vector2(0, y), Vector2(mid - 14, y), c, 1.0)
		draw_line(Vector2(mid + 14, y), Vector2(size.x, y), c, 1.0)
		draw_colored_polygon(PackedVector2Array([Vector2(mid, y - 4), Vector2(mid + 4, y), Vector2(mid, y + 4), Vector2(mid - 4, y)]), Color(c, 0.9))


## A brush stroke for a value 0..1: it paints itself in from the left, thick at the start and tapering.
class Brush extends Control:
	var color := Color.WHITE
	var value := 0.5
	var on_paper := false
	var _t := 0.0

	func _process(delta: float) -> void:
		if _t < 1.6 and is_visible_in_tree():
			_t += delta
			queue_redraw()

	func _draw() -> void:
		var k := clampf((_t - 0.15) / 0.75, 0.0, 1.0)
		k = 1.0 - pow(1.0 - k, 3.0)
		var y := size.y / 2.0
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(INK, 0.16) if on_paper else Color(1, 1, 1, 0.1), 1.0)
		var w := size.x * value * k
		if w <= 1.0:
			return
		var pts := PackedVector2Array()
		for i in 15:
			pts.append(Vector2(w * i / 14.0, y - lerpf(5.0, 1.6, i / 14.0) + sin(i * 2.3) * 0.4))
		for i in range(14, -1, -1):
			pts.append(Vector2(w * i / 14.0, y + lerpf(4.2, 1.2, i / 14.0) + sin(i * 1.7) * 0.5))
		draw_colored_polygon(pts, color.darkened(0.15) if on_paper else color)
