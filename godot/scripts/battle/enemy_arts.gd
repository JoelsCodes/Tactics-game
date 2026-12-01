class_name EnemyArts
extends RefCounted
## The enemies' own charged attacks (owner, Nov 30 2026: "give enemy exclusive skills that get bigger and harder to dodge and stronger as the
## story progresses"). data/skills/enemy_arts.json: one row per kind and tier. They are not in SkillLibrary.all(), so no relic, drop or party
## member can ever carry one.
##
## Every art is charged (fx "charge"): its area is marked on the ground when it is cast, the caster stands locked until it lands, and its countdown
## runs only while one of the caster's foes is running (BattleController.tick_charges), so the side it threatens always gets time to move.
## It costs no SP; instead it rests for "cooldown" of the caster's own turns.
##
## Tiers follow the story: chapter one 1, chapter two 2, chapter three 3 (WorldData's chapters). A replay at level 4 or 5 brings the next tier.
## Each tier is bigger (more tiles), quicker (a shorter charge) and stronger (a higher rank) than the last. A regular enemy's art has at most
## two waves (MAX_REGULAR_WAVES; owner, Nov 30 2026: keep the tactics, save the bullet hell for bosses); the three- and four-wave patterns are
## boss arts (for_boss), not given to anyone yet.

const FILE := "res://data/skills/enemy_arts.json"
## Kinds without arts of their own borrow another kind's.
const BORROW := {"squire": ["watchman"], "guard": ["watchman"], "rustcrab": ["watchman"], "aide": ["brute"], "sporecap": ["slime"],
	"vesper": ["scout", "hound"], "alpha": ["alpha", "hound"], "priest": []}
## The story's chapters, by map: their tier.
const CHAPTER_TIER := {"map_1": 1, "map_2": 1, "map_3": 1, "map_4": 1, "map_5": 2, "map_6": 2, "map_7": 2,
	"map_8": 3, "map_9": 3, "map_10": 3, "map_11": 3}

static var enabled := true  ## false: no enemy gets its arts (the playtest's comparison runs)
static var _rows: Array = []
static var _skills := {}  ## "kind/tier" -> SkillData (one object per row, so units compare them)


static func _load() -> void:
	if not _rows.is_empty():
		return
	_rows = JSON.parse_string(FileAccess.get_file_as_string(FILE))
	for row in _rows:
		var s := SkillData.new()
		s.display_name = row.name
		var tier := String(row.tier) if typeof(row.tier) == TYPE_STRING else str(int(row.tier))
		s.id = StringName("art_" + String(row.kind) + "_" + tier)
		s.description = row.description
		s.category = Proficiency.Category.ELEMENTAL if String(row.category) == "elemental" else Proficiency.Category.PHYSICAL
		s.rank = SkillData.Rank.keys().find(row.rank) as SkillData.Rank
		s.base_power = int(row.get("power", 0))
		s.sp_cost = 0
		s.animation = String(row.get("animation", "heavy"))
		s.effect = String(row.get("effect", ""))
		s.fx = row.fx
		s.fx["art"] = true
		s.generated = true
		s.enemies_only = true  # an art never strikes its own side
		var key := "%s/%s" % [row.kind, tier]
		if tier == "boss":  # a kind may have several boss arts: boss0, boss1...
			var n := 0
			while _skills.has("%s/boss%d" % [row.kind, n]):
				n += 1
			key = "%s/boss%d" % [row.kind, n]
		_skills[key] = s


## The tier of a battle: the map's chapter (Proving Grounds: by the level picked), one more at levels 4 and 5, at most 3.
static func tier_of(map_id: String, level: int) -> int:
	var t := int(CHAPTER_TIER.get(map_id, 0))
	if t == 0:
		t = 1 + (1 if level >= 3 else 0) + (1 if level >= 5 else 0)
	elif level >= 4:
		t += 1
	return clampi(t, 1, 3)


## The arts a kind uses at a tier (its own, or the ones it borrows).
static func for_kind(kind: String, tier: int) -> Array[SkillData]:
	_load()
	var out: Array[SkillData] = []
	if not enabled:
		return out
	var kinds: Array = BORROW.get(kind, [kind])
	for k in kinds:
		var key := "%s/%s" % [k, str(clampi(tier, 1, 3))]
		if _skills.has(key):
			out.append(_skills[key])
	return out


## A boss's art for a kind (owner, Nov 30 2026: "we will save the bullet hell fights for bosses"): three or more waves, rank S. Regular
## enemies never get these; a boss fight gives them on purpose. null when the kind has none.
static func for_boss(kind: String, which := 0) -> SkillData:
	_load()
	return _skills.get("%s/boss%d" % [kind, which])


## The most waves a regular (non-boss) art may have: the busy patterns are the bosses'.
const MAX_REGULAR_WAVES := 2


## Every regular art (tests, the codex). The boss arts: for_boss.
static func all() -> Array[SkillData]:
	_load()
	var out: Array[SkillData] = []
	for k in _skills:
		if not String(k).contains("/boss"):
			out.append(_skills[k])
	return out


static func is_art(s: SkillData) -> bool:
	return s != null and SkillFx.flag(s, "art")
