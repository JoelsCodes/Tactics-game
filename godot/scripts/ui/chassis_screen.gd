class_name ChassisScreen
extends Control
## The chassis select (owner, Dec 1 2026: "Gallery Slides", made the permanent one, "much better and less generic"). Opened from the barracks's
## Chassis tab for the selected member. A row of painted plates (assets/ui/chassis/plate_<id>.png: gouache-and-ink plates in the world map's
## style) slides behind the member on a slanted rail; the one in the middle is the chassis being looked at. A parchment card on the right
## reads it out: its ranks, leaning, passives and level, with a wax seal for the level. Moving left or right glides the rail (a spring, so a
## quick double press stays smooth), the card's rows hand over one after another, and the whole room takes on the chassis's colour.
## Wearing a chassis stamps its seal onto the plate, turns the plate over in slats and flashes the member. A locked plate shakes.
##   Left / Right (or A / D, the d-pad, a click on a plate): browse     Enter: wear     Q / E: another member     Esc: back
## The member's sprite does not change yet: how a chassis shows on the sprite is still the owner's call.

signal closed

const PLATE_SIZE := Vector2(360, 600)  ## the mount: the painting (2:3) with a paper margin and a deep foot for the name
const PAINT_MARGIN := 16.0
const FOOT := 92.0
const GAP := 330.0  ## between plates on the rail
const SKEW := -0.11
const CENTER := Vector2(780, 520)  ## where the plate being looked at stands
const HERO_AT := Vector2(470, 900)  ## the member's feet
const HERO_SCALE := 4.0
const CARD := Rect2(1300, 104, 520, 860)
const SPRING := 70.0  ## the rail's spring and damping (critically damped near 2 * sqrt(SPRING))
const DAMP := 16.0
const ROMAN := ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII"]
const INK := Color("#2a2420")
const INK_DIM := Color("#6f655a")
const PAPER := Color("#d8cbaa")  ## MenuKit.PAPER (owner, Dec 2026: a little darker)
const GILT := Color("#c9a45c")

var unit: UnitData
var members: Array[UnitData] = []
var ids: Array[String] = []
var sel := 0  ## the plate being looked at
var shown := 0.0  ## where the rail is now (springs toward sel)
var _vel := 0.0
var _t := 0.0
var _open_t := 0.0  ## seconds since opening (the entrance)
var _plates: Array = []
var _hero: AnimatedSprite2D
var _hero_ghost: AnimatedSprite2D
var _hero_view: Sprite2D  ## what is drawn: the frame the hidden _hero is on, dressed in the chassis looked at (ChassisLook)
var _hero_mat: ShaderMaterial
var _sheet := ""
var _names: Array[Label] = []
var _card: Control
var _rows_box: Control
var _seal: Seal
var _member_label: Label
var _toast: Label
var _slots := {}
var _wave := -1.0  ## seconds since the last wear (the ring across the floor and the flash)
var _accent := Color("#9a9a8c")
var _card_for := ""  ## the chassis the card shows now
var _look := ""  ## the chassis the member is dressed in on screen


# ---------- opening and closing ----------

func open(u: UnitData, roster: Array[UnitData] = []) -> void:
	unit = u
	members = roster if not roster.is_empty() else ([u] as Array[UnitData])
	if not is_node_ready():
		await ready
	_load_member(u)
	_open_t = 0.0
	visible = true
	grab_focus()


func close() -> void:
	MenuSounds.back(self)
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func():
		visible = false
		modulate.a = 1.0
		closed.emit())


func _load_member(u: UnitData) -> void:
	unit = u
	ids = Chassis.shown_for(u.stats)
	var s := Chassis.state_of(u)
	sel = maxi(0, ids.find(String(s.id)))
	shown = sel
	_vel = 0.0
	for p in _plates:
		p.queue_free()
	_plates.clear()
	for n in _names:
		n.queue_free()
	_names.clear()
	for i in ids.size():
		var p := Plate.new()
		p.setup(ids[i], i, Chassis.is_open(u.stats, ids[i]))
		p.worn = String(s.id) == ids[i]
		_plate_layer.add_child(p)
		_plates.append(p)
		var big := Label.new()
		big.text = Chassis.display_name(ids[i]).to_upper()
		big.add_theme_font_override("font", MenuKit.font(true, true))
		big.add_theme_font_size_override("font_size", 230)
		big.add_theme_color_override("font_color", Color(1, 1, 1, 0.05))
		big.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_name_layer.add_child(big)
		_names.append(big)
	_member_label.text = u.display_name.to_upper()
	_set_hero(u)
	_card_for = ""
	_show_card(false)
	_fill_slots()


