class_name Chassis
extends RefCounted
## The chassis system (owner, Dec 2026: "call it the chassis system instead of job"; design page "Hollowmark Job System Design").
## Relics still decide WHAT a character can do (skills drop at random and are learned by use). A chassis decides how good they are at it and
## what else they bring:
##   ranks     it raises or lowers proficiency ranks by one step (owner: yes, ranks may change with a chassis). Ranks set how fast skills level.
##   body      multipliers while worn (Final Fantasy Tactics' model, made gentler: about 85% to 118% where FFT spans 50% to 150%), plus
##             move and jump. They switch the moment the chassis does.
##   growth    growth numbers per stat (lower grows faster; 18 is even, Speed 60): every level-up is grown in the chassis worn at that
##             moment and kept for good (CharacterStats._chassis_growth). The party has no other level growth (owner, Dec 2026).
##   styles    the chess styles it fights best with (+5% damage with a preferred style).
##   passives  fighting in a chassis earns chassis points (CP) and levels 1-5; each level teaches one passive, kept for good in every chassis.
##             Three slots: reaction, support, movement (ChassisField runs them in battle). Level 5 (mastery) adds a small stat for good.
##   unlocks   later chassis open from levels in two others; a story chassis belongs to one character only.
## Not built yet (owner's decisions still open): the extra chassis relic slot, and how a chassis shows on the sprite.
## Every name and number here is a placeholder for the owner to tune.

const SLOTS := ["reaction", "support", "movement"]
const MAX_LEVEL := 5
const LEVEL_CP := [60, 200, 460, 880, 1500]  ## CP in a chassis (all time) for levels 1..5
const ACTION_CP := 10  ## any action in battle
const MATCH_CP := 5  ## the skill's proficiency is one the chassis raises
const KO_CP := 5  ## per foe knocked out
const SPILL_PERCENT := 25  ## allies on the field take this share into their own chassis
const STYLE_PERCENT := 5  ## damage with a preferred weapon style

