class_name AreaCurtain
extends Node3D
## The finished-look beams over a skill's damage tiles (owner, Nov 28 2026: shape, moving texture, grounding). Tried on Lightning Lance first
## (a skill asks for it with fx "beam": "curtain"); other skills keep Board3D's plain light columns.
##   shape    one wall of light round the outline of the whole area, none between its tiles, with a ragged top that fades out
##   texture  pixel streaks rising at two speeds, brightest at the foot (the textures are drawn here, so they tile without seams)
##   ground   a patterned border inside the outline, coloured light on the ground and units, and sparks rising from the tiles

const HEIGHT := 4.4
const BORDER_WIDTH := 0.22  ## tiles, inward from the outline
const BORDER_LIFT := 0.11  ## above the tile highlights (TileHighlights.LIFT layers)
const MAX_LIGHTS := 6
const SPARKS_PER_TILE := 10
const FADE := 0.18
const SIDES: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

static var _streaks: ImageTexture
static var _runes: ImageTexture

var cells: Array[Vector2i] = []
var tint := Color.WHITE
var _materials: Array[ShaderMaterial] = []
var _lights: Array[OmniLight3D] = []
var _sparks: CPUParticles3D


## The outline of `region`: every [tile, side index] whose neighbour on that side is not in it.
static func outline(region: Array) -> Array:
	var set := {}
	for c in region:
		set[c] = true
	var out := []
	for c in set:
		for i in 4:
			if not set.has(c + SIDES[i]):
				out.append([c, i])
	return out


func build(board: Board3D, list: Array, color: Color) -> void:
	cells.assign(list)
	tint = color
	var edges := outline(cells)
	_add_mesh(_walls(board, edges), "res://shaders/area_curtain.gdshader", streak_texture(), 2)
	_add_mesh(_border(board, edges), "res://shaders/area_border.gdshader", rune_texture(), 12)
	_add_lights(board)
	_add_sparks(board)
	_set_strength(0.0)
	create_tween().tween_method(_set_strength, 0.0, 1.0, FADE)


## Fades out and frees itself.
func dismiss() -> void:
	if _sparks != null:
		_sparks.emitting = false
	var tw := create_tween()
	tw.tween_method(_set_strength, 1.0, 0.0, FADE)
	tw.tween_callback(queue_free)


func _set_strength(a: float) -> void:
	for m in _materials:
		m.set_shader_parameter("alpha", a)
	for l in _lights:
		l.light_energy = 1.5 * a


## The two corners of side `i` of tile `c` (TileHighlights' corner order: -y, +x, +y, -x).
static func _ends(corners: Array[Vector3], i: int) -> Array[Vector3]:
	var out: Array[Vector3] = [corners[i], corners[(i + 1) % 4]]
	return out


## How far along the board a point of a side is, so the pattern runs on without a seam from tile to tile.
static func _along(p: Vector3, i: int) -> float:
	return (p.x if i % 2 == 0 else p.z) + 0.37 * i


