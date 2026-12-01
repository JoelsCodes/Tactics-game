class_name SkillShape
extends RefCounted
## Where a skill can be aimed and which tiles it covers (owner, Nov 30 2026: "you can change how skill range is dictated, it won't be by
## equipment anymore"). A skill's reach and shape are its own: they come from its "fx" object, or from its proficiency and rank when it names
## none. Only the basic attack still follows the weapon style and stance (BattleController.is_styled).
##
## fx keys (all optional):
##   "shape"   tile (default) | near | diamond | ring | box | boxring | cross | xcross | star | checker | beam | band
##   "size"    the shape's radius (cross/star: arm length; beam: length; checker/box: radius; band: ignored)
##   "inner"   ring / boxring: the radius left untouched inside (a safe eye in the middle)
##   "width"   beam / band / cross: thickness in tiles (odd: 1, 3, 5)
##   "range"   how far from the user it can be aimed, in steps (Manhattan)
##   "centre"  "self": the shape sits on the user (a shockwave); it is aimed at the user's own tile and never hits the user
##   "parity"  checker: 0 = the aimed tile's colour is struck, 1 = the other colour
##   "waves"   a charged skill that lands in several beats: a list of objects, each laid over the skill's own fx (a wave may change any key
##             above) with "delay": seconds after the first beat. Each wave is its own mark on the ground with its own countdown.
## The existing "line" (N tiles), "square" (N a side) and "blast" (a radius round the aim) keep working as before.

const VERTICAL_REACH := 3  ## levels above or below the shape's centre a covered tile may be (cliffs higher than this shelter)

## Default reach (steps) for a skill without its own "range", by proficiency, before the rank bonus (RANK_RANGE).
const CATEGORY_RANGE := {
	Proficiency.Category.PHYSICAL: 2,  ## a lunge: any tile within 2 steps
	Proficiency.Category.ELEMENTAL: 3,
	Proficiency.Category.VOID: 3,
	Proficiency.Category.HEALING: 3,
	Proficiency.Category.STATUS: 3,
	Proficiency.Category.TACTICAL: 3,
}
## Extra reach for the stronger ranks of the spell proficiencies (physical skills stay at arm's length unless they say otherwise).
const RANK_RANGE := {SkillData.Rank.E: 0, SkillData.Rank.D: 0, SkillData.Rank.C: 1, SkillData.Rank.B: 1, SkillData.Rank.A: 2, SkillData.Rank.S: 2}

const SHAPES := ["tile", "near", "diamond", "ring", "box", "boxring", "cross", "xcross", "star", "checker", "beam", "band"]


## Whether the skill has a shape of its own in its fx (one of SHAPES, or waves).
static func has_shape(s: SkillData) -> bool:
	return s != null and (s.fx.has("shape") or s.fx.has("waves"))


## The skill's shape name: its own, or the default "tile" ("near": the 8 tiles round the user, for a skill that asks for it).
static func shape_of(s: SkillData) -> String:
	if s != null and s.fx.has("shape"):
		return String(s.fx["shape"])
	return "tile"


## How far the skill can be aimed (steps).
static func range_of(s: SkillData) -> int:
	if s == null:
		return 1
	if s.fx.has("range"):
		return int(s.fx["range"])
	var base := int(CATEGORY_RANGE.get(s.category, 3))
	if s.is_physical():
		return base
	return base + int(RANK_RANGE.get(s.rank, 0))


static func centred_on_self(p: Dictionary) -> bool:
	return String(p.get("centre", "")) == "self"