## id -> definition. ranks: proficiency id -> +1 (better) / -1 (worse). body/mastery: [stat name, flat, percent]. passives: level 1..4 + mastery.
const LIST := {
	"squire": {"name": "Squire", "color": "#9a9a8c", "about": "Where everyone starts: no strengths, no weaknesses.",
		"ranks": {}, "body": [], "growth": {}, "styles": [], "unlock": {},
		"passives": ["steady", "second_wind", "sure_step", "rally_cry"], "mastery": ["MAX_HP", 0, 5]},
	"knight": {"name": "Knight", "color": "#3c64be", "about": "Holds the line: tough, slow, and strikes back.",
		"ranks": {"physical": 1, "elemental": -1}, "body": [["MAX_HP", 0, 12], ["ATTACK", 0, 10], ["DEFENSE", 0, 16], ["MAGIC", 0, -15], ["RESISTANCE", 0, -5], ["SPEED", 0, -5], ["WILL", 0, -5], ["MOVE", -1, 0]], "growth": {"MAX_HP": 15, "ATTACK": 16, "DEFENSE": 14, "MAGIC": 24, "RESISTANCE": 20, "SPEED": 70, "WILL": 20},
		"styles": ["ROOK", "PAWN"], "unlock": {}, "passives": ["counter", "shield_wall", "heavy_step", "guard_break"], "mastery": ["DEFENSE", 1, 0]},
	"scout": {"name": "Scout", "color": "#46964f", "about": "Fast and far-ranging: hits from behind and from above.",
		"ranks": {"tactical": 1, "healing": -1}, "body": [["MAX_HP", 0, -5], ["ATTACK", 0, 5], ["DEFENSE", 0, -8], ["MAGIC", 0, -8], ["RESISTANCE", 0, -5], ["SPEED", 0, 16], ["MOVE", 1, 0], ["JUMP", 1, 0]], "growth": {"MAX_HP": 19, "ATTACK": 17, "DEFENSE": 21, "MAGIC": 22, "RESISTANCE": 20, "SPEED": 45, "WILL": 18},
		"styles": ["KNIGHT", "BISHOP"], "unlock": {}, "passives": ["backstep", "opportunist", "fleet", "high_ground"], "mastery": ["SPEED", 1, 0]},
	"mage": {"name": "Mage", "color": "#8c46be", "about": "Elemental power at the cost of a frail body.",
		"ranks": {"elemental": 1, "physical": -1}, "body": [["MAX_HP", 0, -12], ["ATTACK", 0, -15], ["DEFENSE", 0, -10], ["MAGIC", 0, 18], ["RESISTANCE", 0, 10], ["WILL", 0, 10]], "growth": {"MAX_HP": 22, "ATTACK": 24, "DEFENSE": 22, "MAGIC": 14, "RESISTANCE": 16, "SPEED": 60, "WILL": 15},
		"styles": ["QUEEN", "BISHOP"], "unlock": {}, "passives": ["mana_ward", "quick_cast", "float", "focus"], "mastery": ["MAGIC", 1, 0]},
	"mender": {"name": "Mender", "color": "#ebe1c8", "about": "Keeps the company standing.",
		"ranks": {"healing": 1, "void": -1}, "body": [["ATTACK", 0, -15], ["DEFENSE", 0, -5], ["MAGIC", 0, 8], ["RESISTANCE", 0, 16], ["SPEED", 0, -2], ["WILL", 0, 15]], "growth": {"MAX_HP": 18, "ATTACK": 23, "DEFENSE": 20, "MAGIC": 16, "RESISTANCE": 14, "SPEED": 62, "WILL": 14},
		"styles": ["KING", "PAWN"], "unlock": {}, "passives": ["auto_mend", "wide_grace", "sanctuary_step", "tend_bond"], "mastery": ["RESISTANCE", 1, 0]},
	"hexer": {"name": "Hexer", "color": "#be3246", "about": "Curses, poisons and punishes the afflicted.",
		"ranks": {"status": 1, "healing": -1}, "body": [["MAX_HP", 0, -8], ["ATTACK", 0, -8], ["DEFENSE", 0, -12], ["MAGIC", 0, 12], ["RESISTANCE", 0, 2], ["SPEED", 0, 10], ["WILL", 0, 8]], "growth": {"MAX_HP": 20, "ATTACK": 20, "DEFENSE": 22, "MAGIC": 15, "RESISTANCE": 18, "SPEED": 50, "WILL": 16},
		"styles": ["BISHOP", "KNIGHT"], "unlock": {}, "passives": ["spite", "lingering", "shadowstep", "cruel_mark"], "mastery": ["WILL", 1, 0]},
	"spellblade": {"name": "Spellblade", "color": "#4aa6c8", "about": "Steel and spell in one hand.",
		"ranks": {"physical": 1, "elemental": 1, "healing": -1, "status": -1}, "body": [["ATTACK", 0, 8], ["DEFENSE", 0, -5], ["MAGIC", 0, 8], ["RESISTANCE", 0, -5], ["SPEED", 0, 2], ["WILL", 0, -8]], "growth": {"MAX_HP": 18, "ATTACK": 15, "DEFENSE": 19, "MAGIC": 15, "RESISTANCE": 19, "SPEED": 58, "WILL": 20},
		"styles": ["QUEEN", "ROOK"], "unlock": {"knight": 3, "mage": 2},
		"passives": ["edge_ward", "arcane_edge", "blink", "twin_study"], "mastery": ["ATTACK", 1, 0]},
	"tactician": {"name": "Tactician", "color": "#c8a046", "about": "Wins with position: pincers hit harder.",
		"ranks": {"tactical": 1, "status": 1, "elemental": -1}, "body": [["MAX_HP", 0, -2], ["ATTACK", 0, 2], ["DEFENSE", 0, -5], ["MAGIC", 0, -5], ["SPEED", 0, 8], ["WILL", 0, 8], ["MOVE", 1, 0]], "growth": {"MAX_HP": 18, "ATTACK": 18, "DEFENSE": 19, "MAGIC": 20, "RESISTANCE": 18, "SPEED": 48, "WILL": 15},
		"styles": ["KNIGHT", "KING"], "unlock": {"scout": 3, "knight": 2},
		"passives": ["brace", "pincer_master", "command_step", "field_sense"], "mastery": ["SPEED", 1, 0]},
	"warden": {"name": "Warden of the Hollow", "color": "#463c5a", "about": "The dark chassis: Void and dread.",
		"ranks": {"void": 1, "status": 1, "healing": -1, "physical": -1}, "body": [["MAX_HP", 0, -6], ["ATTACK", 0, -10], ["DEFENSE", 0, -5], ["MAGIC", 0, 15], ["RESISTANCE", 0, -8], ["WILL", 0, 12]], "growth": {"MAX_HP": 19, "ATTACK": 21, "DEFENSE": 20, "MAGIC": 14, "RESISTANCE": 20, "SPEED": 60, "WILL": 15},
		"styles": ["BISHOP", "QUEEN"], "unlock": {"mage": 3, "hexer": 3},
		"passives": ["hollow_ward", "siphon", "gloam_step", "void_focus"], "mastery": ["MAGIC", 1, 0]},
	"pilgrim": {"name": "Pilgrim", "color": "#d2be8c", "about": "Walks far and will not fall.",
		"ranks": {"healing": 1, "tactical": 1, "void": -1}, "body": [["MAX_HP", 0, 12], ["ATTACK", 0, -10], ["DEFENSE", 0, 2], ["MAGIC", 0, -5], ["RESISTANCE", 0, 12], ["SPEED", 0, -4], ["WILL", 0, 2], ["MOVE", 1, 0]], "growth": {"MAX_HP": 14, "ATTACK": 21, "DEFENSE": 18, "MAGIC": 19, "RESISTANCE": 15, "SPEED": 60, "WILL": 17},
		"styles": ["KING", "PAWN"], "unlock": {"mender": 3, "squire": 5},
		"passives": ["last_prayer", "blessing", "pilgrims_road", "shelter"], "mastery": ["RESISTANCE", 1, 0]},
	"crown": {"name": "Crown", "color": "#e6be50", "about": "Alaric's own chassis: a king leads from the front.", "owner": "Alaric",
		"ranks": {"physical": 1, "tactical": 1, "void": -1}, "body": [["MAX_HP", 0, 8], ["ATTACK", 0, 6], ["DEFENSE", 0, 6], ["MAGIC", 0, -8], ["SPEED", 0, -2], ["WILL", 0, 10]], "growth": {"MAX_HP": 15, "ATTACK": 16, "DEFENSE": 16, "MAGIC": 20, "RESISTANCE": 18, "SPEED": 60, "WILL": 15},
		"styles": ["KING", "QUEEN"], "unlock": {},
		"passives": ["royal_guard", "command_aura", "march", "sovereign"], "mastery": ["WILL", 1, 0]},
	"brawler": {"name": "Brawler", "color": "#b4643c", "about": "Rex's own chassis: fists first.", "owner": "Rex",
		"ranks": {"physical": 1, "elemental": -1}, "body": [["MAX_HP", 0, 10], ["ATTACK", 0, 14], ["DEFENSE", 0, -2], ["MAGIC", 0, -18], ["RESISTANCE", 0, -8], ["SPEED", 0, 6], ["WILL", 0, -2]], "growth": {"MAX_HP": 15, "ATTACK": 14, "DEFENSE": 19, "MAGIC": 26, "RESISTANCE": 21, "SPEED": 52, "WILL": 19},
		"styles": ["KING", "ROOK"], "unlock": {},
		"passives": ["iron_chin", "fists_of_fury", "footwork", "haymaker"], "mastery": ["ATTACK", 1, 0]},
}

