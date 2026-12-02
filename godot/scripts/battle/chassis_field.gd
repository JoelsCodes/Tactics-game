class_name ChassisField
extends RefCounted
## The chassis system in one battle (Chassis): the passives' effects and the chassis points (CP) the party earns. Made by the stage after
## BattleController.setup (like Bonds); it sets `battle.chassis` and listens to the battle. Enemies have no chassis, so nothing here touches them
## except as the ones struck.
##   damage    support passives that add damage (out, aura_out, a preferred style) and reactions that cut it (in, aura_in): BattleController.preview
##   hit       + hit chance (hit_bonus)            SP     sp_less (BattleController._sp_spent)
##   before    once-a-battle wards and Last Prayer, right before a blow lands (before_apply)
##   after     heals under 30%, Backstep, Spite, Siphon (after_hits); Counter goes through BattleController._counters
##   turn end  Sanctuary Step heals beside an ally
##   CP        every action earns CP for the actor's chassis; allies on the field take SPILL_PERCENT. Written into the characters at once
##             (the battle's save keeps them), and what was learned is listed in `learned` for the results screen.

var battle: BattleController
var used := {}  ## "<passive>|<instance id>" -> true: the once-a-battle ones that went off
var earned := {}  ## UnitData -> CP earned this battle
var learned: Array = []  ## [{name, passive (display name or "Mastery: <chassis>")}] in the order they came


func _init(b: BattleController) -> void:
	battle = b
	b.chassis = self
	b.action_performed.connect(_on_action)
	b.turn_ended.connect(_on_turn_ended)


static func stats_of(bu: BattleUnit) -> CharacterStats:
	return bu.data.stats if bu != null and bu.data != null else null


static func has(bu: BattleUnit, key: String) -> bool:
	return Chassis.has_passive(stats_of(bu), key)


static func with_key(bu: BattleUnit, key: String) -> Array[Dictionary]:
	return Chassis.passives_with(stats_of(bu), key)


func _allies(bu: BattleUnit) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	for u in battle.all_units():
		if u != bu and u.team == bu.team and not u.is_down() and u.on_field:
			out.append(u)
	return out


