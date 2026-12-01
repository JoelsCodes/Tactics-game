class_name SceneFade
extends CanvasLayer
## Screens change through black (the Dec 2026 polish pass): `SceneFade.go(tree, path)` fades out, changes the scene and fades back in, instead of
## cutting. The fader lives on the tree's root, so it outlasts the scene it leaves. Headless runs change at once.

const OUT := 0.35
const IN := 0.55

static var _busy := false


static func go(tree: SceneTree, path: String) -> void:
	if DisplayServer.get_name() == "headless":
		tree.change_scene_to_file(path)
		return
	if _busy:
		return
	_busy = true
	var f := SceneFade.new()
	f.layer = 100
	f.process_mode = Node.PROCESS_MODE_ALWAYS
	var black := ColorRect.new()
	black.color = Color(0.02, 0.025, 0.035, 1.0)
	black.modulate.a = 0.0
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	f.add_child(black)
	tree.root.add_child(f)
	await f._fade(black, 1.0, OUT)
	tree.change_scene_to_file(path)
	for i in 3:
		await tree.process_frame
	await f._fade(black, 0.0, IN)
	_busy = false
	f.queue_free()


func _fade(black: ColorRect, to: float, secs: float) -> void:
	var tw := create_tween()
	tw.set_ignore_time_scale(true)  # the battle's speed setting must not hurry or drag the fade
	tw.tween_property(black, "modulate:a", to, secs)
	await tw.finished
