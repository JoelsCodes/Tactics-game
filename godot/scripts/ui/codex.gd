class_name Codex
extends HBoxContainer
## The codex (owner, Dec 2026, polish idea 15), a page of the Company Headquarters beside the Skill Journal: what the company has learned so far.
##   Foes     every kind of enemy met (CampaignState.codex_foes, filled after each battle by `record`): how many were met and beaten, where it was
##            first met, what it fights with (its stats and skills when last seen) and how it plays (its AI role). A kind never met is not listed.
##   Places   the world map's places and their maps (WorldData): a map shows its description and best grade once it has been played.
##   People   the company: each member's level and their bonds with the others (Bonds), with the points to the next rank.
## Nothing in it is story: the words are read from the game's data, so it stays right while the story is written.

const TABS := ["Foes", "Places", "People"]
const ROLE_TEXT := {"brute": "Charges in and does not mind being hurt.", "guardian": "Stays among its own and shields them.",
	"caster": "Keeps its distance and casts.", "support": "Hangs back and tends its allies.", "skirmisher": "Strikes, then slips away.",
	"": "Fights plainly, toe to toe."}

var game: SaveGame
var tab := "Foes"
var tab_buttons: Array[Button] = []
var list: ItemList
var detail: VBoxContainer
var _keys: Array = []  ## what each row of the list is (a foe's name, a map id or place id, a member)


# ---------- the record (pure) ----------

## After a battle: every enemy in it is written into the codex (met, beaten, where first, what it had). `place` is the map's name.
static func record(campaign: CampaignState, enemies: Array, place: String) -> void:
	for bu in enemies:
		if bu == null or bu.data == null:
			continue
		var n: String = bu.data.display_name
		var e: Dictionary = campaign.codex_foes.get(n, {"name": n, "seen": 0, "defeated": 0, "first": place})
		e["seen"] = int(e.get("seen", 0)) + 1
		if bu.is_down():
			e["defeated"] = int(e.get("defeated", 0)) + 1
		var st: CharacterStats = bu.data.stats
		if st != null:
			e["level"] = bu.data.level
			e["stats"] = {"HP": bu.max_hp(), "Attack": st.attack, "Defense": st.defense, "Magic": st.magic, "Resistance": st.resistance, "Speed": st.speed,
				"Move": st.move}
		var ed := bu.data as EnemyData
		if ed != null:
			e["role"] = ed.ai_role
			var sk: Array = []
			for s in ed.skills:
				if s != null and not sk.has(s.display_name):
					sk.append(s.display_name)
			e["skills"] = sk
		campaign.codex_foes[n] = e


## A foe's page: its lines of text (pure; the tests read it).
static func foe_lines(e: Dictionary) -> Array[String]:
	var out: Array[String] = []
	out.append("Met %d  ·  Beaten %d" % [int(e.get("seen", 0)), int(e.get("defeated", 0))])
	if String(e.get("first", "")) != "":
		out.append("First met: %s" % e.first)
	out.append(ROLE_TEXT.get(String(e.get("role", "")), ROLE_TEXT[""]))
	var st: Dictionary = e.get("stats", {})
	if not st.is_empty():
		var parts: Array[String] = []
		for k in st:
			parts.append("%s %d" % [k, int(st[k])])
		out.append(("Level %d  ·  " % int(e.get("level", 1))) + "  ·  ".join(parts))
	var sk: Array = e.get("skills", [])
	if not sk.is_empty():
		out.append("Skills: " + ", ".join(sk))
	return out


## The people page's bond lines for `u`: every other member it has a bond with, best first.
static func bond_lines(g: SaveGame, u: UnitData) -> Array[String]:
	var out: Array[String] = []
	var me := String(u.id) if String(u.id) != "" else u.display_name
	var rows := []
	var others: Array[UnitData] = [g.roster.king]
	others.append_array(g.roster.company())
	for o in others:
		if o == u:
			continue
		var them := String(o.id) if String(o.id) != "" else o.display_name
		var p := int(g.campaign.bonds.get(Bonds.key(me, them), 0))
		if p > 0:
			rows.append([p, o.display_name])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows:
		var rank := Bonds.rank_name(r[0])
		var nxt := Bonds.to_next(r[0])
		out.append("%s  ·  Bond %s%s" % [r[1], rank if rank != "" else "-", ("  (%d to the next rank)" % nxt) if nxt > 0 else "  (the deepest bond)"])
	if out.is_empty():
		out.append("No bonds yet. Fight side by side: standing next to each other, tending each other and pincering a foe all build one.")
	return out


# ---------- the page ----------

func _init(g: SaveGame = null) -> void:
	game = g


