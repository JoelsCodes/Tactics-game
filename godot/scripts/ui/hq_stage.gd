class_name HQStage
extends Control
## The middle of the Headquarters' Roster (Dec 2026 redesign): the selected member standing in the room in front of the painted plate of
## the chassis they wear, with a soft reflection on the floor. Changing member slides the old pair out and the new pair in; the member
## wears their chassis's colours (ChassisLook).

const PLATE := Vector2(300, 470)
const SKEW := -0.1
const SCALE := 3.0

var unit: UnitData
var _plate_tex: Texture2D
var _plate_name := ""
var _accent := Color.WHITE
var _hero: AnimatedSprite2D
var _ghost: AnimatedSprite2D
var _mat: ShaderMaterial
var _slide := 1.0  ## 0..1 the new pair coming in
var _dir := 1.0
var _t := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/unit.gdshader")
	_ghost = AnimatedSprite2D.new()
	_ghost.flip_v = true
	_ghost.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ghost.modulate = Color(1, 1, 1, 0.12)
	_ghost.material = _mat
	add_child(_ghost)
	_hero = AnimatedSprite2D.new()
	_hero.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_hero.material = _mat
	add_child(_hero)


## Shows `u` (sliding in from the side of `dir`: +1 from the right, -1 from the left, 0 at once).
func show_unit(u: UnitData, dir := 0) -> void:
	unit = u
	if not is_node_ready():
		await ready
	var s := Chassis.state_of(u)
	var id := String(s.id) if s != null else "squire"
	var path := "res://assets/ui/chassis/plate_%s.png" % id
	_plate_tex = load(path) if ResourceLoader.exists(path) else null
	_plate_name = Chassis.display_name(id)
	_accent = Color(String(Chassis.def(id).get("color", "#c9a45c")))
	var sheet := UnitLook.sheet_for(u)
	var frames: SpriteFrames = load("res://assets/characters/%s.tres" % Character.sheet(sheet))
	var meta := Character.meta(sheet)
	var anchor: Array = meta.get("anchor", [64, 112])
	var fsize: Array = meta.get("size", [128, 128])
	var sc := SCALE * float(meta.get("scale", 1.0))
	for spr in [_hero, _ghost]:
		spr.sprite_frames = frames
		var anim := "idle_s" if frames != null and frames.has_animation("idle_s") else "idle_f"
		if frames != null and frames.has_animation(anim):
			spr.play(anim)
		spr.scale = Vector2.ONE * sc
		spr.offset = Vector2(float(fsize[0]) / 2.0 - float(anchor[0]), float(fsize[1]) / 2.0 - float(anchor[1]))
	_ghost.offset.y = -_ghost.offset.y
	ChassisLook.apply_cloth(_mat, sheet, ChassisLook.worn(u))
	_dir = float(dir)
	_slide = 0.0 if dir != 0 else 1.0


func accent() -> Color:
	return _accent


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	_slide = minf(1.0, _slide + delta / 0.55)
	var k := 1.0 - pow(1.0 - _slide, 3.0)
	var feet := Vector2(size.x * 0.62, size.y - 40.0)
	var off := (1.0 - k) * 90.0 * _dir
	_hero.position = feet + Vector2(off * 0.7, sin(_t * 1.5) * 1.5)
	_hero.modulate.a = k
	_ghost.position = feet + Vector2(off * 0.7, 6)
	_ghost.modulate.a = 0.12 * k
	queue_redraw()


func _draw() -> void:
	var k := 1.0 - pow(1.0 - _slide, 3.0)
	var at := Vector2(size.x * 0.36 + (1.0 - k) * 120.0 * _dir, size.y * 0.47)
	draw_set_transform(at, 0.0, Vector2.ONE)
	var xf := Transform2D(Vector2(1, 0), Vector2(SKEW, 1), at)
	draw_set_transform_matrix(xf)
	var half := PLATE / 2.0
	var a := k
	draw_rect(Rect2(-half + Vector2(16, 20), PLATE), Color(0, 0, 0, 0.35 * a))
	draw_rect(Rect2(-half - Vector2(4, 4), PLATE + Vector2(8, 8)), Color(MenuKit.GOLD, a))
	draw_rect(Rect2(-half, PLATE), Color(MenuKit.PAPER, a))
	var paint := Rect2(-half + Vector2(14, 14), PLATE - Vector2(28, 92))
	if _plate_tex != null:
		draw_texture_rect(_plate_tex, paint, false, Color(1, 1, 1, a))
	var f := MenuKit.font(true, true)
	draw_string(MenuKit.font(true), Vector2(-half.x, half.y - 52), "CHASSIS", HORIZONTAL_ALIGNMENT_CENTER, PLATE.x, 16, Color(MenuKit.INK_DIM, a))
	draw_string(f, Vector2(-half.x, half.y - 20), _plate_name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, PLATE.x, 26 if _plate_name.length() < 12 else 18, Color(MenuKit.INK, a))
	draw_set_transform_matrix(Transform2D.IDENTITY)
