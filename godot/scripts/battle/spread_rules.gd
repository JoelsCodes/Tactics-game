class_name SpreadRules
extends RefCounted
## Two rules that hold every damaging skill near the plain attack.
##
## 1 THE BAND (owner, Dec 1 2026: "make sure [skills] do more than a plain attack but it shouldn't be much more"). Whatever its own formula
## says, a damaging skill's hit is held between a floor and a ceiling over the user's plain attack on the same target. Both rise with the
## skill's rank, so a stronger skill still hits harder than a weak one, and none dwarfs the attack:
##   rank      E          D          C          B          A          S
##   hit    110-125%   114-129%   118-133%   122-137%   126-141%   130-145%
## What a skill earns by its own conditions (execute on a weak target, a bonus against a status, a gamble) comes on top. Heals, support,
## percent-of-HP skills and skills that must not kill are left alone.
##
## 2 THE PRICE OF HITTING MANY TILES (owner, Dec 1 2026: "enemy skills that hit multiple squares should hit less hard. There has to be a downside to
## multiple target attacks"). An enemy skill that covers more than one tile always lands softer than a single-target blow from the same enemy,
## and the more tiles it covers the softer it lands. Its damage is capped at a percent of that blow: never raised, only cut.
##
##   tiles covered   cap
##   1               none
##   2 to 5          70%
##   6 to 14         60%
##   15 or more      50%
##
## The single-target blow it is measured against is the enemy's plain attack on the same target. A spell is measured against the larger of that
## and its own damage after the band, so a caster with a weak staff does not end up with spells that barely hurt. The tiles are the pattern's
## own (every wave together, on open ground), so a wall that clips an area does not make it hit harder.
##
## The party pays the same price, more gently (the same owner note: "there has to be a downside to multiple target attacks"): 2 to 5 tiles
## up to 100% of the plain attack per target, 6 to 14 up to 90%, 15 or more up to 80%.

## [fewest tiles, percent of the single-target blow], biggest first.
const CAPS := [[15, 50], [6, 60], [2, 70]]
const PARTY_CAPS := [[15, 80], [6, 90], [2, 100]]
const BAND_FLOOR := 1.10  ## a rank E skill's least, over the plain attack
const BAND_RANK := 0.04  ## added per rank above E
const BAND_WIDTH := 0.15  ## the room between the floor and the ceiling
const OPEN := 41  ## the side of the open ground the patterns are counted on

static var _open: TacticalGrid
static var _counts := {}  ## SkillData -> tiles


## The least and most a skill of `s`'s rank may hit for, as shares of the plain attack.
static func band_of(s: SkillData) -> Vector2:
	var lo := BAND_FLOOR + BAND_RANK * int(s.rank)
	return Vector2(lo, lo + BAND_WIDTH)


## `raw` (the skill's own formula on `target` at `tile`) held inside the skill's band over the plain attack (rule 1).
static func band(user: BattleUnit, target: BattleUnit, action: BattleAction, area: TargetArea, tile: Vector2i, raw: int) -> int:
	var s := action.skill
	if s == null or raw <= 0 or DamageFormula.flat_defense or s.spare or s.fx.has("pct_hp"):
		return raw
	var blow := DamageFormula.amount(user, target, BattleAction.attack(), 1, area, tile)
	if blow <= 0:
		return raw
	var b := band_of(s)
	var least := ceili(blow * b.x - 0.001)
	return clampi(raw, least, maxi(least, floori(blow * b.y)))


const MANY_HITS_ROOM := 0.10  ## a flurry may reach this much past its rank's ceiling
const RECOIL_ROOM := 0.15  ## a skill that hurts its user may reach this much past it


## The ceiling again on the finished number, after the skill's own multipliers (several strikes, a damage scale): they may not carry it past
## the band. What the skill earns by a condition met (execute, a bonus against a status, desperation) still counts on top.
static func ceiling(user: BattleUnit, target: BattleUnit, action: BattleAction, area: TargetArea, tile: Vector2i, amount: int) -> int:
	var s := action.skill
	if s == null or amount <= 0 or DamageFormula.flat_defense or s.spare or s.fx.has("pct_hp"):
		return amount
	var blow := DamageFormula.amount(user, target, BattleAction.attack(), 1, area, tile)
	if blow <= 0:
		return amount
	var top := band_of(s).y
	if int(s.fx.get("hits", 1)) > 1:
		top += MANY_HITS_ROOM
	if s.fx.get("self", {}) is Dictionary and s.fx.get("self", {}).has("recoil_pct"):
		top += RECOIL_ROOM
	top *= 1.0 + SkillFx.condition_bonus(user, target, s) / 100.0
	return mini(amount, maxi(ceili(blow * band_of(s).x - 0.001), floori(blow * top)))


static func percent(tiles: int, party := false) -> int:
	for row in (PARTY_CAPS if party else CAPS):
		if tiles >= int(row[0]):
			return int(row[1])
	return 100


## How many tiles the skill's own pattern covers (1 for a single-target skill).
static func tiles_of(s: SkillData) -> int:
	if s == null:
		return 1
	if _counts.has(s):
		return _counts[s]
	var n := 1
	if SkillFx.num(s, "line") > 0:
		n = SkillFx.num(s, "line")
	elif SkillFx.num(s, "square") > 0:
		n = SkillFx.num(s, "square") * SkillFx.num(s, "square")
	else:
		if _open == null:
			var row := []
			row.resize(OPEN)
			row.fill("g0")
			var rows := []
			for y in OPEN:
				rows.append(" ".join(PackedStringArray(row)))
			_open = TacticalGrid.from_rows(rows)
		var from := Vector2i(OPEN / 2, OPEN / 2)
		var all := {}
		for p in SkillShape.waves(s):
			for c in SkillShape.tiles(_open, p, from, from + Vector2i(1, 0), SkillShape.shape_of(s)):
				all[c] = true
		var blast := SkillFx.num(s, "blast")
		if blast > 0:
			for c in SkillFx.blast_tiles(_open, from + Vector2i(1, 0), blast):
				all[c] = true
		n = maxi(1, all.size())
	_counts[s] = n
	return n


## `amount` (what the skill would deal to `target` on `tile`) after the cap on many-tile skills (rule 2).
static func limit(user: BattleUnit, target: BattleUnit, action: BattleAction, tile: Vector2i, skill_level: int, amount: int) -> int:
	if action.skill == null or amount <= 0 or DamageFormula.flat_defense:
		return amount
	var party := user.team == 0
	var tiles := tiles_of(action.skill)
	if tiles <= 1:
		return amount
	var cap := percent(tiles, party)
	var one := TargetArea.new()
	one.origin = user.cell
	one.aim = tile
	one.tiles = [tile]
	var blow := DamageFormula.amount(user, target, BattleAction.attack(), 1, one, tile)
	if action.category() != Proficiency.Category.PHYSICAL and not party:
		blow = maxi(blow, band(user, target, action, one, tile, DamageFormula.amount(user, target, action, skill_level, one, tile)))
	return mini(amount, maxi(1, blow * cap / 100))