func _ready() -> void:
	add_theme_constant_override("separation", 22)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 400
	left.add_theme_constant_override("separation", 12)
	add_child(left)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	for t in TABS:
		var b := Button.new()
		b.text = t
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(124, 44)
		b.pressed.connect(show_tab.bind(t))
		MenuKit.liven(b)
		tabs.add_child(b)
		tab_buttons.append(b)
	left.add_child(tabs)
	list = ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	MenuKit.style_list(list)
	list.item_selected.connect(_show)
	left.add_child(list)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	detail = VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation", 10)
	scroll.add_child(detail)
	refresh()


func refresh() -> void:
	show_tab(tab)


func show_tab(t: String) -> void:
	tab = t
	for b in tab_buttons:
		b.set_pressed_no_signal(b.text == t)
	if list == null:
		return
	list.clear()
	_keys.clear()
	match t:
		"Foes":
			var names: Array = game.campaign.codex_foes.keys() if game != null else []
			names.sort()
			for n in names:
				var e: Dictionary = game.campaign.codex_foes[n]
				list.add_item("%s   ×%d" % [n, int(e.get("defeated", 0))])
				_keys.append(n)
		"Places":
			for p in WorldData.PLACES:
				var open := game != null and game.campaign.is_area_unlocked(p.id)
				list.add_item(p.name if open else "???")
				_keys.append(p.id)
				for m in p.get("maps", []):
					var played := game != null and (game.campaign.is_map_cleared(m.id) or game.campaign.best_grade(m.id) != "")
					list.add_item("    " + (String(m.name) if played else "???"))
					_keys.append(m.id)
		"People":
			if game != null:
				var members: Array[UnitData] = [game.roster.king]
				members.append_array(game.roster.company())
				for u in members:
					list.add_item(u.display_name)
					_keys.append(u)
	if list.item_count > 0:
		list.select(0)
		_show(0)
	else:
		_clear()
		detail.add_child(_text("Nothing here yet. Every foe the company meets in battle is written down here.", MenuKit.PARCHMENT_DIM))


func _clear() -> void:
	for c in detail.get_children():
		c.queue_free()


func _text(s: String, col := MenuKit.PARCHMENT, size := MenuKit.BODY) -> Label:
	var l := MenuKit.label(s, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## Shows row `i` of the list.
func _show(i: int) -> void:
	_clear()
	if i < 0 or i >= _keys.size():
		return
	var k = _keys[i]
	match tab:
		"Foes":
			var e: Dictionary = game.campaign.codex_foes[k]
			var head := HBoxContainer.new()
			head.add_theme_constant_override("separation", 14)
			var pic := TextureRect.new()
			var sheet: String = UnitLook.ENEMY_CHARACTERS.get(String(k), UnitLook.ENEMY_SHEETS[0])
			pic.texture = UnitLook.portrait(sheet)
			pic.custom_minimum_size = Vector2(96, 96)
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			head.add_child(pic)
			head.add_child(MenuKit.heading(String(k)))
			detail.add_child(head)
			for line in foe_lines(e):
				detail.add_child(_text(line))
		"Places":
			var p: Dictionary = WorldData.place(k) if k is StringName else {}
			if not p.is_empty():
				var open := game.campaign.is_area_unlocked(p.id)
				detail.add_child(MenuKit.heading(p.name if open else "Not yet reached"))
				detail.add_child(_text(String(p.get("blurb", "")) if open else "The way there is not open yet."))
				if open:
					var played := 0
					for m in p.get("maps", []):
						if game.campaign.best_grade(m.id) != "" or game.campaign.is_map_cleared(m.id):
							played += 1
					detail.add_child(_text("Maps played: %d of %d" % [played, p.get("maps", []).size()], MenuKit.PARCHMENT_DIM))
				return
			var m := WorldData.map(String(k))
			var grade := game.campaign.best_grade(String(k))
			var seen := grade != "" or game.campaign.is_map_cleared(String(k))
			detail.add_child(MenuKit.heading(String(m.get("name", "")) if seen else "Not yet played"))
			if seen:
				detail.add_child(_text(String(m.get("blurb", ""))))
				detail.add_child(_text("Best grade: %s" % (grade if grade != "" else "none yet"), MenuKit.GOLD_BRIGHT))
				var met: Array[String] = []
				for n in game.campaign.codex_foes:
					if String(game.campaign.codex_foes[n].get("first", "")) == String(m.get("name", "")):
						met.append(n)
				if not met.is_empty():
					detail.add_child(_text("First met here: " + ", ".join(met), MenuKit.PARCHMENT_DIM))
		"People":
			var u: UnitData = k
			detail.add_child(MenuKit.heading(u.display_name))
			detail.add_child(_text("Level %d" % u.level, MenuKit.PARCHMENT_DIM))
			detail.add_child(MenuKit.section("Bonds"))
			for line in bond_lines(game, u):
				detail.add_child(_text(line))
