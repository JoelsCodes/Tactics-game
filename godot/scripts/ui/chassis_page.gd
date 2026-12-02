class_name ChassisPage
extends HBoxContainer
## The Chassis page of the Company Headquarters (Chassis, Dec 2026): pick a member, see every chassis open to them (and what still locks the
## rest), wear one, and fill the three passive slots (reaction, support, movement) from everything they have learned in any chassis.
## A plain page for now: the owner's "Sundial" change animation and the chassis look on the sprite are still to come.

var game: SaveGame
var member: UnitData
var members: Array[UnitData] = []
var picker: OptionButton
var list: ItemList
var detail: VBoxContainer
var slot_pickers := {}  ## slot -> OptionButton
var wear_button: Button
var _ids: Array[String] = []
var shown_id := ""


func _init(g: SaveGame = null) -> void:
	game = g


# ---------- words (pure; the tests read them) ----------

static func rank_text(s: ChassisState, id: String) -> String:
	var r: Dictionary = Chassis.def(id).get("ranks", {})
	if r.is_empty():
		return "Ranks: no change"
	var parts: Array[String] = []
	for k in r:
		parts.append("%s %s" % [String(k).capitalize(), "+1" if int(r[k]) > 0 else "-1"])
	return "Ranks: " + ", ".join(parts)


static func body_text(id: String) -> String:
	var b: Array = Chassis.def(id).get("body", [])
	if b.is_empty():
		return "Body: even"
	var parts: Array[String] = []
	for m in b:
		var n := String(m[0]).capitalize().replace("Max Hp", "HP")
		parts.append("%s %s%d%s" % [n, "+" if (int(m[1]) > 0 or int(m[2]) > 0) else "", int(m[1]) if int(m[1]) != 0 else int(m[2]), "%" if int(m[1]) == 0 else ""])
	return "Body: " + ", ".join(parts)


## Every line of a chassis's page for `stats` (its about, ranks, body, styles, level and CP, its passives and whether each is learned, and the lock).
static func lines(stats: CharacterStats, id: String) -> Array[String]:
	var d := Chassis.def(id)
	var s := stats.chassis if stats != null else null
	var out: Array[String] = [String(d.get("about", ""))]
	out.append(rank_text(s, id))
	out.append(body_text(id))
	var styles: Array = d.get("styles", [])
	out.append("Best styles: " + (", ".join(styles.map(func(x): return String(x).capitalize())) if not styles.is_empty() else "any"))
	var lv := Chassis.level_of(s, id)
	var pr := Chassis.progress(s, id)
	out.append("Level %d / %d%s" % [lv, Chassis.MAX_LEVEL, ("  ·  %d / %d CP to the next" % [pr[0], pr[1]]) if pr[1] > 0 else "  ·  mastered"])
	var ps: Array = d.get("passives", [])
	for i in ps.size():
		var p := Chassis.passive(String(ps[i]))
		out.append("Lv %d  %s (%s)%s: %s" % [i + 1, p.name, p.slot, "" if lv > i else "  [not learned]", p.text])
	var m: Array = d.get("mastery", [])
	if not m.is_empty():
		out.append("Lv 5  Mastery: %s for good, in every chassis%s" % [body_text_one(m), "" if lv >= Chassis.MAX_LEVEL else "  [not yet]"])
	var lock := Chassis.lock_text(stats, id)
	if lock != "":
		out.append("Locked. Opens with: " + lock)
	return out


static func body_text_one(m: Array) -> String:
	var n := String(m[0]).capitalize().replace("Max Hp", "HP")
	return "%s +%d%s" % [n, int(m[1]) if int(m[1]) != 0 else int(m[2]), "%" if int(m[1]) == 0 else ""]


# ---------- the page ----------

func _ready() -> void:
	add_theme_constant_override("separation", 22)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 400
	left.add_theme_constant_override("separation", 12)
	add_child(left)
	picker = OptionButton.new()
	picker.custom_minimum_size.y = 44
	picker.item_selected.connect(func(i): open(members[i]))
	left.add_child(picker)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MenuKit.style_list(list)
	list.item_selected.connect(_show)
	left.add_child(list)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	add_child(right)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	detail = VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 8)
	scroll.add_child(detail)
	wear_button = Button.new()
	wear_button.custom_minimum_size = Vector2(260, 48)
	wear_button.pressed.connect(func(): wear(shown_id))
	MenuKit.liven(wear_button)
	right.add_child(wear_button)
	right.add_child(MenuKit.heading("Passives"))
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 14)
	right.add_child(slots)
	for slot in Chassis.SLOTS:
		var col := VBoxContainer.new()
		col.add_child(MenuKit.label(String(slot).capitalize(), MenuKit.BODY, MenuKit.PARCHMENT_DIM))
		var ob := OptionButton.new()
		ob.custom_minimum_size = Vector2(250, 44)
		ob.item_selected.connect(_on_slot.bind(slot))
		col.add_child(ob)
		slots.add_child(col)
		slot_pickers[slot] = ob
	refresh()


func refresh() -> void:
	members.clear()
	if game != null and game.roster != null:
		members.append(game.roster.king)
		members.append_array(game.roster.company())
	if picker == null:
		return
	picker.clear()
	for u in members:
		picker.add_item(u.display_name)
	if member == null or not members.has(member):
		member = members[0] if not members.is_empty() else null
	if member != null:
		open(member)


## Shows `u`'s chassis, starting on the one they wear.
func open(u: UnitData) -> void:
	member = u
	if picker == null or u == null:
		return
	picker.select(members.find(u))
	var s := Chassis.state_of(u)
	list.clear()
	_ids = Chassis.shown_for(u.stats)
	var at := 0
	for i in _ids.size():
		var id := _ids[i]
		var lv := Chassis.level_of(s, id)
		var mark := "  (worn)" if String(s.id) == id else ""
		list.add_item("%s   Lv %d%s" % [Chassis.display_name(id), lv, mark] if Chassis.is_open(u.stats, id) else "%s   (locked)" % Chassis.display_name(id))
		if String(s.id) == id:
			at = i
	list.select(at)
	_show(at)
	_fill_slots()


func _show(i: int) -> void:
	for c in detail.get_children():
		c.queue_free()
	if i < 0 or i >= _ids.size() or member == null:
		return
	shown_id = _ids[i]
	var head := MenuKit.heading(Chassis.display_name(shown_id))
	head.add_theme_color_override("font_color", Color(String(Chassis.def(shown_id).get("color", "#ffffff"))).lightened(0.25))
	detail.add_child(head)
	for line in lines(member.stats, shown_id):
		var l := MenuKit.label(line, MenuKit.BODY, MenuKit.PARCHMENT_DIM if line.contains("[not") or line.begins_with("Locked") else MenuKit.PARCHMENT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.add_child(l)
	var worn := String(Chassis.state_of(member).id) == shown_id
	wear_button.text = "Worn now" if worn else ("Wear %s" % Chassis.display_name(shown_id))
	wear_button.disabled = worn or not Chassis.is_open(member.stats, shown_id)


func wear(id: String) -> bool:
	if member == null or not Chassis.wear(member.stats, id):
		MenuSounds.error(self)
		return false
	MenuSounds.play(self, "ui_confirm")
	open(member)
	return true


func _fill_slots() -> void:
	var s := Chassis.state_of(member)
	var have := Chassis.learned(s)
	for slot in Chassis.SLOTS:
		var ob: OptionButton = slot_pickers[slot]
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
	var ob: OptionButton = slot_pickers[slot]
	Chassis.equip(member.stats, slot, String(ob.get_item_metadata(i)))