func _set_hero(u: UnitData) -> void:
	var sheet := UnitLook.sheet_for(u)
	_sheet = sheet
	var frames: SpriteFrames = load("res://assets/characters/%s.tres" % Character.sheet(sheet))
	var meta := Character.meta(sheet)
	var anchor: Array = meta.get("anchor", [64, 112])
	var size: Array = meta.get("size", [128, 128])
	for spr in [_hero, _hero_ghost]:
		spr.sprite_frames = frames
		var anim := "idle_s" if frames != null and frames.has_animation("idle_s") else "idle_f"
		if frames != null and frames.has_animation(anim):
			spr.play(anim)
		spr.offset = Vector2(float(size[0]) / 2.0 - float(anchor[0]), float(size[1]) / 2.0 - float(anchor[1]))
	_hero_ghost.offset.y = -_hero_ghost.offset.y
	_hero_view.offset = _hero.offset


# ---------- building ----------

var _plate_layer: Node2D
var _name_layer: Control


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false


func _ready() -> void:
	_name_layer = Control.new()
	_name_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_name_layer)
	_plate_layer = Node2D.new()
	add_child(_plate_layer)
	_hero_ghost = AnimatedSprite2D.new()
	_hero_ghost.flip_v = true
	_hero_ghost.modulate = Color(1, 1, 1, 0.13)
	_hero_ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hero_ghost.scale = Vector2.ONE * HERO_SCALE
	add_child(_hero_ghost)
	_hero = AnimatedSprite2D.new()
	_hero.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hero.scale = Vector2.ONE * HERO_SCALE
	add_child(_hero)
	_hero.self_modulate.a = 0.0  # it keeps the time; _hero_view draws its frame, dressed
	_hero_view = Sprite2D.new()
	_hero_view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hero_view.scale = Vector2.ONE * HERO_SCALE
	_hero_mat = ShaderMaterial.new()
	_hero_mat.shader = load("res://shaders/unit.gdshader")
	_hero_view.material = _hero_mat
	add_child(_hero_view)
	_build_card()
	# the member, top left
	_member_label = Label.new()
	_member_label.position = Vector2(84, 58)
	_member_label.add_theme_font_override("font", MenuKit.font(true, true))
	_member_label.add_theme_font_size_override("font_size", 30)
	_member_label.add_theme_color_override("font_color", Color("#ece6da"))
	add_child(_member_label)
	var sub := Label.new()
	sub.text = "CHOOSE A CHASSIS"
	sub.position = Vector2(86, 100)
	sub.add_theme_font_override("font", MenuKit.font(true))
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", Color(0.85, 0.82, 0.76, 0.55))
	add_child(sub)
	var hints := HBoxContainer.new()
	hints.add_theme_constant_override("separation", 26)
	hints.position = Vector2(84, 1010)
	for h in [["◀ ▶", "Browse"], ["Enter", "Wear"], ["Q / E", "Member"], ["Esc", "Back"]]:
		hints.add_child(MenuKit.hint(h[0], h[1]))
	add_child(hints)
	_toast = Label.new()
	_toast.add_theme_font_override("font", MenuKit.font(true))
	_toast.add_theme_font_size_override("font_size", 20)
	_toast.add_theme_color_override("font_color", Color("#ece6da"))
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.size = Vector2(700, 40)
	_toast.position = Vector2(CENTER.x - 350, 950)
	_toast.modulate.a = 0.0
	add_child(_toast)


func _build_card() -> void:
	_card = Control.new()
	_card.position = CARD.position
	_card.size = CARD.size
	add_child(_card)
	var paper := Panel.new()
	var st := StyleBoxFlat.new()
	st.bg_color = PAPER
	st.border_color = Color("#b9a983")
	st.set_border_width_all(1)
	st.set_corner_radius_all(2)
	st.shadow_color = Color(0, 0, 0, 0.45)
	st.shadow_size = 26
	st.shadow_offset = Vector2(0, 10)
	paper.add_theme_stylebox_override("panel", st)
	paper.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.add_child(paper)
	var grain := CardGrain.new()
	grain.set_anchors_preset(Control.PRESET_FULL_RECT)
	grain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(grain)
	_rows_box = Control.new()
	_rows_box.position = Vector2(46, 44)
	_rows_box.size = Vector2(CARD.size.x - 92, 560)
	_card.add_child(_rows_box)
	_seal = Seal.new()
	_seal.position = Vector2(CARD.size.x - 86, 70)
	_card.add_child(_seal)
	# the three passive slots, at the foot of the card
	var foot := VBoxContainer.new()
	foot.position = Vector2(46, 640)
	foot.size = Vector2(CARD.size.x - 92, 200)
	foot.add_theme_constant_override("separation", 8)
	_card.add_child(foot)
	foot.add_child(_ink("PASSIVES", 16, INK_DIM, true, 3))
	for slot in Chassis.SLOTS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var cap := _ink(String(slot).capitalize(), 17, INK_DIM)
		cap.custom_minimum_size.x = 120
		row.add_child(cap)
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.custom_minimum_size.y = 38
		ob.add_theme_font_override("font", MenuKit.font(false))
		ob.add_theme_font_size_override("font_size", 17)
		for state in ["normal", "hover", "pressed", "focus"]:
			var b := StyleBoxFlat.new()
			b.bg_color = Color(0.16, 0.14, 0.12, 0.06 if state == "normal" else 0.12)
			b.border_color = Color(0.16, 0.14, 0.12, 0.25 if state == "normal" else 0.55)
			b.border_width_bottom = 1
			b.content_margin_left = 10
			ob.add_theme_stylebox_override(state, b)
		ob.add_theme_color_override("font_color", INK)
		ob.add_theme_color_override("font_hover_color", INK)
		ob.add_theme_color_override("font_focus_color", INK)
		ob.add_theme_color_override("font_pressed_color", INK)
		ob.item_selected.connect(_on_slot.bind(slot))
		row.add_child(ob)
		foot.add_child(row)
		_slots[slot] = ob


