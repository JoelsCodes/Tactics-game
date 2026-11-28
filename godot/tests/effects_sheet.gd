extends Node
## Every look of the shared effect library with every piece, on a flat dark ground: xvfb-run -a godot --path godot res://tests/effects_sheet.tscn -- out=/tmp/e.png
## Writes <out>_a.png, _b.png and _c.png: 0.15, 0.32 and 0.5 s after every piece starts.
const PIECES := ["projectile", "burst", "ring", "aura", "beam"]


func _ready() -> void:
	var args := {"out": "user://effects.png"}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			args[kv[0]] = kv[1]
	var names: Array = Array(String(args.looks).split(",")) if args.has("looks") else Array(SkillLook.ART_LOOKS).slice(0, 4)  # looks=water,wind,poison,void for the others
	var vp := SubViewport.new()
	vp.size = Vector2i(1500, 860)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.13, 0.12)
	vp.add_child(env)
	var ground := MeshInstance3D.new()
	var gm := PlaneMesh.new()
	gm.size = Vector2(40, 30)
	ground.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gmat.albedo_color = Color(0.2, 0.3, 0.2)
	ground.material_override = gmat
	vp.add_child(ground)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 12.5
	cam.position = Vector3(0, 14.0, 9.0)
	vp.add_child(cam)
	cam.current = true
	cam.look_at(Vector3(0, 0.4, 0.0), Vector3.UP)
	var root := Node3D.new()
	vp.add_child(root)
	await get_tree().process_frame
	var col_w := 3.2
	var row_h := 2.9
	for r in names.size():
		for c in PIECES.size():
			var at := Vector3((float(c) - 2.0) * col_w, 0.35, (float(r) - 1.5) * row_h)
			var look: String = names[r]
			match PIECES[c]:
				"projectile":
					EffectLibrary.projectile(root, look, at + Vector3(-1.3, 0.6, 0), at + Vector3(1.3, 0.6, 0))
				"burst":
					EffectLibrary.burst(root, look, at + Vector3(0, 0.5, 0))
				"ring":
					EffectLibrary.ring(root, look, at, 1.0)
				"aura":
					EffectLibrary.aura(root, look, at, 2.0)
				"beam":
					EffectLibrary.beam(root, look, at + Vector3(-1.3, 0.6, 0), at + Vector3(1.3, 0.6, 0), 0.6)
	var t_prev := 0.0
	for pair in [["a", 0.15], ["b", 0.32], ["c", 0.5]]:
		await get_tree().create_timer(float(pair[1]) - t_prev).timeout
		t_prev = float(pair[1])
		await RenderingServer.frame_post_draw
		vp.get_texture().get_image().save_png(String(args.out).replace(".png", "_%s.png" % pair[0]))
	get_tree().quit()
