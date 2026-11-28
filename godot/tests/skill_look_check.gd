extends Node
## Headless: every skill's effect look (SkillLook) and the library wiring. Physical skills keep their weapon effects, every other skill gets one of the four looks,
## and the names we know come out right.
## godot --headless --path godot res://tests/skill_look_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func eq(a, b, what: String) -> void:
	ok(a == b, "%s: got %s, want %s" % [what, str(a), str(b)])


func _ready() -> void:
	var by_name := {}
	var spread := {}
	for s in SkillLibrary.all():
		by_name[s.display_name] = s
		var look := SkillLook.of(s)
		if s.category == Proficiency.Category.PHYSICAL:
			eq(look, "", "%s (physical) has no library look" % s.display_name)
		else:
			ok(SkillLook.LOOKS.has(look), "%s has a look (%s)" % [s.display_name, look])
			spread[look] = int(spread.get(look, 0)) + 1
	for want in [["Fireball", "fire"], ["Ember Flick", "fire"], ["Inferno", "fire"], ["Frost Lance", "ice"], ["Blizzard", "ice"], ["Absolute Zero", "ice"],
			["Static Snap", "spark"], ["Thunderclap", "spark"], ["Chain Spark", "spark"], ["Heal", "holy"], ["Mend", "holy"], ["Sanctuary", "holy"],
			["Haste", "holy"], ["Rally Cry", "holy"], ["Lullaby", "ice"], ["Hex of Waning", "spark"]]:
		ok(by_name.has(want[0]), "%s exists" % want[0])
		if by_name.has(want[0]):
			eq(SkillLook.of(by_name[want[0]]), want[1], "%s" % want[0])
	print("look spread: ", spread)
	for l in SkillLook.LOOKS:
		ok(int(spread.get(l, 0)) >= 8, "the %s look is used by a fair number of skills (%d)" % [l, int(spread.get(l, 0))])
	ok(SkillLook.of(null) == "", "no skill, no look")
	# the art looks: water, wind, poison and void have their own; everything else is drawn with its element look
	for want in [["Soak", "water"], ["Gust", "wind"], ["Cutting Wind", "wind"], ["Tempest", "wind"], ["Slow Venom", "poison"], ["Plague Cloud", "poison"],
			["Poison Spit", "poison"], ["Void Lance", "void"], ["Singularity", "void"], ["Fireball", "fire"], ["Flame Wave", "fire"], ["Heal", "holy"], ["Frost Lance", "ice"]]:
		if by_name.has(want[0]):
			eq(SkillLook.art(by_name[want[0]]), want[1], "%s art" % want[0])
		else:
			ok(false, "%s exists" % want[0])
	for s in by_name.values():
		var a := SkillLook.art(s)
		ok((a == "") == (SkillLook.of(s) == "") or s.category == Proficiency.Category.VOID, "%s: art only where there is a look" % s.display_name)
		if s.category == Proficiency.Category.VOID:
			eq(a, "void", "%s is drawn as void" % s.display_name)
	ok(SkillLook.art(null) == "", "no skill, no art")
	for l in SkillLook.ART_LOOKS:
		ok(EffectLibrary.looks().has(l), "%s has its particle data" % l)
		for piece in ["projectile", "burst", "ring", "aura", "beam"]:
			var tex := load("res://assets/sprites/effects/fx_%s_%s.png" % [l, piece]) as Texture2D
			ok(tex != null and tex.get_width() == 804 and tex.get_height() == 100, "%s %s strip: six frames of 134 x 100" % [l, piece])
	var own := SkillData.new()
	own.display_name = "Plain Bolt"
	own.category = Proficiency.Category.ELEMENTAL
	own.fx = {"look": "holy"}
	eq(SkillLook.of(own), "holy", "an explicit fx.look wins")
	# the profile carries the look for a non-physical action, never for a physical one
	var a := BattleAction.use(by_name["Fireball"])
	eq(HitFeedback.profile_for(a, "cast", false, 3).get("look", ""), "fire", "a spell's feedback profile names its look")
	var b := BattleAction.use(by_name["Hammer Time"]) if by_name.has("Hammer Time") else BattleAction.attack()
	eq(HitFeedback.profile_for(b, "attack", false, 1).get("look", ""), "", "a physical blow's profile has none")
	print("skill look checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)
