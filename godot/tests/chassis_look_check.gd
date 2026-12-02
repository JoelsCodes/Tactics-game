extends Node
## Headless checks for how a chassis shows on a character (Dec 2026, ChassisLook): the cloth table loads, the Squire and enemies keep
## their look, the shaders take the recolour, a battle view wears its member's chassis, and cutscenes find the member by sheet.
## godot --headless --path godot res://tests/chassis_look_check.tscn
var fails := 0
var count := 0


func ok(cond: bool, what: String) -> void:
	count += 1
	if not cond:
		fails += 1
		printerr("FAIL ", what)


func _ready() -> void:
	ok(not ChassisLook.cfg("rex").is_empty() and not ChassisLook.cfg("rex").bands.is_empty(), "the cloth table has Rex")
	var g := NewGame.make()
	GameSession.game = g
	var king := g.roster.king
	ok(ChassisLook.worn(king) == "crown", "a new game starts Alaric in the Crown")
	Chassis.wear(king.stats, "squire")
	ok(ChassisLook.worn(king) == "", "the Squire keeps the sheet's own look")
	var foe := EnemyData.new()
	foe.stats = CharacterStats.new()
	ok(ChassisLook.worn(foe) == "", "enemies have no chassis look")
	# the shaders take the recolour
	for path in ["res://shaders/unit_plain.gdshader", "res://shaders/unit_hybrid.gdshader", "res://shaders/unit.gdshader"]:
		var code := (load(path) as Shader).code
		ok(code.contains("cloth_recolor(c.rgb)") and code.contains("cloth_recolor.gdshaderinc"), "%s recolours cloth" % path.get_file())
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/unit.gdshader")
	ChassisLook.apply_cloth(m, "rex", "mage")
	ok(m.get_shader_parameter("cloth_on") == true, "the material is told to recolour")
	ChassisLook.apply_cloth(m, "rex", "")
	ok(m.get_shader_parameter("cloth_on") == false, "and to stop")
	# a unit view wearing it
	var v := UnitView3D.new()
	add_child(v)
	v.setup("rex")
	v.set_chassis_look("knight")
	ok(v.look_chassis == "knight", "a battle view wears its chassis's colours")
	ok(ChassisLook.member_for_sheet("rex") != null and ChassisLook.member_for_sheet("rex").display_name == "Rex", "a cutscene finds the member drawn with a sheet")
	v.queue_free()
	await get_tree().process_frame
	print("chassis look checks: %d run, %d failed" % [count, fails])
	get_tree().quit(1 if fails else 0)