## The parameters of each beat: one for an ordinary skill, one per wave for a skill with "waves" (each laid over the skill's fx).
static func waves(s: SkillData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var base: Dictionary = s.fx.duplicate() if s != null else {}
	base.erase("waves")
	if s == null or not s.fx.has("waves"):
		base["delay"] = 0.0
		out.append(base)
		return out
	for w in s.fx["waves"]:
		var p := base.duplicate()
		for k in (w as Dictionary):
			p[k] = w[k]
		p["delay"] = float(p.get("delay", 0.0))
		out.append(p)
	return out


## Whether only the front and the sides are open to the skill (owner, Nov 30 2026: facing matters for physical skills): a physical skill
## without a shape of its own never reaches a tile behind its user.
static func front_only(s: SkillData) -> bool:
	return s != null and s.is_physical() and not has_shape(s) and not s.fx.has("line") and not s.fx.has("square")


## Tiles the user can aim the skill at from `from`, looking `facing` (ZERO: any way).
static func aims(grid: TacticalGrid, s: SkillData, from: Vector2i, facing := Vector2i.ZERO) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var p: Dictionary = waves(s)[0]
	if centred_on_self(p):
		out.append(from)
		return out
	var shape := String(p.get("shape", shape_of(s)))
	if shape == "near":
		for d in _eight():
			var c: Vector2i = from + d
			if _ground(grid, c) and absf(grid.height(c) - grid.height(from)) <= VERTICAL_REACH:
				out.append(c)
		return out
	if shape == "beam":
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			for c in beam(grid, from, d, int(p.get("size", 4)), 1):
				if not out.has(c):
					out.append(c)
		return out
	var reach := int(p.get("range", range_of(s)))
	var oh := grid.height(from)
	var front := front_only(s) and facing != Vector2i.ZERO
	for dy in range(-reach, reach + 1):
		for dx in range(-reach + absi(dy), reach - absi(dy) + 1):
			var c := from + Vector2i(dx, dy)
			if c == from and reach > 0 and not shape in ["diamond", "ring", "box", "boxring", "cross", "xcross", "star", "checker"]:
				continue  # a single-tile skill is not aimed at its own user (blast and area shapes may be)
			if front and (c - from).x * facing.x + (c - from).y * facing.y < 0:
				continue  # behind it: a physical skill reaches the front and the sides only
			if _ground(grid, c) and absf(grid.height(c) - oh) <= VERTICAL_REACH + 2:
				out.append(c)
	return out


static func _eight() -> Array[Vector2i]:
	return [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


static func _ground(grid: TacticalGrid, c: Vector2i) -> bool:
	return grid.in_bounds(c) and not grid.is_void(c) and not grid.is_obstacle(c)


## The tiles one beat covers, for a user at `from` aiming at `aim` (`p`: that beat's parameters). The user's own tile is left in; the
## controller takes it out.
static func tiles(grid: TacticalGrid, p: Dictionary, from: Vector2i, aim: Vector2i, fallback_shape := "tile") -> Array[Vector2i]:
	var shape := String(p.get("shape", fallback_shape))
	var centre := from if centred_on_self(p) else aim
	var size := int(p.get("size", 1))
	var inner := int(p.get("inner", -1))
	var width := maxi(1, int(p.get("width", 1)))
	var out: Array[Vector2i] = []
	match shape:
		"tile", "near":
			out.append(centre)
		"diamond", "ring":
			for dy in range(-size, size + 1):
				for dx in range(-size, size + 1):
					var m := absi(dx) + absi(dy)
					if m <= size and m > inner:
						out.append(centre + Vector2i(dx, dy))
		"box", "boxring":
			for dy in range(-size, size + 1):
				for dx in range(-size, size + 1):
					if maxi(absi(dx), absi(dy)) > inner:
						out.append(centre + Vector2i(dx, dy))
		"checker":
			var par := (centre.x + centre.y + int(p.get("parity", 0))) % 2
			for dy in range(-size, size + 1):
				for dx in range(-size, size + 1):
					var c := centre + Vector2i(dx, dy)
					if posmod(c.x + c.y, 2) == posmod(par, 2):
						out.append(c)
		"cross", "xcross", "star":
			out.append(centre)
			var dirs: Array[Vector2i] = []
			if shape != "xcross":
				dirs.append_array([Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)])
			if shape != "cross":
				dirs.append_array([Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)])
			var half := (width - 1) / 2
			for d in dirs:
				for i in range(1, size + 1):
					var c: Vector2i = centre + d * i
					out.append(c)
					if half > 0 and (d.x == 0 or d.y == 0):  # a thick cross: rows beside each orthogonal arm
						var side := Vector2i(d.y, d.x)
						for k in range(1, half + 1):
							out.append(c + side * k)
							out.append(c - side * k)
		"beam":
			var d := _dir(from, aim)
			return beam(grid, from, d, size, width)
		"band":
			var d := _dir(from, aim)
			var half := (width - 1) / 2
			if d.x != 0:  # aimed east or west: whole columns through the aim
				for x in range(aim.x - half, aim.x + half + 1):
					for y in grid.depth:
						out.append(Vector2i(x, y))
			else:
				for y in range(aim.y - half, aim.y + half + 1):
					for x in grid.width:
						out.append(Vector2i(x, y))
			return _keep(grid, out, aim, 99)
	return _keep(grid, out, centre, VERTICAL_REACH)


