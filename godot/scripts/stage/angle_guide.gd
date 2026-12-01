class_name AngleGuide
extends Node3D
## Facing and height made visible while aiming (owner, Dec 2026, polish idea 3): when the aimed tile holds a unit the attack would hurt, a
## ring lies round its feet in four quarters turned with its facing: the front (red), the two sides (amber) and the back (green). The
## quarter the attacker stands in is lit, the others are faint, so the player sees at a glance where a better angle would be. A small
## tag above the target says what the angle and the height do, in the battle's own terms:
##   turn-based  the hit chance: FRONT -5%, SIDE, BACK +10% (BattleController.FRONT_HIT, BACK_HIT); high ground or uphill (HEIGHT_HIT)
##   real time   the guard: how much of the blow the target turns aside by angle (RealtimeRules.guard_percent), height as damage
## The angle and the numbers come from the rules (BattleController.angle_of), never worked out here. It only shows things.

const COLORS := {BattleController.Angle.FRONT: Color(1.0, 0.36, 0.3), BattleController.Angle.SIDE: Color(1.0, 0.78, 0.35),
	BattleController.Angle.BACK: Color(0.42, 1.0, 0.55)}
const INNER := 0.34  ## ring radius, in tiles
const OUTER := 0.47
const LIFT := 0.11  ## above the tile top (over the floor highlights)
const STEPS := 10  ## segments per quarter
const DIM := 0.22  ## alpha of the quarters the attacker is not in
const LIT := 0.9

var board: Board3D
var ring: MeshInstance3D
var tag: Label3D
var _mat: StandardMaterial3D
var _t := 0.0
var shown_angle := -1  ## the lit quarter (BattleController.Angle), -1 when hidden (tests read it)
var shown_text := ""


func _init(b: Board3D = null) -> void:
	board = b


func _ready() -> void:
	name = "AngleGuide"
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.vertex_color_use_as_albedo = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.no_depth_test = true
	_mat.render_priority = 20
	ring = MeshInstance3D.new()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	tag = Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0011
	tag.font_size = 30
	tag.outline_size = 10
	tag.outline_modulate = Color(0.02, 0.03, 0.05, 0.9)
	tag.render_priority = 21
	tag.outline_render_priority = 20
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.font = Typography.font(Typography.Role.BODY_STRONG)
	add_child(tag)
	hide_guide()


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	ring.transparency = 0.12 * (0.5 + 0.5 * sin(_t * 5.0))  # a slow breath, so it reads as live


## Shows the guide for `bu` striking `target` in `battle`. Hides it when there is nothing to show (no target, the user itself).
func show_for(battle: BattleController, bu: BattleUnit, target: BattleUnit) -> void:
	if battle == null or bu == null or target == null or target == bu or board == null:
		hide_guide()
		return
	var angle := BattleController.angle_of(bu, target)
	var face := target.look if target.look != Vector2.ZERO else Vector2(target.facing)
	if face == Vector2.ZERO:
		face = Vector2(0, 1)
	var tc: Array[Vector3] = board.top_corners(target.cell, LIFT)
	var centre := (tc[0] + tc[1] + tc[2] + tc[3]) / 4.0
	ring.mesh = _ring_mesh(centre, face.normalized(), angle)
	ring.material_override = _mat
	var lines := describe(battle, bu, target)
	shown_text = "\n".join(lines)
	tag.text = shown_text
	tag.modulate = COLORS[angle].lerp(Color.WHITE, 0.35)
	tag.position = centre + Vector3(0, 2.05, 0)
	shown_angle = angle
	visible = true


func hide_guide() -> void:
	visible = false
	shown_angle = -1
	shown_text = ""


## The tag's lines for `bu` striking `target`: the angle and what it does, then the height when it matters. Pure (tests call it).
static func describe(battle: BattleController, bu: BattleUnit, target: BattleUnit) -> Array[String]:
	var out: Array[String] = []
	var angle := BattleController.angle_of(bu, target)
	var nm := BattleController.angle_name(angle)
	if battle.realtime:
		var g := RealtimeRules.guard_percent(angle, RealtimeRules.can_react(target))
		out.append("%s  no guard" % nm if g <= 0 else "%s  guards %d%%" % [nm, g])
	else:
		var d: int = {BattleController.Angle.FRONT: BattleController.FRONT_HIT, BattleController.Angle.BACK: BattleController.BACK_HIT}.get(angle, 0)
		out.append(nm if d == 0 else "%s  %+d%% hit" % [nm, d])
	var dh := battle.grid.height(bu.cell) - battle.grid.height(target.cell)
	if absf(dh) >= BattleController.HEIGHT_MIN:
		if battle.realtime:
			var k := clampi(int(dh) * RealtimeRules.HEIGHT_DAMAGE, -2 * RealtimeRules.HEIGHT_DAMAGE, 2 * RealtimeRules.HEIGHT_DAMAGE)
			out.append("%s  %+d%% damage" % ["▲ High ground" if dh > 0 else "▼ Uphill", k])
		else:
			var k := clampi(int(dh) * BattleController.HEIGHT_HIT, -2 * BattleController.HEIGHT_HIT, 2 * BattleController.HEIGHT_HIT)
			out.append("%s  %+d%% hit" % ["▲ High ground" if dh > 0 else "▼ Uphill", k])
	return out


## Four quarters of a flat ring round `centre`: the front quarter is centred on `face` (grid x is world x, grid y is world z).
func _ring_mesh(centre: Vector3, face: Vector2, lit: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base := atan2(face.y, face.x)
	var quarters := [[BattleController.Angle.FRONT, 0.0], [BattleController.Angle.SIDE, PI / 2], [BattleController.Angle.BACK, PI],
		[BattleController.Angle.SIDE, -PI / 2]]
	for q in quarters:
		var col: Color = COLORS[q[0]]
		col.a = LIT if q[0] == lit else DIM
		var inner := INNER if q[0] != lit else INNER - 0.04
		var outer := OUTER if q[0] != lit else OUTER + 0.05
		var mid: float = base + float(q[1])
		var a0 := mid - PI / 4 + 0.06  # a small gap between quarters
		var a1 := mid + PI / 4 - 0.06
		for i in STEPS:
			var u0 := lerpf(a0, a1, float(i) / STEPS)
			var u1 := lerpf(a0, a1, float(i + 1) / STEPS)
			var p := [centre + Vector3(cos(u0) * inner, 0, sin(u0) * inner), centre + Vector3(cos(u0) * outer, 0, sin(u0) * outer),
				centre + Vector3(cos(u1) * outer, 0, sin(u1) * outer), centre + Vector3(cos(u1) * inner, 0, sin(u1) * inner)]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_color(col)
				st.add_vertex(p[k])
	return st.commit()
