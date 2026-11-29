class_name FireTrail
extends Node3D
## The burning tiles on the board (BattleController.fires; Elemental Footsteps): flames that join from tile to tile into a wall along the
## trail, a glowing patch on every shut tile, embers and firelight. Flames in their last turn cycle burn lower.

const HEIGHT := 1.15  ## tiles
const FADING_HEIGHT := 0.7  ## the share of it in the last cycle
const STUB := 0.42  ## how far a flame sheet reaches from the tile's centre where no neighbour burns
const LIFT := 0.1  ## the ground patch, above the tile highlights
const MAX_LIGHTS := 6
const EMBERS_PER_TILE := 7
const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]

var cells: Array[Vector2i] = []  ## what is drawn now
var _flames := _layer("res://shaders/fire_wall.gdshader", 11)
var _ground := _layer("res://shaders/fire_ground.gdshader", 9)
var _lights: Array[OmniLight3D] = []
var _embers: CPUParticles3D


func _layer(shader: String, priority: int) -> MeshInstance3D:
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	m.set_shader_parameter("noise", AreaCurtain.streak_texture())
	m.render_priority = priority
	var mi := MeshInstance3D.new()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## The flame sheets of `fires` as [cell, side]: one half-sheet from each burning tile's centre toward every side, a full half tile where
## the neighbour burns too (so two of them join) and a shorter tongue where it does not.
static func sheets(fires: Dictionary) -> Array:
	var out := []
	for c in fires:
		for side in SIDES:
			out.append([c, side, 0.5 if fires.has(c + side) else STUB * (0.45 if SIDES.any(func(d): return fires.has(c + d)) else 1.0)])
	return out


## Redraws the fire from BattleController.fires.
func sync(board: Board3D, fires: Dictionary) -> void:
	cells.assign(fires.keys())
	for l in _lights:
		l.queue_free()
	_lights.clear()
	if _embers != null:
		_embers.queue_free()
		_embers = null
	if fires.is_empty():
		_flames.mesh = null
		_ground.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sheet in sheets(fires):
		var c: Vector2i = sheet[0]
		var side: Vector2i = sheet[1]
		var a := board.top_point(c.x, c.y) + Vector3(0, 0.03, 0)
		var b := a + Vector3(side.x, 0, side.y) * float(sheet[2])
		var up := Vector3(0, HEIGHT * (1.0 if int(fires[c].turns) > 1 else FADING_HEIGHT), 0)
		var ua := a.x + a.z  # distance along the ground, so the pattern runs on from tile to tile
		var ub := b.x + b.z
		for v in [[a, Vector2(ua, 0)], [b, Vector2(ub, 0)], [b + up, Vector2(ub, 1)], [a, Vector2(ua, 0)], [b + up, Vector2(ub, 1)], [a + up, Vector2(ua, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	_flames.mesh = st.commit()
	var floor_st := SurfaceTool.new()
	floor_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for c in fires:
		var k := board.top_corners(c, LIFT)
		var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for i in [0, 1, 2, 0, 2, 3]:
			floor_st.set_uv(uvs[i])
			floor_st.add_vertex(k[i])
	_ground.mesh = floor_st.commit()
	_add_lights(board)
	_add_embers(board)


func _add_lights(board: Board3D) -> void:
	var count := mini(MAX_LIGHTS, ceili(cells.size() / 2.0))
	for n in count:
		var c: Vector2i = cells[int((n + 0.5) * cells.size() / count)]
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.52, 0.18)
		l.light_energy = 1.4
		l.omni_range = 2.8
		l.shadow_enabled = false
		l.position = board.top_point(c.x, c.y) + Vector3(0, 0.8, 0)
		add_child(l)
		_lights.append(l)


func _add_embers(board: Board3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var points := PackedVector3Array()
	for c in cells:
		for i in 10:
			points.append(board.top_point(c.x, c.y) + Vector3(rng.randf_range(-0.4, 0.4), 0.4, rng.randf_range(-0.4, 0.4)))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.render_priority = 12
	quad.material = mat
	_embers = CPUParticles3D.new()
	_embers.mesh = quad
	_embers.amount = EMBERS_PER_TILE * cells.size()
	_embers.lifetime = 1.1
	_embers.preprocess = 1.1
	_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	_embers.emission_points = points
	_embers.direction = Vector3.UP
	_embers.spread = 20.0
	_embers.gravity = Vector3(0, 0.3, 0)
	_embers.initial_velocity_min = 0.4
	_embers.initial_velocity_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.9, 0.45))
	ramp.set_color(1, Color(1.0, 0.25, 0.05, 0.0))
	_embers.color_ramp = ramp
	_embers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_embers)