## A straight band `width` wide from `from` (not included) `n` tiles along `d`; it stops at a wall the band's middle meets.
static func beam(grid: TacticalGrid, from: Vector2i, d: Vector2i, n: int, width: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var half := (maxi(1, width) - 1) / 2
	var side := Vector2i(d.y, d.x)
	var oh := grid.height(from)
	for i in range(1, n + 1):
		var c := from + d * i
		if not grid.in_bounds(c) or grid.is_obstacle(c) or (not grid.is_void(c) and absf(grid.height(c) - oh) > VERTICAL_REACH):
			break
		for k in range(-half, half + 1):
			var t := c + side * k
			if _ground(grid, t) and absf(grid.height(t) - oh) <= VERTICAL_REACH and not out.has(t):
				out.append(t)
	return out


static func _dir(from: Vector2i, aim: Vector2i) -> Vector2i:
	var d := aim - from
	if d == Vector2i.ZERO:
		return Vector2i(0, 1)
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0)
	return Vector2i(0, signi(d.y))


static func _keep(grid: TacticalGrid, cells: Array[Vector2i], centre: Vector2i, reach: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var ch := grid.height(centre) if grid.in_bounds(centre) else 0.0
	for c in cells:
		if _ground(grid, c) and absf(grid.height(c) - ch) <= reach and not out.has(c):
			out.append(c)
	return out


## Every tile any beat of the skill covers (what aiming shows), in beat order without repeats.
static func all_tiles(grid: TacticalGrid, s: SkillData, from: Vector2i, aim: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for p in waves(s):
		for c in tiles(grid, p, from, aim, shape_of(s)):
			if not out.has(c):
				out.append(c)
	return out


## One line for the menus: how far and what shape.
static func describe(s: SkillData) -> String:
	if s == null:
		return ""
	if SkillFx.flag(s, "self_only"):
		return "Self"
	var w := waves(s)
	var p: Dictionary = w[0]
	var shape := String(p.get("shape", shape_of(s)))
	var size := int(p.get("size", 1))
	var where := "around the user" if centred_on_self(p) else "range %d" % int(p.get("range", range_of(s)))
	var what: String = {
		"tile": "one tile", "near": "a tile next to the user", "diamond": "a diamond, radius %d" % size,
		"ring": "a ring, radius %d (safe inside %d)" % [size, int(p.get("inner", 0))], "box": "a %dx%d square" % [size * 2 + 1, size * 2 + 1],
		"boxring": "a square ring, radius %d" % size, "cross": "a cross, arms %d" % size, "xcross": "a diagonal cross, arms %d" % size,
		"star": "a star, arms %d" % size, "checker": "a checkerboard, %dx%d" % [size * 2 + 1, size * 2 + 1],
		"beam": "a beam %d long, %d wide" % [size, int(p.get("width", 1))], "band": "%d full row(s) across the map" % int(p.get("width", 1)),
	}.get(shape, shape)
	if shape == "beam":
		where = "from the user"
	var out: String = "%s, %s" % [what, where] if shape != "near" else what
	if front_only(s):
		out += ", front and sides"
	if w.size() > 1:
		out += ", %d waves" % w.size()
	return out