static func _dist(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func _holds(when: String, bu: BattleUnit, target: BattleUnit, action: BattleAction) -> bool:
	var cat := action.category() if action != null else Proficiency.Category.PHYSICAL
	match when:
		"all": return true
		"physical": return cat == Proficiency.Category.PHYSICAL
		"elemental": return cat == Proficiency.Category.ELEMENTAL
		"void": return cat == Proficiency.Category.VOID
		"phys_elem": return cat == Proficiency.Category.PHYSICAL or cat == Proficiency.Category.ELEMENTAL
		"back": return BattleController.angle_of(bu, target) == BattleController.Angle.BACK
		"above": return battle.grid.height(bu.cell) - battle.grid.height(target.cell) >= 1.0
		"weak": return target.hp * 2 < target.max_hp()
		"afflicted": return not target.statuses.is_empty()
		"ally_near": return _allies(bu).any(func(a): return _dist(a.cell, target.cell) == 1)
	return false


## The % change to damage `bu` deals `target` with `action` (0 = none), and the passives that made it, for the forecast.
func damage_percent(bu: BattleUnit, target: BattleUnit, action: BattleAction) -> Array:
	var pct := 0
	var why: Array[String] = []
	for p in with_key(bu, "out"):
		if _holds(String(p.out[1]), bu, target, action):
			pct += int(p.out[0])
			why.append(String(p.name))
	var st := bu.style()
	if st != null and stats_of(bu) != null and Chassis.prefers(stats_of(bu).chassis, st.geometry) and action != null \
			and action.category() == Proficiency.Category.PHYSICAL:
		pct += Chassis.STYLE_PERCENT
		why.append("%s style" % Chassis.display_name(stats_of(bu).chassis.id))
	for a in _allies(bu):
		if _dist(a.cell, bu.cell) <= 2:
			for p in with_key(a, "aura_out"):
				pct += int(p.aura_out)
				why.append(String(p.name))
	for p in with_key(target, "in"):
		if _holds(String(p["in"][1]), bu, target, action):
			pct += int(p["in"][0])
			why.append(String(p.name))
	for a in _allies(target):
		if _dist(a.cell, target.cell) == 1:
			for p in with_key(a, "aura_in"):
				pct -= int(p.aura_in)
				why.append(String(p.name))
	return [pct, why]


## `amount` of damage with the passives' change (never below 1 when it was above 0).
func adjust_damage(bu: BattleUnit, target: BattleUnit, action: BattleAction, amount: int) -> int:
	if amount <= 0 or bu == null or target == null:
		return amount
	var pct: int = damage_percent(bu, target, action)[0]
	return amount if pct == 0 else maxi(1, amount * (100 + pct) / 100)


func adjust_heal(bu: BattleUnit, amount: int) -> int:
	var pct := 0
	for p in with_key(bu, "heal_out"):
		pct += int(p.heal_out)
	return amount if pct == 0 or amount <= 0 else amount * (100 + pct) / 100


static func hit_bonus(bu: BattleUnit) -> float:
	var n := 0.0
	for p in with_key(bu, "hit"):
		n += float(p.hit)
	return n


static func sp_less(bu: BattleUnit, cost: int) -> int:
	if cost <= 1:
		return cost
	var less := 0
	for p in with_key(bu, "sp_less"):
		less += int(p.sp_less)
	return maxi(1, cost - less)


static func linger(bu: BattleUnit) -> int:
	var n := 0
	for p in with_key(bu, "linger"):
		n += int(p.linger)
	return n


static func followup_percent(bu: BattleUnit, base: int) -> int:
	var best := base
	for p in with_key(bu, "followup"):
		best = maxi(best, int(p.followup))
	return best


static func counter_percent(bu: BattleUnit) -> int:
	var best := 0
	for p in with_key(bu, "counter"):
		best = maxi(best, int(p.counter))
	return best


static func pushable(bu: BattleUnit) -> bool:
	return not has(bu, "no_push")


func _once(pid: String, bu: BattleUnit) -> bool:
	var k := "%s|%d" % [pid, bu.get_instance_id()]
	if used.has(k):
		return false
	used[k] = true
	return true


## Right before the blows land (perform): Mana Ward halves the first Elemental or Void hit a battle; Last Prayer / Iron Chin keep 1 HP once.
func before_apply(bu: BattleUnit, action: BattleAction, r: ActionResult) -> void:
	var cat := action.category() if action != null else Proficiency.Category.PHYSICAL
	for h in r.hits:
		var t := h.target
		if h.missed or h.heal or h.amount <= 0 or t == null or t.team == bu.team:
			continue
		if cat == Proficiency.Category.ELEMENTAL or cat == Proficiency.Category.VOID:
			for p in with_key(t, "ward_once"):
				if _once(String(p.name), t):
					h.amount = maxi(1, h.amount * (100 - int(p.ward_once)) / 100)
					h.knocked_out = h.amount >= t.hp
					h.notes.append(String(p.name))
		if h.amount >= t.hp:
			for p in with_key(t, "endure"):
				if _once(String(p.name), t):
					h.amount = maxi(0, t.hp - 1)
					h.knocked_out = false
					h.notes.append(String(p.name))
					break


## After the blows landed: heals under 30% HP, Backstep, Spite and Siphon.
func after_hits(bu: BattleUnit, action: BattleAction, r: ActionResult) -> void:
	var cat := action.category() if action != null else Proficiency.Category.PHYSICAL
	var melee := action != null and action.item == null
	for h in r.hits:
		var t := h.target
		if h.missed or h.heal or h.amount <= 0 or t == null or t.team == bu.team or t.is_down():
			continue
		for p in with_key(t, "low_heal"):
			if t.hp * 10 < t.max_hp() * 3 and (not bool(p.low_heal[1]) or _once(String(p.name), t)):
				var heal := mini(maxi(1, t.max_hp() * int(p.low_heal[0]) / 100), t.max_hp() - t.hp)
				t.hp += heal
				h.notes.append("%s +%d" % [p.name, heal])
		var near := _dist(bu.cell, t.cell) == 1 and melee
		if near:
			for p in with_key(t, "spite"):
				if battle.rng.randf() * 100.0 < float(p.spite) and not bu.is_down():
					bu.add_status(BattleUnit.POISON, 3)
					h.notes.append("%s: poisoned the attacker" % p.name)
			if has(t, "backstep"):
				var off := t.cell - bu.cell
				var dest := t.cell + off
				if battle.grid.can_stand(dest) and battle.grid.step_cost(t.cell, dest, t.stat(StatModifier.Stat.JUMP)) >= 0:
					var from := t.cell
					battle.grid.move_occupant(t, dest)
					t.cell = dest
					r.pushed.append({"unit": t, "from": from, "to": dest})
					h.notes.append("Backstep")
	if cat == Proficiency.Category.VOID:
		var dealt := 0
		for h in r.hits:
			if not h.missed and not h.heal and h.target != null and h.target.team != bu.team:
				dealt += h.amount
		for p in with_key(bu, "siphon"):
			var heal := mini(dealt * int(p.siphon) / 100, bu.max_hp() - bu.hp)
			if heal > 0 and not bu.is_down():
				bu.hp += heal


func _on_turn_ended(bu: BattleUnit) -> void:
	if bu.is_down():
		return
	for p in with_key(bu, "rest_heal"):
		if _allies(bu).any(func(a): return _dist(a.cell, bu.cell) == 1):
			bu.hp += mini(maxi(1, bu.max_hp() * int(p.rest_heal) / 100), bu.max_hp() - bu.hp)


## CP: ACTION_CP for acting, MATCH_CP when the skill's proficiency is one the chassis raises, KO_CP per foe knocked out; SPILL_PERCENT to allies.
func _on_action(r: ActionResult) -> void:
	var bu := battle.current
	if bu == null or r == null or not r.ok or bu.data == null or not bu.data.is_human() or bu.data.stats == null:
		return
	var s := Chassis.state(bu.data.stats)
	var n := Chassis.ACTION_CP
	if r.action != null and r.action.skill != null and Chassis.raised(s).has(String(Proficiency.id(r.action.category()))):
		n += Chassis.MATCH_CP
	for h in r.hits:
		if h.knocked_out and h.target != null and h.target.team != bu.team:
			n += Chassis.KO_CP
	give(bu.data, n)
	var spill := maxi(1, n * Chassis.SPILL_PERCENT / 100)
	for a in _allies(bu):
		if a.data != null and a.data.is_human():
			give(a.data, spill)


## Gives `n` CP to `u`'s worn chassis and notes what it learned.
func give(u: UnitData, n: int) -> void:
	earned[u] = int(earned.get(u, 0)) + n
	for pid in Chassis.earn(u.stats, n):
		var what := ("Mastery: " + Chassis.display_name(pid.substr(8))) if pid.begins_with("mastery:") else Chassis.passive_name(pid)
		learned.append({"name": u.display_name, "passive": what})
