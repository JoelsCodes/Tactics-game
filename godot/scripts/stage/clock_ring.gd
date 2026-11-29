class_name ClockRing
extends MeshInstance3D
## The turn clock of a real-time run (owner, Nov 28 2026: no loud timer in the middle of the screen; a thin ring under the active character's
## feet that unwraps clockwise). A full ring is a full turn's clock; it dims while the clock is stopped (menus, aiming) and warms toward red
## over the last LOW share.

const SIZE := 1.1  ## the quad, in tiles
const LIFT := 0.13  ## above the tile highlights and a damage area's ground border
const LOW := 0.3
const CALM := Color(1.0, 0.93, 0.74)
const URGENT := Color(1.0, 0.42, 0.24)
const PAUSED_ALPHA := 0.45

var remaining := 1.0
var paused := false
var _material := ShaderMaterial.new()


func _init() -> void:
	var quad := PlaneMesh.new()
	quad.size = Vector2(SIZE, SIZE)
	mesh = quad
	_material.shader = load("res://shaders/clock_ring.gdshader")
	_material.render_priority = 14
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The ring's colour with `k` (0 .. 1) of the clock left.
static func tint_for(k: float) -> Color:
	return CALM if k >= LOW else URGENT.lerp(CALM, clampf(k / LOW, 0.0, 1.0))


## `feet`: where the unit stands; `k`: the share of a full turn's clock left; `top`: the board direction that is up on screen.
func show_clock(feet: Vector3, k: float, is_paused: bool, top: Vector2) -> void:
	remaining = clampf(k, 0.0, 1.0)
	paused = is_paused
	position = feet + Vector3(0, LIFT, 0)
	_material.set_shader_parameter("remaining", remaining)
	_material.set_shader_parameter("tint", tint_for(remaining))
	_material.set_shader_parameter("top", top if top != Vector2.ZERO else Vector2(0, -1))
	_material.set_shader_parameter("alpha", PAUSED_ALPHA if paused else 1.0)
	visible = true