func _ink(text: String, size: int, col: Color, bold := false, spacing := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", MenuKit.font(bold))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if spacing > 0:
		var fv := FontVariation.new()
		fv.base_font = MenuKit.font(bold)
		fv.spacing_glyph = spacing
		l.add_theme_font_override("font", fv)
	return l


# ---------- the card ----------

## The card's rows for chassis `id`, top to bottom, each a Control placed at its y (they slide in one after another).
func _rows(id: String) -> Array[Control]:
	var d := Chassis.def(id)
	var s := Chassis.state_of(unit)
	var open := Chassis.is_open(unit.stats, id)
	var lv := Chassis.level_of(s, id)
	var col := Color(String(d.get("color", "#888888")))
	var out: Array[Control] = []
	var y := [0.0]  # the running height (an array, so the lambda below can move it)
	var add := func(c: Control, h: float):
		c.position = Vector2(0, y[0])
		out.append(c)
		y[0] += h
	add.call(_ink("PLATE %s  ·  %s" % [ROMAN[ids.find(id) % ROMAN.size()], ("LEVEL %d" % lv) if open else "SEALED"], 13, col.darkened(0.25), true, 3), 30)
	var title := Label.new()
	title.text = Chassis.display_name(id)
	title.add_theme_font_override("font", MenuKit.font(true, true))
	title.add_theme_font_size_override("font_size", 52 if title.text.length() < 12 else 36)
	title.add_theme_color_override("font_color", INK)
	add.call(title, 70)
	var about := _ink(String(d.get("about", "")), 18, INK_DIM)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.size = Vector2(_rows_box.size.x - 80, 60)
	add.call(about, 64)
	add.call(Rule.new(), 26)
	# ranks: raised and lowered, in ink
	var r: Dictionary = d.get("ranks", {})
	var rk := HBoxContainer.new()
	rk.add_theme_constant_override("separation", 22)
	if r.is_empty():
		rk.add_child(_ink("Ranks unchanged", 18, INK_DIM))
	for k in r:
		var up := int(r[k]) > 0
		rk.add_child(_ink(("▲ " if up else "▼ ") + String(k).capitalize(), 18, col.darkened(0.35) if up else INK_DIM, up))
	add.call(rk, 44)
	# the leaning, as brush strokes that draw themselves
	var lean := _lean(id)
	for i in lean.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var cap := _ink(lean[i][0].to_upper(), 16, INK_DIM, true, 2)
		cap.custom_minimum_size.x = 110
		row.add_child(cap)
		var bar := InkBar.new()
		bar.color = col.darkened(0.15)
		bar.target = float(lean[i][1]) / 10.0
		bar.delay = 0.05 * i
		bar.custom_minimum_size = Vector2(250, 18)
		row.add_child(bar)
		add.call(row, 28)
	y[0] += 10.0
	add.call(Rule.new(), 26)
	# passives, learned ones inked in
	var ps: Array = d.get("passives", [])
	for i in ps.size():
		var p := Chassis.passive(String(ps[i]))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var mark := Dot.new()
		mark.filled = lv > i
		mark.color = col.darkened(0.2)
		mark.custom_minimum_size = Vector2(14, 22)
		row.add_child(mark)
		var n := _ink(String(p.get("name", "")), 19, INK if lv > i else INK_DIM, lv > i)
		n.custom_minimum_size.x = 210
		row.add_child(n)
		row.add_child(_ink(String(p.get("slot", "")).capitalize(), 16, INK_DIM))
		add.call(row, 32)
	if not open:
		add.call(_ink("Opens with " + Chassis.lock_text(unit.stats, id), 17, Color("#8a3b2e")), 30)
	else:
		var pr := Chassis.progress(s, id)
		add.call(_ink(("%d / %d CP to level %d" % [pr[0], pr[1], lv + 1]) if pr[1] > 0 else "Mastered", 16, INK_DIM), 30)
	return out


## Four leanings for the strokes, read from the chassis's body and ranks (a picture, not a rule).
static func _lean(id: String) -> Array:
	var d := Chassis.def(id)
	var v := {"Power": 5.0, "Guard": 5.0, "Magic": 5.0, "Speed": 5.0}
	var by_stat := {"ATTACK": "Power", "DEFENSE": "Guard", "MAX_HP": "Guard", "MAGIC": "Magic", "RESISTANCE": "Magic", "WILL": "Magic", "SPEED": "Speed", "MOVE": "Speed", "JUMP": "Speed"}
	for b in d.get("body", []):
		var k: String = by_stat.get(String(b[0]), "")
		if k != "":
			v[k] += signf(float(b[1]) + float(b[2])) * (1.5 if String(b[0]) in ["ATTACK", "DEFENSE", "MAGIC", "SPEED"] else 1.0)
	var r: Dictionary = d.get("ranks", {})
	for k in r:
		var to: String = {"physical": "Power", "elemental": "Magic", "healing": "Magic", "tactical": "Speed", "status": "Magic", "void": "Magic"}.get(String(k), "")
		if to != "":
			v[to] += float(r[k])
	var out := []
	for k in ["Power", "Guard", "Magic", "Speed"]:
		out.append([k, clampf(v[k], 1.0, 10.0)])
	return out


## Shows the card for the plate in the middle: the old rows lift away, the new ones rise in one after another.
func _show_card(animate := true) -> void:
	if ids.is_empty():
		return
	var id := ids[sel]
	if id == _card_for:
		return
	_card_for = id
	var old := _rows_box.get_children()
	for c in old:
		if animate:
			var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			tw.tween_property(c, "modulate:a", 0.0, 0.16)
			tw.tween_property(c, "position:y", c.position.y - 14.0, 0.16)
			tw.chain().tween_callback(c.queue_free)
		else:
			c.queue_free()
	var rows := _rows(id)
	for i in rows.size():
		var c := rows[i]
		_rows_box.add_child(c)
		if animate:
			var to := c.position
			c.position = to + Vector2(0, 18)
			c.modulate.a = 0.0
			var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
			tw.tween_property(c, "modulate:a", 1.0, 0.42).set_delay(0.1 + i * 0.035)
			tw.tween_property(c, "position", to, 0.5).set_delay(0.1 + i * 0.035)
	var look := id if Chassis.is_open(unit.stats, id) else String(Chassis.state_of(unit).id)
	if look == "squire":
		look = ""
	ChassisLook.apply_cloth(_hero_mat, _sheet, look)
	_look = look
	var s := Chassis.state_of(unit)
	_seal.set_level(Chassis.level_of(s, id), Color(String(Chassis.def(id).get("color", "#888888"))), Chassis.is_open(unit.stats, id), animate)


func _fill_slots() -> void:
	var s := Chassis.state_of(unit)
	var have := Chassis.learned(s)
	for slot in Chassis.SLOTS:
		var ob: OptionButton = _slots[slot]
		ob.clear()
		ob.add_item("(empty)")
		ob.set_item_metadata(0, "")
		var pick := 0
		for pid in have:
			if String(Chassis.passive(pid).slot) != slot:
				continue
			ob.add_item(Chassis.passive_name(pid))
			ob.set_item_metadata(ob.item_count - 1, pid)
			ob.set_item_tooltip(ob.item_count - 1, String(Chassis.passive(pid).text))
			if String(s.equipped.get(slot, "")) == pid:
				pick = ob.item_count - 1
		ob.select(pick)


func _on_slot(i: int, slot: String) -> void:
	Chassis.equip(unit.stats, slot, String(_slots[slot].get_item_metadata(i)))
	MenuSounds.play(self, "ui_click")


# ---------- moving and choosing ----------

func step(dir: int) -> void:
	if ids.is_empty():
		return
	var to := clampi(sel + dir, 0, ids.size() - 1)
	if to == sel:
		_vel += dir * 1.2  # a nudge against the end of the rail
		return
	sel = to
	MenuSounds.play(self, "ui_hover")
	_show_card()


func pick(i: int) -> void:
	if i >= 0 and i < ids.size() and i != sel:
		sel = i
		MenuSounds.play(self, "ui_hover")
		_show_card()


## Wears the chassis in the middle. Returns false (and shakes the plate) when it is still sealed.
func wear() -> bool:
	var id := ids[sel]
	var p: Plate = _plates[sel]
	if String(Chassis.state_of(unit).id) == id:
		p.shake = 0.35
		return false
	if not Chassis.wear(unit.stats, id):
		p.shake = 0.5
		MenuSounds.error(self)
		return false
	MenuSounds.play(self, "ui_confirm")
	for q in _plates:
		q.worn = false
	p.worn = true
	p.stamp = 0.0
	p.flip = 0.0
	_wave = 0.0
	_card_for = ""
	_show_card()
	_fill_slots()
	_toast.text = "%s now wears the %s chassis" % [unit.display_name, Chassis.display_name(id)]
	var tw := _toast.create_tween()
	_toast.position.y = 962
	tw.set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(_toast, "modulate:a", 1.0, 0.4).set_delay(0.5)
	tw.tween_property(_toast, "position:y", 936.0, 0.6).set_delay(0.5)
	tw.chain().tween_property(_toast, "modulate:a", 0.0, 0.6).set_delay(1.8)
	return true


func switch_member(dir: int) -> void:
	if members.size() < 2:
		return
	var i := (members.find(unit) + dir + members.size()) % members.size()
	MenuSounds.play(self, "menu_tick")
	_load_member(members[i])
	_open_t = 0.25


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		for i in _plates.size():
			if (_plates[i] as Plate).hit(e.position):
				if i == sel:
					wear()
				else:
					pick(i)
				accept_event()
				return
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		step(1 if e.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		accept_event()


func _unhandled_input(e: InputEvent) -> void:
	if not visible:
		return
	var handled := true
	if e.is_action_pressed("ui_cancel"):
		close()
	elif e.is_action_pressed("ui_left") or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_A):
		step(-1)
	elif e.is_action_pressed("ui_right") or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_D):
		step(1)
	elif e.is_action_pressed("ui_accept"):
		wear()
	elif (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_Q) or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_LEFT_SHOULDER):
		switch_member(-1)
	elif (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_E) or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_RIGHT_SHOULDER):
		switch_member(1)
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


