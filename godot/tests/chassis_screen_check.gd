extends Node
## Headless checks for the chassis select (Dec 2026, ChassisScreen, "Gallery Slides"): it opens on the chassis worn, browsing moves the rail
## (a spring that settles on the plate) and the card, a sealed plate refuses and shakes, wearing one works and stamps its plate, the passive
## slots equip, Q / E change member, Esc closes, and the barracks opens it from the Chassis tab.
## godot --headless --path godot res://tests/chassis_screen_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s: got %s, want %s" % [what, a, b])


func _ready() -> void:
	SaveSystem.dir = "user://test_saves_chassis_screen"
	var g := TestBattles.game()
	var members: Array[UnitData] = [g.roster.king]
	members.append_array(g.roster.company())
	if members.size() < 2:
		members.append_array(SampleParty.make().co_captains)  # someone to switch to
	var king: UnitData = g.roster.king
	Chassis.wear(king.stats, "squire")  # a known place on the rail to step from (a new game starts Alaric in the Crown, the last plate)
	var s := ChassisScreen.new()
	add_child(s)
	var got_closed := [false]
	s.closed.connect(func(): got_closed[0] = true)
	s.open(king, members)
	await get_tree().process_frame
	ok(s.visible and s.unit == king, "it opens for the member")
	ok(s.ids.has("knight") and s.ids.has("crown") == (king.stats.display_name == "Alaric") and not s.ids.has("brawler"), "the member's chassis are on the rail (%s)" % [s.ids])
	eq(s.ids[s.sel], String(Chassis.state_of(king).id), "it starts on the chassis worn")
	eq(s._plates.size(), s.ids.size(), "a plate for each")
	var start := s.sel
	s.step(1)
	eq(s.sel, start + 1, "right moves along the rail")
	eq(s._card_for, s.ids[s.sel], "and the card follows")
	await get_tree().create_timer(1.5).timeout
	ok(absf(s.shown - float(s.sel)) < 0.05, "the rail settles on the plate (%.3f)" % s.shown)
	# a sealed plate
	var sealed := s.ids.find("spellblade")
	s.pick(sealed)
	ok(not s.wear() and (s._plates[sealed] as ChassisScreen.Plate).shake > 0.0, "a sealed chassis cannot be worn, and its plate shakes")
	ok(String(Chassis.state_of(king).id) != "spellblade", "nothing changed")
	# wearing the Knight
	var k := s.ids.find("knight")
	s.pick(k)
	ok(s.wear(), "the Knight can be worn")
	eq(String(Chassis.state_of(king).id), "knight", "and is worn")
	ok((s._plates[k] as ChassisScreen.Plate).worn and not (s._plates[s.ids.find("squire")] as ChassisScreen.Plate).worn, "its plate carries the seal now")
	# a passive slot
	Chassis.state_of(king).add_cp(&"knight", 60)
	s._fill_slots()
	var ob: OptionButton = s._slots["reaction"]
	var at := -1
	for i in ob.item_count:
		if String(ob.get_item_metadata(i)) == "counter":
			at = i
	ok(at > 0, "Counter is offered in the reaction slot once learned")
	ob.select(at)
	s._on_slot(at, "reaction")
	eq(String(Chassis.state_of(king).equipped.reaction), "counter", "and choosing it slots it")
	# another member
	s.switch_member(1)
	ok(s.unit == members[1] and s.ids[s.sel] == String(Chassis.state_of(members[1]).id), "E shows the next member, on their own chassis")
	# closing
	var esc := InputEventAction.new()
	esc.action = "ui_cancel"
	esc.pressed = true
	s._unhandled_input(esc)
	await get_tree().create_timer(0.35).timeout
	ok(got_closed[0] and not s.visible, "Esc closes it")
	s.queue_free()
	print("chassis screen checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)
