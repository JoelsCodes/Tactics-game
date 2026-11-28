class_name TileHighlights
extends Node3D
## Neon-blue floor highlights on the 3D board (shaders/tile_highlight_3d.gdshader): one mesh per kind,
## a quad laid just above each highlighted tile's top. Several kinds can show at once; each region glows
## along its outer border. The board never changes when the view turns, so nothing is rebuilt then.

enum Kind {
	MOVE,    ## where the unit can walk
	REACH,   ## where an attack or skill can be aimed (its footprint)
	AREA,    ## what the aimed attack or skill would hit
	AIM,     ## the aimed tile
	SUMMON,  ## relic props the King can summon onto
	WARNING, ## tiles a telegraphed attack will hit when its caster's next turn comes (stays until then)
	FACE,    ## the four tiles beside a unit that has just moved: click one to turn that way
	THREAT,  ## where the enemies could strike next turn (the T key toggles it)
}

## Look of each kind: [tint, fill, edge, hatch, pulse, brackets]. All in the blue family.
const LOOK := {
	Kind.MOVE: [Color(0.05, 0.45, 1.0), 0.30, 0.95, 0.0, 0.0, 0.0],
	Kind.REACH: [Color(0.18, 0.28, 1.0), 0.22, 0.95, 1.0, 0.0, 0.0],
	Kind.AREA: [Color(0.22, 0.72, 1.0), 0.72, 1.0, 0.0, 1.0, 0.0],
	Kind.AIM: [Color(0.85, 0.97, 1.0), 0.20, 1.0, 0.0, 0.5, 1.0],
	Kind.SUMMON: [Color(0.35, 0.95, 0.95), 0.26, 1.0, 0.0, 0.8, 0.0],
	Kind.WARNING: [Color(1.0, 0.16, 0.06), 0.74, 1.0, 1.0, 1.0, 0.0],
	Kind.FACE: [Color(0.95, 0.8, 0.35), 0.28, 1.0, 0.0, 0.6, 0.0],
	Kind.THREAT: [Color(1.0, 0.3, 0.2), 0.20, 0.9, 1.0, 0.0, 0.0],
}
const LIFT := 0.012  ## height above the tile top (each kind a little higher, so they layer)

var board: Board3D
var cells := {}  ## Kind -> Array[Vector2i]
var meshes := {}  ## Kind -> MeshInstance3D
var _materials := {}  ## Kind -> ShaderMaterial


func _init(b: Board3D = null) -> void:
	board = b


func _ready() -> void:
	var shader := load("res://shaders/tile_highlight_3d.gdshader")
	for k in LOOK:
		var m := ShaderMaterial.new()
		m.shader = shader
		var l: Array = LOOK[k]
		m.set_shader_parameter("tint", l[0])
		m.set_shader_parameter("fill", l[1])
		m.set_shader_parameter("max_alpha", 0.97 if k in [Kind.AREA, Kind.WARNING] else 0.88)  # where damage lands: nearly solid
		m.set_shader_parameter("edge", l[2])
		m.set_shader_parameter("hatch", l[3])
		m.set_shader_parameter("pulse", l[4])
		m.set_shader_parameter("brackets", l[5])
		m.set_shader_parameter("scanlines", 0.5 if k in [Kind.MOVE, Kind.REACH] else 0.2)
		m.render_priority = k  # later kinds draw over earlier ones
		_materials[k] = m
		var mi := MeshInstance3D.new()
		mi.name = "HL_%s" % Kind.keys()[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		meshes[k] = mi


## Shows `kind` on these cells (replacing what that kind showed before). The cells also in `curtained` get one curtain of light round
## them (AreaCurtain) instead of a column on each.
func show_cells(kind: Kind, list: Array, curtained: Array = []) -> void:
	var typed: Array[Vector2i] = []
	typed.assign(list)
	cells[kind] = typed
	_draw(kind)
	if board != null and kind in [Kind.AREA, Kind.WARNING]:
		# light over the area that would be hit (owner, Nov 2026), red where a charging spell will land
		var layer := "area" if kind == Kind.AREA else "warning"
		var color: Color = Board3D.COLUMN_DAMAGE if kind == Kind.AREA else Board3D.COLUMN_WARNING
		board.show_columns(typed.filter(func(c): return not curtained.has(c)), color, layer)
		board.show_curtain(typed.filter(func(c): return curtained.has(c)), color, layer)


func clear(kind: Kind) -> void:
	show_cells(kind, [])


func clear_all() -> void:
	for k in LOOK:
		if k != Kind.WARNING and k != Kind.THREAT:  # the threat overlay is the player's own toggle: it stays until T is pressed again
			# a telegraph stays on the board until it lands (clear it with clear(Kind.WARNING))
			clear(k)


func shown(kind: Kind) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(cells.get(kind, []))
	return out


## Which edges of `c` are on the border of `region`, as a Color: r = the -y edge, g = +x, b = +y,
## a = -x (1 = border). Grid space: the view rotation does not matter in 3D.
static func edge_flags(region: Dictionary, c: Vector2i) -> Color:
	var f := []
	for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
		f.append(0.0 if region.has(c + d) else 1.0)
	return Color(f[0], f[1], f[2], f[3])


func _draw(kind: Kind) -> void:
	var mi: MeshInstance3D = meshes.get(kind)
	if mi == null:
		return
	var list: Array = cells.get(kind, [])
	if list.is_empty():
		mi.mesh = null
		return
	var region := {}
	for c in list:
		region[c] = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lift := LIFT * (1 + int(kind))
	for c in list:
		if not board.in_bounds(c):
			continue
		var col := edge_flags(region, c)
		var tc: Array[Vector3] = board.top_corners(c, lift)  # follows a ramp's tilt
		var a := tc[0]
		var b := tc[1]
		var cc := tc[2]
		var d := tc[3]
		for v in [[a, Vector2(0, 0)], [b, Vector2(1, 0)], [cc, Vector2(1, 1)], [a, Vector2(0, 0)], [cc, Vector2(1, 1)], [d, Vector2(0, 1)]]:
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.set_uv(v[1])
			st.add_vertex(v[0])
	var mesh := st.commit()
	mesh.surface_set_material(0, _materials[kind])
	mi.mesh = mesh