# ---------- every frame ----------

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	_open_t += delta
	# the rail: a spring toward the plate chosen
	var dt := minf(delta, 1.0 / 30.0)
	_vel += (float(sel) - shown) * SPRING * dt
	_vel *= exp(-DAMP * dt)
	shown += _vel * dt
	var enter := _ease_out_expo(clampf(_open_t / 0.9, 0.0, 1.0))
	for i in _plates.size():
		var p: Plate = _plates[i]
		var off := float(i) - shown
		var near := clampf(1.0 - absf(off), 0.0, 1.0)
		var stagger := _ease_out_expo(clampf((_open_t - 0.05 * absf(i - sel)) / 0.8, 0.0, 1.0))
		p.position = CENTER + Vector2(off * GAP + (1.0 - stagger) * 900.0, (1.0 - near) * 26.0)
		p.scale = Vector2.ONE * (0.8 + 0.2 * near)
		p.skew = SKEW + clampf(off, -2.0, 2.0) * 0.035
		p.lit = near
		p.position.x += sin(p.shake * 60.0) * 10.0 * p.shake  # a sealed plate shakes its head
		p.modulate.a = clampf(1.4 - absf(off) * 0.45, 0.0, 1.0) * stagger
		p.tick(delta)
		var n := _names[i]
		n.position = Vector2(CENTER.x - 520 + off * 760.0, 690)
		n.modulate.a = near
	var order := _plates.duplicate()
	order.sort_custom(func(x, y): return absf(float(x.index) - shown) > absf(float(y.index) - shown))
	for k in order.size():
		if order[k].get_index() != k:
			_plate_layer.move_child(order[k], k)
	# the room's colour follows the rail
	var a := clampi(int(floor(shown)), 0, ids.size() - 1)
	var b := clampi(a + 1, 0, ids.size() - 1)
	_accent = Plate.tint(ids[a]).lerp(Plate.tint(ids[b]), clampf(shown - a, 0.0, 1.0)) if not ids.is_empty() else _accent
	# the member: a soft rise in on opening, a slow breath, a flash when a chassis is worn
	var rise := (1.0 - enter) * 40.0
	_hero.position = HERO_AT + Vector2(0, rise + sin(_t * 1.5) * 1.5)
	_hero_ghost.position = HERO_AT + Vector2(0, 8 - rise)
	_hero.modulate.a = enter
	if _hero.sprite_frames != null:
		var ft := _hero.sprite_frames.get_frame_texture(_hero.animation, _hero.frame)
		_hero_view.texture = ft
	_hero_view.position = _hero.position
	_hero_view.modulate = _hero.modulate
	_hero_ghost.modulate.a = 0.13 * enter
	if _wave >= 0.0:
		_wave += delta
		var f := clampf(1.0 - absf(_wave - 0.45) / 0.25, 0.0, 1.0)
		_hero.modulate = Color(1.0 + 1.6 * f, 1.0 + 1.6 * f, 1.0 + 1.9 * f, enter)
		if _wave > 1.6:
			_wave = -1.0
	_card.position = CARD.position + Vector2((1.0 - _ease_out_expo(clampf((_open_t - 0.15) / 0.8, 0.0, 1.0))) * 700.0, 0)


