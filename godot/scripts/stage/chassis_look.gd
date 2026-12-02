class_name ChassisLook
extends RefCounted
## How a chassis shows on a character (owner, Dec 1 2026): the clothes take the chassis's colour. The Squire keeps the sheet's own look.
## Portraits never change. (Chassis headgear was tried and cancelled by the owner the same day.)
##   data/chassis_cloth.json says which colours of each sheet are cloth (hue bands); shaders/cloth_recolor.gdshaderinc moves them to the
##   chassis's hue. Every sprite shader includes it (unit_plain, unit_hybrid, the 2D unit shader).

const BANDS := 2  ## bands the shader takes

static var _cfg := {}


static func cfg(sheet: String) -> Dictionary:
	if _cfg.is_empty():
		var f := FileAccess.open("res://data/chassis_cloth.json", FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f != null else {}
		_cfg = d.get("sheets", {}) if d is Dictionary else {}
	return _cfg.get(Character.sheet(sheet), _cfg.get(sheet, {}))


## The chassis `u` wears, or "" (none / an enemy / the Squire, which keeps the sheet's look).
static func worn(u: UnitData) -> String:
	if u == null or not u.is_human() or u.stats == null or u.stats.chassis == null:
		return ""
	var id := String(u.stats.chassis.id)
	return "" if id == "squire" else id


## The party member drawn with sheet `sheet`, if any (cutscenes ask for a sheet, not a member).
static func member_for_sheet(sheet: String) -> UnitData:
	var g := GameSession.game if GameSession.game != null else null
	if g == null or g.roster == null:
		return null
	for u in g.roster.all_units():
		if u != null and UnitLook.sheet_for(u) == sheet:
			return u
	return null


## Sets the recolour uniforms on `mat` for `sheet` wearing `chassis` ("" turns it off).
static func apply_cloth(mat: ShaderMaterial, sheet: String, chassis: String) -> void:
	if mat == null:
		return
	var bands: Array = cfg(sheet).get("bands", [])
	var on := chassis != "" and not bands.is_empty() and Chassis.LIST.has(chassis)
	mat.set_shader_parameter("cloth_on", on)
	if not on:
		return
	var col := Color(String(Chassis.def(chassis).get("color", "#888888")))
	mat.set_shader_parameter("cloth_target", Vector3(col.h, col.s, col.v))
	for i in BANDS:
		var b: Dictionary = bands[i] if i < bands.size() else {}
		mat.set_shader_parameter("cloth_band%d" % i, Vector4(float(b.get("lo", 0.0)), float(b.get("hi", 0.0)), float(b.get("smin", 2.0)), float(b.get("vmin", 0.0))))
		mat.set_shader_parameter("cloth_vmax%d" % i, float(b.get("vmax", 1.0)) if not b.is_empty() else -1.0)