## passive id -> {name, slot, text, and the numbers ChassisField reads}.
##   out: +% damage dealt when `when` holds    in: % damage taken (negative = less) when `when` holds
##   aura_in: allies next to the wearer take this % less      aura_out: allies within 2 tiles deal this % more
##   mods: stat changes (movement)    hit: + hit chance    sp_less    heal_out    followup    counter    ward_once    low_heal
##   endure (once a battle: survive a knockout at 1 HP)    spite    backstep    linger    bond_plus    tend_double    siphon    no_push    rest_heal
const PASSIVES := {
	"steady": {"name": "Steady", "slot": "support", "text": "+5% hit chance.", "hit": 5},
	"second_wind": {"name": "Second Wind", "slot": "reaction", "text": "Once a battle, falling under 30% HP heals 20%.", "low_heal": [20, true]},
	"sure_step": {"name": "Sure Step", "slot": "movement", "text": "+1 Jump.", "mods": [["JUMP", 1, 0]]},
	"rally_cry": {"name": "Rally Cry", "slot": "support", "text": "+1 bond point whenever this character earns bond points.", "bond_plus": 1},
	"counter": {"name": "Counter", "slot": "reaction", "text": "Strikes back at a melee attacker for 75% of a basic attack.", "counter": 75},
	"shield_wall": {"name": "Shield Wall", "slot": "support", "text": "Allies next to you take 10% less damage.", "aura_in": 10},
	"heavy_step": {"name": "Heavy Step", "slot": "movement", "text": "Cannot be pushed back. +1 Jump.", "no_push": true, "mods": [["JUMP", 1, 0]]},
	"guard_break": {"name": "Guard Break", "slot": "support", "text": "+10% damage on attacks from behind.", "out": [10, "back"]},
	"backstep": {"name": "Backstep", "slot": "reaction", "text": "After a melee hit, steps one tile away from the attacker.", "backstep": true},
	"opportunist": {"name": "Opportunist", "slot": "support", "text": "+15% damage to foes under half HP.", "out": [15, "weak"]},
	"fleet": {"name": "Fleet", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"high_ground": {"name": "High Ground", "slot": "support", "text": "+10% damage attacking from higher ground.", "out": [10, "above"]},
	"mana_ward": {"name": "Mana Ward", "slot": "reaction", "text": "The first Elemental or Void hit each battle is halved.", "ward_once": 50},
	"quick_cast": {"name": "Quick Cast", "slot": "support", "text": "Skills cost 1 less SP (never below 1).", "sp_less": 1},
	"float": {"name": "Float", "slot": "movement", "text": "+2 Jump.", "mods": [["JUMP", 2, 0]]},
	"focus": {"name": "Focus", "slot": "support", "text": "+10% damage with Elemental skills.", "out": [10, "elemental"]},
	"auto_mend": {"name": "Auto-Mend", "slot": "reaction", "text": "Every hit that leaves you under 30% HP heals 8%.", "low_heal": [8, false]},
	"wide_grace": {"name": "Wide Grace", "slot": "support", "text": "Heals restore 20% more.", "heal_out": 20},
	"sanctuary_step": {"name": "Sanctuary Step", "slot": "movement", "text": "+1 Jump. Ending a turn next to an ally heals 5%.", "rest_heal": 5, "mods": [["JUMP", 1, 0]]},
	"tend_bond": {"name": "Tend Bond", "slot": "support", "text": "Healing or helping an ally earns double bond points.", "tend_double": true},
	"spite": {"name": "Spite", "slot": "reaction", "text": "A melee attacker has a 35% chance to be poisoned.", "spite": 35},
	"lingering": {"name": "Lingering", "slot": "support", "text": "Statuses you inflict last one turn longer.", "linger": 1},
	"shadowstep": {"name": "Shadowstep", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"cruel_mark": {"name": "Cruel Mark", "slot": "support", "text": "+15% damage to foes with a status.", "out": [15, "afflicted"]},
	"edge_ward": {"name": "Edge Ward", "slot": "reaction", "text": "Elemental hits deal 20% less to you.", "in": [-20, "elemental"]},
	"arcane_edge": {"name": "Arcane Edge", "slot": "support", "text": "+5% damage with Physical and Elemental skills.", "out": [5, "phys_elem"]},
	"blink": {"name": "Blink", "slot": "movement", "text": "+1 Move, +1 Jump.", "mods": [["MOVE", 1, 0], ["JUMP", 1, 0]]},
	"twin_study": {"name": "Twin Study", "slot": "support", "text": "Skills level 15% faster.", "mods": [["PROF_EFFICIENCY", 0, 15]]},
	"brace": {"name": "Brace", "slot": "reaction", "text": "Attacks from behind deal 15% less to you.", "in": [-15, "back"]},
	"pincer_master": {"name": "Pincer Master", "slot": "support", "text": "Your pincer follow-ups deal 75% instead of 50%.", "followup": 75},
	"command_step": {"name": "Command Step", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"field_sense": {"name": "Field Sense", "slot": "support", "text": "+10% damage when an ally stands next to the target.", "out": [10, "ally_near"]},
	"hollow_ward": {"name": "Hollow Ward", "slot": "reaction", "text": "Void hits deal half damage to you.", "in": [-50, "void"]},
	"siphon": {"name": "Siphon", "slot": "support", "text": "Void skills heal you for 20% of the damage dealt.", "siphon": 20},
	"gloam_step": {"name": "Gloam Step", "slot": "movement", "text": "+1 Jump.", "mods": [["JUMP", 1, 0]]},
	"void_focus": {"name": "Void Focus", "slot": "support", "text": "+10% damage with Void skills.", "out": [10, "void"]},
	"last_prayer": {"name": "Last Prayer", "slot": "reaction", "text": "Once a battle, a blow that would knock you out leaves 1 HP.", "endure": true},
	"blessing": {"name": "Blessing", "slot": "support", "text": "Heals restore 10% more.", "heal_out": 10},
	"pilgrims_road": {"name": "Pilgrim's Road", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"shelter": {"name": "Shelter", "slot": "support", "text": "Allies next to you take 10% less damage.", "aura_in": 10},
	"royal_guard": {"name": "Royal Guard", "slot": "reaction", "text": "Strikes back at a melee attacker for 75% of a basic attack.", "counter": 75},
	"command_aura": {"name": "Command Aura", "slot": "support", "text": "Allies within 2 tiles deal 5% more damage.", "aura_out": 5},
	"march": {"name": "March", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"sovereign": {"name": "Sovereign", "slot": "support", "text": "+5% hit chance and +5% damage.", "hit": 5, "out": [5, "all"]},
	"iron_chin": {"name": "Iron Chin", "slot": "reaction", "text": "Once a battle, a blow that would knock you out leaves 1 HP.", "endure": true},
	"fists_of_fury": {"name": "Fists of Fury", "slot": "support", "text": "+10% damage with Physical skills and attacks.", "out": [10, "physical"]},
	"footwork": {"name": "Footwork", "slot": "movement", "text": "+1 Move.", "mods": [["MOVE", 1, 0]]},
	"haymaker": {"name": "Haymaker", "slot": "support", "text": "+15% damage on attacks from behind.", "out": [15, "back"]},
}


static func ids() -> Array[String]:
	var out: Array[String] = []
	for k in LIST:
		out.append(k)
	return out


static func def(id: Variant) -> Dictionary:
	return LIST.get(String(id), {})


const EVEN_C := 18.0  ## the growth number of a stat a chassis neither favours nor neglects
const EVEN_SPEED_C := 60.0  ## Speed grows slowly for everyone (as in Final Fantasy Tactics, where it barely grows)


## The growth number for `stat` in the chassis `s` wears (the Squire's even numbers without one). Lower grows faster.
static func growth_c(s: ChassisState, stat: int) -> float:
	var k := String(StatModifier.Stat.keys()[stat])
	var g: Dictionary = def(s.id if s != null else &"squire").get("growth", {})
	return float(g.get(k, EVEN_SPEED_C if stat == StatModifier.Stat.SPEED else EVEN_C))


static func display_name(id: Variant) -> String:
	return String(def(id).get("name", String(id).capitalize()))


static func passive(pid: String) -> Dictionary:
	return PASSIVES.get(pid, {})


static func passive_name(pid: String) -> String:
	return String(passive(pid).get("name", pid))


## The chassis state of a character's stats, made (in the Squire) the first time it is asked for. Null for no stats.
static func state(stats: CharacterStats) -> ChassisState:
	if stats == null:
		return null
	if stats.chassis == null:
		stats.chassis = ChassisState.new()
	return stats.chassis


static func state_of(u: UnitData) -> ChassisState:
	return state(u.stats) if u != null else null


## The chassis level reached with `cp` points (0..5).
static func level_for(cp: int) -> int:
	var lv := 0
	for need in LEVEL_CP:
		if cp >= need:
			lv += 1
	return lv


static func level_of(s: ChassisState, id: Variant) -> int:
	return level_for(s.cp(StringName(String(id)))) if s != null else 0


## [CP into the current level, CP the level needs] for the next level of `id`; [0, 0] at mastery.
static func progress(s: ChassisState, id: Variant) -> Array:
	var cp := s.cp(StringName(String(id))) if s != null else 0
	var lv := level_for(cp)
	if lv >= MAX_LEVEL:
		return [0, 0]
	var from: int = 0 if lv == 0 else LEVEL_CP[lv - 1]
	return [cp - from, LEVEL_CP[lv] - from]


## Every passive the character has learned in any chassis (levels 1..4 teach them; level 5 is the mastery stat).
static func learned(s: ChassisState) -> Array[String]:
	var out: Array[String] = []
	if s == null:
		return out
	for id in LIST:
		var lv := level_of(s, id)
		var ps: Array = LIST[id].passives
		for i in mini(lv, ps.size()):
			out.append(String(ps[i]))
	return out


static func mastered(s: ChassisState) -> Array[String]:
	var out: Array[String] = []
	if s != null:
		for id in LIST:
			if level_of(s, id) >= MAX_LEVEL:
				out.append(id)
	return out


## Whether this character may wear `id`: not someone else's story chassis, and its unlock levels reached.
static func is_open(stats: CharacterStats, id: Variant) -> bool:
	var d := def(id)
	if d.is_empty():
		return false
	if d.has("owner") and (stats == null or stats.display_name != String(d.owner)):
		return false
	var s := stats.chassis if stats != null else null
	for need in d.unlock:
		if level_of(s, need) < int(d.unlock[need]):
			return false
	return true


## The chassis listed for this character: every general one, and their own story chassis (none of anyone else's).
static func shown_for(stats: CharacterStats) -> Array[String]:
	var out: Array[String] = []
	for id in LIST:
		var d: Dictionary = LIST[id]
		if d.has("owner") and (stats == null or stats.display_name != String(d.owner)):
			continue
		out.append(id)
	return out


## What still locks `id`, as words ("Knight 3, Mage 2"); "" when it is open.
static func lock_text(stats: CharacterStats, id: Variant) -> String:
	var d := def(id)
	var s := stats.chassis if stats != null else null
	var parts: Array[String] = []
	for need in d.get("unlock", {}):
		parts.append("%s %d%s" % [display_name(need), int(d.unlock[need]), "" if level_of(s, need) < int(d.unlock[need]) else " (done)"])
	return ", ".join(parts) if not is_open(stats, id) else ""


## Changes the chassis worn. Refused (false) when it is not open. Equipped passives stay (they are the character's for good).
static func wear(stats: CharacterStats, id: Variant) -> bool:
	if not is_open(stats, id):
		return false
	state(stats).id = StringName(String(id))
	state(stats).emit_changed()
	return true


## Puts a learned passive in its slot ("" empties `slot`). Refused when it is not learned or belongs to another slot.
static func equip(stats: CharacterStats, slot: String, pid: String) -> bool:
	var s := state(stats)
	if s == null or not SLOTS.has(slot):
		return false
	if pid != "" and (not learned(s).has(pid) or String(passive(pid).get("slot", "")) != slot):
		return false
	s.equipped[slot] = pid
	s.emit_changed()
	return true


## The passives in effect: the equipped ones that are still learned.
static func active(s: ChassisState) -> Array[String]:
	var out: Array[String] = []
	if s == null:
		return out
	var have := learned(s)
	for slot in SLOTS:
		var pid := String(s.equipped.get(slot, ""))
		if pid != "" and have.has(pid):
			out.append(pid)
	return out


static func has_passive(stats: CharacterStats, key: String) -> bool:
	return not passives_with(stats, key).is_empty()


## The active passives of `stats` that carry `key` (a field of PASSIVES).
static func passives_with(stats: CharacterStats, key: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if stats == null or stats.chassis == null:
		return out
	for pid in active(stats.chassis):
		var p := passive(pid)
		if p.has(key):
			out.append(p)
	return out


## The rank shift (+1 better, -1 worse) the chassis worn gives `category`.
static func rank_shift(s: ChassisState, category: Proficiency.Category) -> int:
	if s == null:
		return 0
	return int(def(s.id).get("ranks", {}).get(String(Proficiency.id(category)), 0))


## Every stat change the chassis brings now: the worn chassis's body, the movement and support passives' stats, and every mastery.
static func modifiers(s: ChassisState) -> Array[StatModifier]:
	var out: Array[StatModifier] = []
	if s == null:
		return out
	for b in def(s.id).get("body", []):
		out.append(_mod(b))
	for pid in active(s):
		for m in passive(pid).get("mods", []):
			out.append(_mod(m))
	for id in mastered(s):
		out.append(_mod(LIST[id].mastery))
	return out


static func _mod(a: Array) -> StatModifier:
	return StatModifier.make(StatModifier.Stat[String(a[0])], int(a[1]), int(a[2]))


## Whether `geometry` is one the worn chassis prefers.
static func prefers(s: ChassisState, geometry: TacticalMath.Geometry) -> bool:
	return s != null and def(s.id).get("styles", []).has(TacticalMath.Geometry.keys()[geometry])


## The proficiencies the worn chassis raises (an action in one of them earns MATCH_CP).
static func raised(s: ChassisState) -> Array[String]:
	var out: Array[String] = []
	if s != null:
		var r: Dictionary = def(s.id).get("ranks", {})
		for k in r:
			if int(r[k]) > 0:
				out.append(String(k))
	return out


## Adds `n` CP to the chassis worn. Returns the passives (and "mastery:<id>") newly learned, for the results screen.
static func earn(stats: CharacterStats, n: int) -> Array[String]:
	var s := state(stats)
	var out: Array[String] = []
	if s == null or n <= 0:
		return out
	var before := level_of(s, s.id)
	s.add_cp(s.id, n)
	var after := level_of(s, s.id)
	var ps: Array = def(s.id).get("passives", [])
	for lv in range(before + 1, after + 1):
		if lv <= ps.size():
			out.append(String(ps[lv - 1]))
		elif lv == MAX_LEVEL:
			out.append("mastery:" + String(s.id))
	return out