static func _ease_out_expo(x: float) -> float:
	return 1.0 if x >= 1.0 else 1.0 - pow(2.0, -10.0 * x)


# ---------- the pieces ----------

## The room behind everything, and the ring across the floor when a chassis is worn.
func _draw() -> void:
	var acc := _accent
	var deep := Color("#0b0c12")
	# the wall: a lit pool behind the plates, darker toward the edges, warmed by the chassis's colour
	draw_rect(Rect2(Vector2.ZERO, size), deep)
	var c := CENTER + Vector2(-120, -40)
	for i in range(14, 0, -1):
		var r := 90.0 * i
		draw_circle(c, r, Color(acc.r, acc.g, acc.b, 0.018).lerp(Color(deep, 0.0), float(i) / 16.0))
	# the floor: a darker band with a faint line where it meets the wall
	var fy := HERO_AT.y - 4.0
	draw_rect(Rect2(0, fy, size.x, size.y - fy), Color(0.03, 0.035, 0.05, 0.85))
	draw_line(Vector2(0, fy), Vector2(size.x, fy), Color(acc, 0.22), 1.5)
	# the rail the plates ride on
	draw_line(Vector2(0, CENTER.y + PLATE_SIZE.y * 0.5 + 34), Vector2(CARD.position.x - 40, CENTER.y + PLATE_SIZE.y * 0.5 + 34), Color(GILT, 0.25), 1.0)
	# dust in the light
	for i in 40:
		var x := fmod(_hash(i) * 1300.0 + sin(_t * 0.3 + i) * 10.0, 1300.0)
		var y := fposmod(_hash(i + 70) * 900.0 - _t * (6.0 + _hash(i + 3) * 10.0), 900.0)
		draw_circle(Vector2(x, y), 1.2 + _hash(i + 9) * 1.6, Color(acc.lightened(0.4), 0.16))
	# the ring across the floor and the light behind the member when a chassis is worn
	if _wave >= 0.0:
		var k := clampf((_wave - 0.4) / 0.9, 0.0, 1.0)
		if k > 0.0 and k < 1.0:
			var rr := 60.0 + 700.0 * (1.0 - pow(1.0 - k, 3.0))
			var pts := PackedVector2Array()
			for j in 65:
				var ang := TAU * j / 64.0
				pts.append(HERO_AT + Vector2(cos(ang) * rr, sin(ang) * rr * 0.18))
			draw_polyline(pts, Color(acc.lightened(0.5), 0.8 * (1.0 - k)), 3.0 * (1.0 - k) + 1.0, true)
		var f := clampf(1.0 - absf(_wave - 0.45) / 0.3, 0.0, 1.0)
		for i in range(8, 0, -1):
			draw_circle(HERO_AT + Vector2(0, -190), 40.0 * i, Color(acc.lightened(0.3), 0.05 * f))