func _walls(board: Board3D, edges: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in edges:
		var i: int = e[1]
		var ends := _ends(board.top_corners(e[0], 0.02), i)
		var a := ends[0]
		var b := ends[1]
		var up := Vector3(0, HEIGHT, 0)
		var ua := _along(a, i)
		var ub := _along(b, i)
		for v in [[a, Vector2(ua, 0)], [b, Vector2(ub, 0)], [b + up, Vector2(ub, 1)], [a, Vector2(ua, 0)], [b + up, Vector2(ub, 1)], [a + up, Vector2(ua, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()


func _border(board: Board3D, edges: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in edges:
		var i: int = e[1]
		var ends := _ends(board.top_corners(e[0], BORDER_LIFT), i)
		var a := ends[0]
		var b := ends[1]
		var side := SIDES[i]
		var inward := Vector3(-side.x, 0, -side.y) * BORDER_WIDTH
		var ua := _along(a, i)
		var ub := _along(b, i)
		for v in [[a, Vector2(ua, 0)], [b, Vector2(ub, 0)], [b + inward, Vector2(ub, 1)], [a, Vector2(ua, 0)], [b + inward, Vector2(ub, 1)], [a + inward, Vector2(ua, 1)]]:
			st.set_uv(v[1])
			st.add_vertex(v[0])
	return st.commit()


func _add_mesh(mesh: ArrayMesh, shader: String, tex: Texture2D, priority: int) -> void:
	var m := ShaderMaterial.new()
	m.shader = load(shader)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("pattern", tex)
	m.set_shader_parameter("height", HEIGHT)
	m.render_priority = priority
	_materials.append(m)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## Coloured light on the ground and on whoever stands there: a few lamps spread evenly along the area.
func _add_lights(board: Board3D) -> void:
	var count := mini(MAX_LIGHTS, ceili(cells.size() / 2.0))
	for n in count:
		var c: Vector2i = cells[int((n + 0.5) * cells.size() / count)]
		var l := OmniLight3D.new()
		l.light_color = tint
		l.omni_range = 2.6
		l.shadow_enabled = false
		l.position = board.top_point(c.x, c.y) + Vector3(0, 0.7, 0)
		add_child(l)
		_lights.append(l)


## Small sparks rising from all over the tiles.
func _add_sparks(board: Board3D) -> void:
	if cells.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var points := PackedVector3Array()
	for c in cells:
		for i in 12:
			points.append(board.top_point(c.x, c.y) + Vector3(rng.randf_range(-0.48, 0.48), 0.08, rng.randf_range(-0.48, 0.48)))
	var quad := QuadMesh.new()
	quad.size = Vector2(0.045, 0.26)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.render_priority = 13
	quad.material = mat
	_sparks = CPUParticles3D.new()
	_sparks.mesh = quad
	_sparks.amount = SPARKS_PER_TILE * cells.size()
	_sparks.lifetime = 0.9
	_sparks.preprocess = 0.9
	_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	_sparks.emission_points = points
	_sparks.direction = Vector3.UP
	_sparks.spread = 6.0
	_sparks.gravity = Vector3.ZERO
	_sparks.initial_velocity_min = 0.8
	_sparks.initial_velocity_max = 3.2
	_sparks.scale_amount_min = 0.5
	_sparks.scale_amount_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, tint.lerp(Color.WHITE, 0.85))
	ramp.set_color(1, Color(tint.r, tint.g, tint.b, 0.0))
	_sparks.color_ramp = ramp
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sparks)


## 64 x 128 pixels, tiling both ways. r: thin bright streaks; g: wider faint ones; b: soft noise (the ragged top).
static func streak_texture() -> ImageTexture:
	if _streaks != null:
		return _streaks
	var w := 64
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var layers: Array[PackedFloat32Array] = []
	for spec in [[70, 1, 10, 44, 1.0], [26, 3, 24, 70, 0.7]]:  # count, width, shortest, longest, strength
		var buf := PackedFloat32Array()
		buf.resize(w * h)
		for s in spec[0]:
			var x := rng.randi_range(0, w - 1)
			var y := rng.randi_range(0, h - 1)
			var length := rng.randi_range(spec[2], spec[3])
			var power: float = rng.randf_range(0.45, 1.0) * spec[4]
			for j in length:
				var t := float(j) / length  # 0 at the tail, 1 at the bright head (the streak rises head first)
				for k in spec[1]:
					var side: float = 1.0 if spec[1] == 1 or k == 1 else 0.5
					var at: int = ((y + j) % h) * w + (x + k) % w
					buf[at] = maxf(buf[at], power * t * t * side)
		layers.append(buf)
	var coarse := PackedFloat32Array()
	for i in 16 * 16:
		coarse.append(rng.randf())
	for py in h:
		for px in w:
			var gx := px / 4.0
			var gy := py / 8.0
			var x0 := int(gx)
			var y0 := int(gy)
			var fx := smoothstep(0.0, 1.0, gx - x0)
			var fy := smoothstep(0.0, 1.0, gy - y0)
			var top := lerpf(coarse[(y0 % 16) * 16 + x0 % 16], coarse[(y0 % 16) * 16 + (x0 + 1) % 16], fx)
			var low := lerpf(coarse[((y0 + 1) % 16) * 16 + x0 % 16], coarse[((y0 + 1) % 16) * 16 + (x0 + 1) % 16], fx)
			img.set_pixel(px, py, Color(layers[0][py * w + px], layers[1][py * w + px], lerpf(top, low, fy)))
	_streaks = ImageTexture.create_from_image(img)
	return _streaks


## 48 x 8 pixels, tiling along: the border's pattern, a solid outer line and small angular marks inside it.
static func rune_texture() -> ImageTexture:
	if _runes != null:
		return _runes
	var rows := [
		"################################################",
		"################################################",
		"................................................",
		"..##....#....###....#.#.....##.....#.....###....",
		"...##...##....#....##.##...##.....###......#....",
		"..##....#.#...###...#.#.....##...#...#...###....",
		"................................................",
		"####..######..####..######..####..######..####..",
	]
	var img := Image.create(48, 8, false, Image.FORMAT_RGB8)
	for y in 8:
		for x in 48:
			img.set_pixel(x, y, Color.WHITE if rows[y][x] == "#" else Color.BLACK)
	_runes = ImageTexture.create_from_image(img)
	return _runes
