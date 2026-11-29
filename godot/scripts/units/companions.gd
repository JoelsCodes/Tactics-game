class_name Companions
extends RefCounted
## Building party members.

static func make(name: String, id: StringName, n: Dictionary, weapon: String, relics: Array) -> CoCaptainData:
	var v := CoCaptainData.new()
	v.display_name = name
	v.id = id
	v.stats = CharacterStats.new()
	v.stats.display_name = name
	v.stats.base_max_hp = int(n.hp)
	v.stats.attack = int(n.atk)
	v.stats.defense = int(n.def)
	v.stats.magic = int(n.mag)
	v.stats.resistance = int(n.res)
	v.stats.speed = int(n.spd)
	v.stats.will = int(n.will)
	v.stats.move = int(n.move)
	v.stats.jump = int(n.jump)
	var w := WeaponItem.new()
	w.display_name = weapon
	v.loadout = EquipmentLoadout.make(w, WeaponStyle.new())
	var slots: Array[RelicItem] = []
	for r in relics:
		var relic := RelicItem.new()
		relic.display_name = r[0]
		relic.skill = SkillLibrary.find(r[1])
		slots.append(relic)
	v.loadout.relic_slot_1 = slots[0]
	v.loadout.relic_slot_2 = slots[1]
	return v


## A companion joining the party starts one level below Alaric (owner, Nov 2026), grown there through the real experience curve (its stats rise as if it had
## levelled up). Returns the companion.
static func join_at_level(v: CoCaptainData, g: SaveGame) -> CoCaptainData:
	var target := maxi(1, g.roster.king.stats.level - 1)
	if v.stats.level < target:
		v.stats.add_exp(maxi(0, ExperienceCurve.total_to_reach(target) - v.stats.total_exp), v.loadout)
	return v