func _notification(what: int) -> void:
	if what == NOTIFICATION_PROCESS:
		queue_redraw()


static func _hash(n: int) -> float:
	var x := sin(float(n) * 127.1 + 311.7) * 43758.5453
	return x - floor(x)


## One plate on the rail: the painting on its paper mount in a thin gilt frame, its number and name in the foot, the seal when worn.
class Plate extends Node2D:
	var id := ""
	var index := 0
	var open := true
	var worn := false
	var lit := 0.0  ## 1 in the middle of the rail, 0 at a plate's distance
	var shake := 0.0
	var stamp := 1.0  ## 0..1 the seal coming down (1: at rest)
	var flip := 1.0  ## 0..1 the slats turning over (1: at rest)
	var tex: Texture2D
	var _mat: ShaderMaterial
	var _paint: Sprite2D
	const SHADER := "shader_type canvas_item;\nuniform float sat = 1.0;\nuniform float lit = 1.0;\nvoid fragment(){ vec4 c = texture(TEXTURE, UV); float g = dot(c.rgb, vec3(0.3,0.59,0.11)); c.rgb = mix(vec3(g), c.rgb, sat) * mix(0.42, 1.0, lit); COLOR = c; }"

	static func tint(cid: String) -> Color:
		return Color(String(Chassis.def(cid).get("color", "#888888")))

	func setup(cid: String, i: int, is_open: bool) -> void:
		id = cid
		index = i
		open = is_open
		var path := "res://assets/ui/chassis/plate_%s.png" % cid
		tex = load(path) if ResourceLoader.exists(path) else null
		_paint = Sprite2D.new()
		_paint.texture = tex
		_paint.centered = true
		var sh := Shader.new()
		sh.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_paint.material = _mat
		add_child(_paint)

	func _paint_rect() -> Rect2:
		var w := PLATE_SIZE.x - PAINT_MARGIN * 2.0
		var h := PLATE_SIZE.y - PAINT_MARGIN - FOOT
		return Rect2(-PLATE_SIZE.x / 2.0 + PAINT_MARGIN, -PLATE_SIZE.y / 2.0 + PAINT_MARGIN, w, h)

	func hit(p: Vector2) -> bool:
		var local := get_global_transform().affine_inverse() * p
		return Rect2(-PLATE_SIZE / 2.0, PLATE_SIZE).has_point(local)

	func tick(delta: float) -> void:
		if shake > 0.0:
			shake = maxf(0.0, shake - delta)
		stamp = minf(1.0, stamp + delta / 0.55)
		flip = minf(1.0, flip + delta / 0.9)
		_mat.set_shader_parameter("sat", 1.0 if open else 0.12)
		_mat.set_shader_parameter("lit", lit)
		var r := _paint_rect()
		if tex != null:
			_paint.position = r.get_center()
			_paint.scale = Vector2(r.size.x / tex.get_width(), r.size.y / tex.get_height())
		# the slats: the painting itself pinches while they turn (the gold faces are drawn over it)
		_paint.visible = flip >= 1.0
		queue_redraw()

	func _draw() -> void:
		var half := PLATE_SIZE / 2.0
		# a soft shadow on the wall, the frame, the paper mount
		draw_rect(Rect2(-half + Vector2(14, 18), PLATE_SIZE), Color(0, 0, 0, 0.35 * (0.4 + 0.6 * lit)))
		draw_rect(Rect2(-half - Vector2(5, 5), PLATE_SIZE + Vector2(10, 10)), GILT.darkened(0.45 - 0.25 * lit))
		draw_rect(Rect2(-half - Vector2(3, 3), PLATE_SIZE + Vector2(6, 6)), GILT.lerp(Color.WHITE, 0.15 * lit))
		draw_rect(Rect2(-half, PLATE_SIZE), PAPER.darkened(0.55 - 0.55 * lit))
		var r := _paint_rect()
		draw_rect(r.grow(1), Color(0.3, 0.25, 0.2, 0.5))
		if flip < 1.0 and tex != null:
			# turning over in six slats, left to right, gold leaf on the back, over a dark gilt backing
			draw_rect(r, GILT.darkened(0.7))
			var n := 6
			for k in n:
				var kk := clampf((flip - k * 0.07) / 0.55, 0.0, 1.0)
				var cs := cos(kk * PI)
				var sw := r.size.x / n
				var cx := r.position.x + sw * (k + 0.5)
				var w := sw * maxf(0.03, absf(cs))
				var dst := Rect2(cx - w / 2.0, r.position.y, w, r.size.y)
				var shade := lerpf(0.55, 1.0, absf(cs))
				if cs < 0.0:
					draw_rect(dst, GILT.lightened(0.3) * Color(shade, shade, shade))
					draw_line(Vector2(dst.position.x, r.position.y), Vector2(dst.position.x, r.end.y), Color(1, 1, 1, 0.25 * absf(cs)), 1.0)
				else:
					var src := Rect2(tex.get_width() * float(k) / n, 0, tex.get_width() / float(n), tex.get_height())
					draw_texture_rect_region(tex, dst, src, Color(shade, shade, shade))
		# the foot: the plate's number and the chassis's name, inked
		var font := MenuKit.font(true, true)
		var small := MenuKit.font(true)
		var ink := INK.lerp(PAPER, 0.55 * (1.0 - lit))
		var num: String = ("SEALED  ·  PLATE " if not open else "PLATE ") + ROMAN[index % ROMAN.size()]
		draw_string(small, Vector2(-half.x, half.y - FOOT + 30), num, HORIZONTAL_ALIGNMENT_CENTER, PLATE_SIZE.x, 16, Color(ink, 0.7))
		draw_string(font, Vector2(-half.x, half.y - 26), Chassis.display_name(id).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, PLATE_SIZE.x, 28 if Chassis.display_name(id).length() < 12 else 18, ink)
		# the wax seal of the chassis worn, stamped onto the foot
		if worn:
			var k := stamp
			var s := 1.0 + 1.4 * pow(1.0 - k, 3.0) - 0.12 * sin(clampf((k - 0.6) / 0.4, 0.0, 1.0) * PI)
			var at := Vector2(half.x - 40, half.y - 40)
			var col := tint(id).darkened(0.25)
			var a := clampf(k * 3.0, 0.0, 1.0)
			if k > 0.55 and k < 1.0:
				draw_arc(at, 30.0 + 40.0 * (k - 0.55) / 0.45, 0, TAU, 40, Color(col, 0.5 * (1.0 - k) / 0.45), 2.0)
			Seal.draw_seal(self, at, 26.0 * s, col, a, "")


## The card's wax seal: the level, pressed in the chassis's colour.
class Seal extends Control:
	var level := 0
	var col := Color.GRAY
	var sealed := false
	var _press := 1.0

	func set_level(lv: int, c: Color, is_open: bool, animate: bool) -> void:
		level = lv
		col = c.darkened(0.2)
		sealed = not is_open
		_press = 0.0 if animate else 1.0

	func _process(delta: float) -> void:
		if _press < 1.0:
			_press = minf(1.0, _press + delta / 0.45)
			queue_redraw()

	func _draw() -> void:
		var k := _press
		var s := 1.0 + 0.6 * pow(1.0 - k, 3.0)
		draw_seal(self, Vector2.ZERO, 40.0 * s, col if not sealed else Color("#6b5a4a"), clampf(k * 2.5, 0.0, 1.0), "—" if sealed else str(level))

	static func draw_seal(ci: CanvasItem, at: Vector2, r: float, c: Color, a: float, text: String) -> void:
		var pts := PackedVector2Array()
		for j in 28:
			var ang := TAU * j / 28.0
			var wob := 1.0 + 0.07 * sin(j * 2.7) + 0.05 * cos(j * 4.1)
			pts.append(at + Vector2(cos(ang), sin(ang)) * r * wob)
		ci.draw_colored_polygon(pts, Color(c, a))
		ci.draw_arc(at, r * 0.72, 0, TAU, 40, Color(c.lightened(0.25), 0.7 * a), 2.0)
		ci.draw_circle(at + Vector2(-r * 0.3, -r * 0.35), r * 0.18, Color(1, 1, 1, 0.16 * a))
		if text != "":
			var f := MenuKit.font(true, true)
			ci.draw_string(f, at + Vector2(-r, r * 0.3), text, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, int(r * 0.9), Color(c.lightened(0.55), a))


## A brush stroke for a leaning: it draws itself in from the left, thick at the start and tapering.
class InkBar extends Control:
	var color := Color.BLACK
	var target := 0.5
	var delay := 0.0
	var _t := 0.0

	func _process(delta: float) -> void:
		if _t < 2.0:
			_t += delta
			queue_redraw()

	func _draw() -> void:
		var k := clampf((_t - 0.25 - delay) / 0.7, 0.0, 1.0)
		k = 1.0 - pow(1.0 - k, 3.0)
		var w := size.x * target * k
		draw_line(Vector2(0, size.y / 2.0), Vector2(size.x, size.y / 2.0), Color(INK, 0.12), 1.0)
		if w <= 1.0:
			return
		var pts := PackedVector2Array()
		var steps := 14
		for i in steps + 1:
			var x := w * i / steps
			pts.append(Vector2(x, size.y / 2.0 - lerpf(6.5, 2.0, float(i) / steps) + sin(i * 2.3) * 0.5))
		for i in range(steps, -1, -1):
			var x := w * i / steps
			pts.append(Vector2(x, size.y / 2.0 + lerpf(5.5, 1.5, float(i) / steps) + sin(i * 1.7) * 0.6))
		draw_colored_polygon(pts, color)


## A small ink dot: filled when the passive is learned, an open ring when it is not.
class Dot extends Control:
	var filled := false
	var color := Color.BLACK

	func _draw() -> void:
		var c := Vector2(6, size.y / 2.0)
		if filled:
			draw_circle(c, 5.0, color)
		else:
			draw_arc(c, 4.5, 0, TAU, 20, Color(INK, 0.45), 1.2)


## A hairline rule with a small diamond in the middle, in ink.
class Rule extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(420, 12)
		size = Vector2(420, 12)

	func _draw() -> void:
		draw_line(Vector2(0, 6), Vector2(190, 6), Color(INK, 0.3), 1.0)
		draw_line(Vector2(230, 6), Vector2(420, 6), Color(INK, 0.3), 1.0)
		draw_colored_polygon(PackedVector2Array([Vector2(210, 1), Vector2(215, 6), Vector2(210, 11), Vector2(205, 6)]), Color(INK, 0.45))


## The card's paper: a faint grain and a darker edge, so it reads as paper and not a flat panel.
class CardGrain extends Control:
	func _draw() -> void:
		for i in 260:
			var x := ChassisScreen._hash(i) * size.x
			var y := ChassisScreen._hash(i + 400) * size.y
			draw_line(Vector2(x, y), Vector2(x + 6.0 + ChassisScreen._hash(i + 9) * 18.0, y + 0.5), Color(0.35, 0.28, 0.18, 0.05), 1.0)
		for j in 18:
			draw_rect(Rect2(Vector2(j, j), size - Vector2(j * 2, j * 2)), Color(0.45, 0.35, 0.2, 0.012), false, 1.0)
