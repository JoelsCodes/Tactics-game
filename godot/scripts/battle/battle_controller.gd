class_name BattleController
extends Node
## The tactical combat loop. Ties the grid, the player's DeploymentManager, the enemies and the
## TurnManager together. No drawing or input: a battle scene calls these and shows the results.
##
## A turn:
##   next_turn()                       -> the unit whose turn it is (relic drains apply now)
##   move_range(u) / move(u, cell)     -> walk once (Move and the JUMP stat, through allies, not foes)
##   actions(u) / highlights(u, a)     -> what it can do, and the tiles it can aim at
##   preview(u, a, aim) / perform(...) -> one action: spends SP, resolves the hits in the footprint
##   end_turn()                        -> CT cost
##
## SP works like MP: skills spend their fixed cost from a pool of 15-30 that does not refill during
## battle. A unit without enough SP cannot cast. Weapon styles and stances are fixed before battle (in
## the loadout menus); there is no way to change them during one, and they never change SP costs.
##
## Win when every enemy is down; lose when every player unit on the field is down.

signal battle_started
signal turn_started(unit: BattleUnit)
signal unit_moved(unit: BattleUnit, path: Array[Vector2i])
signal move_undone(unit: BattleUnit, from: Vector2i)
signal unit_faced(unit: BattleUnit)  ## a unit was turned after its move (face)
signal action_performed(result: ActionResult)
signal unit_knocked_out(unit: BattleUnit)
## A sword fell where an enemy went down: it carries that enemy's weapon style and stance (see `swords`).
signal sword_dropped(cell: Vector2i, geometry: int, stance: int)
## A player-side unit ended its turn on a sword: it rises and is gone, and that unit gets its style and stance. `is_new`: new to that unit.
signal sword_collected(unit: BattleUnit, cell: Vector2i, geometry: int, stance: int, is_new: bool)
signal turn_ended(unit: BattleUnit)
## An enemy was defeated and the party got a relic with a random skill (RelicDrop): it is in `summary.relics_secured` and reaches the inventory when the battle is finished.
signal relic_dropped(relic: RelicItem, from: BattleUnit)
## A party unit ended its turn on a hidden find (`treasures`): the item went into the bag.
signal treasure_found(unit: BattleUnit, cell: Vector2i, item: ConsumableItem)
## A unit mastered the skill an equipped relic carried: the relic broke (it is gone from the slot); the skill is the unit's for good.
signal relic_broken(unit: BattleUnit, relic: RelicItem)
## A unit in `fleeing` was brought to its percent of HP: it is gone from the field (hp 0, `fled`), alive. The stage plays its exit.
signal unit_fled(unit: BattleUnit)
signal battle_ended(outcome: Outcome)
signal telegraph_set(user: BattleUnit, tiles: Array)  ## a telegraphed attack was aimed: its tiles are marked until it lands
signal telegraph_landed(user: BattleUnit, tiles: Array)
## A charging unit was struck from behind: every mark it had down is gone (owner's brief, Nov 30 2026: movement that pays; see _break_charges).
signal charge_broken(user: BattleUnit)

enum Outcome { ONGOING, WON, LOST }

## Height levels a unit can reach above or below itself with an action.
const VERTICAL_REACH := 3

## Accuracy (owner, Nov 2026: "most attacks should hit; facing matters; no hit under 75%"). A damaging hit lands with
##   hit % = 90 (the base, 1 - MISS_CHANCE)
##           + where the attacker stands against the target's facing: FRONT_HIT -5 (the target sees it coming), side 0, BACK_HIT +10
##           + height: only when 2 or more levels apart: HEIGHT_HIT 5 per level above the target (up to +10), minus 5 per level below (down to -10)
##           + speed: (attacker Speed - target Speed) / 4, between -5 and +5
##           + a marked target hit by a physical skill +10
##           - a blinded attacker: MILD_BLIND_HIT 15 less, BLIND_HIT 30 less
##   kept between MIN_HIT 75 and 100 (a blinded attacker's floor is BLIND_FLOOR 50, or the status would mean nothing). Heals never miss. Rolled in perform;
##   a miss takes no damage or heal and applies no push, slow or other effect to that target. A Surge never misses.
##   `miss_chance` 0 (the checks that need every hit) always hits, 1.0 never does.
enum Angle { FRONT, SIDE, BACK }
const MISS_CHANCE := 0.10
const MIN_HIT := 75
const FRONT_HIT := -5
const BACK_HIT := 10
const HEIGHT_HIT := 5
const HEIGHT_MIN := 2.0  ## levels of difference before height changes the hit chance (and the forecast says so)
const MILD_BLIND_HIT := 15
const BLIND_HIT := 30
const BLIND_FLOOR := 50
const MARK_HIT := 10
## Terrain negative: a unit that ends its turn standing in water (shallow water) loses this many Move points on its next turn only.
const WADING_SLOW := 1
const HOP_CLIMB := 3  ## levels a Hop (the skill) can climb up; a unit walking without it climbs 1 (drops are free)
var miss_chance := MISS_CHANCE  ## per controller: the battle uses the rule; tests that need every hit set 0

## Critical hits (owner, Nov 2026). The shape is the one most tactics games use: Fire Emblem's "crit rate = base + Skill / 2 - the foe's Luck",
## with Final Fantasy Tactics' modest 1.5x damage (FE's 3x would end a fight here, where a blow already takes a quarter of a pool).
## Bent to our stats: Will stands in for Skill and Luck (composure and precision), and Speed counts a quarter (a quicker unit finds the opening).
##   crit % = CRIT_BASE + (user Will - target Will) / 2 + (user Speed - target Speed) / 4 + the skill's own "crit" bonus, kept between 0 and CRIT_MAX.
## Only damage can crit (never a heal, a status or a follow-up); a crit is 1.5x and still goes through guard, ward and the Pity cap.
const CRIT_BASE := 5.0
const CRIT_MAX := 50.0
const CRIT_PERCENT := 150  ## damage of a critical hit, in percent
var crit_scale := 1.0  ## multiplies every crit chance: 0 turns critical hits off (tests that read exact damage), 1 is the rule
var crit_rng := RandomNumberGenerator.new()  ## its own generator, so crits never shift the other rolls

## Pincer follow-up (owner, Nov 2026): when a unit hits a target and an ally of the same side stands on the exact opposite side of that
## target (the two surround it), that ally follows up with a basic attack for FOLLOWUP_PERCENT of its normal damage. Enemies do it too.
const FOLLOWUP_PERCENT := 50

var grid: TacticalGrid
var deployment: DeploymentManager
var turns := TurnManager.new()
var enemies: Array[BattleUnit] = []
var current: BattleUnit
var moved := false
var acted := false
var walked := 0  ## move points the walk this turn has used
var _undo := {}  ## where the turn's walk began (cell, facing, walked, walk_budget), for `undo_move`
var walk_budget := -1  ## move points left for a walk that Quick Jab reopened; -1 = the full MOVE stat
var started := false
var rng := RandomNumberGenerator.new()  ## skill level rolls; seed it for repeatable results
var summary := BattleSummary.new()  ## filled in as the battle runs; completed by finish()
## Surge (the Momentum payoff, see Momentum): the unit whose next damaging action cannot miss and is critical on every target. The stage arms it
## when the player spends a full Momentum gauge; the first action that deals damage uses it up (ActionResult.surged), and it never outlasts the turn.
var surge_unit: BattleUnit
## The party's items for this battle (ITEMS; BattleStage sets it from the roster's bag), shared by every unit on the party's side. null: no items.
var bag: ItemBag
## Hidden finds (after FFT's Move-Find Item; Nov 2026): cell -> item id. A party unit that ends its turn on one finds the item (into the bag). The stage
## hides a couple on the Proving Grounds (`hide_treasures`) and marks them with a faint glint.
var treasures := {}
var outcome := Outcome.ONGOING
## Real-time turns (RealtimeRules; the stage turns it on): facing is read from a unit's tracked `look`, strong spells are charged on a timer,
## and units react (Counter). Off: every rule is exactly the classic one.
var realtime := false
var bonds: Bonds  ## the party's bonds for this battle (set by Bonds.new): a bonded ally beside the attacker adds to its damage
var chassis: ChassisField  ## the chassis passives and points for this battle (set by ChassisField.new); null = no chassis rules
## The unit that dodged the next performed blow in a real-time Clash (RealtimeBurst.clash): its hit misses. The stage sets it around one `perform`.
var force_miss: BattleUnit
## The unit whose Counter reaction does not fire on the next performed blow (a Clash already decided that exchange).
var no_counter: BattleUnit


## `dm` is the player's DeploymentManager; one is created (as a child) if none is given.
func setup(board: TacticalGrid, dm: DeploymentManager = null) -> void:
	grid = board
	deployment = dm
	if deployment == null:
		deployment = DeploymentManager.new()
		add_child(deployment)
	deployment.setup(grid)
	deployment.unit_deployed.connect(_on_deployed)
	unit_knocked_out.connect(_on_knocked_out)


## Places an enemy (team 1 unless given). Enemies join the turn order at once if the battle started.
## Swords lying on the field: cell -> {"geometry", "stance"} of the enemy that fell there. Left-over ones are lost at the end.
var swords := {}
## BattleUnit -> percent of max HP: such a unit is never knocked out; at or below the percent it flees (see _flee).
var fleeing := {}
var telegraphs: Array = []  ## charged attacks waiting for their caster's next turn: {user, action, aim, tiles, time (seconds left in a real-time battle, INF otherwise)}
var _landing := false
var _land_from := TacticalGrid.NO_CELL  ## while a charge lands: where its caster stood when it began (line skills fire from there)
var _land_tiles: Array = []  ## while a charge lands: the tiles it marked when it was cast (it lands on exactly those)
## Skills every unit has in this battle on top of its own (BattleSetup.test_skills: the real-time test duel's line skills).
var extra_skills: Array[SkillData] = []
var enemy_extra_skills: Array[SkillData] = []  ## the same for the enemies alone (the test duel's square spell)
var ally_extra_skills: Array[SkillData] = []  ## and for the party alone (the test duel's Elemental Footsteps)

## Burning tiles (Elemental Footsteps): cell -> {team, owner: BattleUnit, turns: the owner's turns still to start before it dies}.
signal fires_changed
const FIRE_BURN_PERCENT := 10  ## of max HP, to a unit of another side that ends its turn in the flames (only a shove puts it there)
var fires := {}
var _trail: BattleUnit = null  ## who is leaving fire behind its heels, for the rest of this turn
var _trail_turns := 0
var drop_chapter := 1  ## the chapter whose skill ranks the dropped relics carry (the stage sets it from the map)
var drop_rng := RandomNumberGenerator.new()
var _dropped := {}  ## enemies that already left a relic


func add_enemy(unit: EnemyData, cell: Vector2i, team := 1) -> BattleUnit:
	if not grid.can_stand(cell):
		return null
	if unit.stats != null and unit is EnemyData:
		unit.stats.grows = false  # enemy stats are written for their level (CharacterStats.GROWTH)
	var bu := BattleUnit.new(unit, team)
	grid.place(bu, cell, team)
	bu.cell = cell
	bu.on_field = true
	enemies.append(bu)
	if started:
		turns.add(bu)
	return bu


## Starts the battle: needs the King deployed. Everyone on the field joins the turn order.
func start() -> bool:
	if started or not deployment.ready_to_start():
		return false
	started = true
	for bu in deployment.field_units():
		turns.add(bu)
	for bu in enemies:
		turns.add(bu)
	for bu in all_units():  # the facing a unit is placed with (toward its nearest foe); after that only its own steps turn it
		face_nearest_foe(bu)
	battle_started.emit()
	return true


func all_units() -> Array[BattleUnit]:
	var out := deployment.field_units()
	out.append_array(enemies)
	return out


# ---------- turns ----------

## Advances to the next unit's turn. Relic drains (SP and HP per turn) apply now; an HP drain never
## knocks a unit out. Returns null when the battle is over or nobody can act.
func next_turn() -> BattleUnit:
	if not started or outcome != Outcome.ONGOING:
		return null
	current = turns.next()
	moved = false
	acted = false
	walked = 0
	walk_budget = -1
	_undo = {}
	_trail = null
	if current == null:
		return null
	_age_fires(current)
	summary.turns += 1
	summary.line(current).turns += 1
	current.guarding = false  # a Defend lasts until the unit's own next turn
	for k in current.cooldowns.keys():  # an art rests one more of its user's turns
		current.cooldowns[k] = int(current.cooldowns[k]) - 1
		if int(current.cooldowns[k]) <= 0:
			current.cooldowns.erase(k)
	var l := current.data.loadout
	if l:
		current.sp = maxi(0, current.sp - l.sp_drain_per_turn())
		current.hp = maxi(1, current.hp - l.hp_drain_per_turn())
	turn_started.emit(current)
	return current


## Ends the current turn: pays CT for what it did.
func end_turn() -> void:
	if current == null:
		return
	var bu := current
	surge_unit = null  # a Surge never outlasts the turn (the stage gives the Momentum back when it went unused)
	turns.end_turn(bu, moved, acted)
	bu.slow = 0  ## a slowing lasts one of its turns
	_collect_sword_at(bu)  ## ending the turn on a sword takes it
	_find_treasure(bu)  ## and on a hidden find, its item
	SupportRules.poison_tick(bu)  ## poison takes its share at the end of the poisoned unit's turn
	SkillFx.tick(bu)  ## burn and regen
	TerrainRules.end_turn(bu, grid)  ## the ground: water, sand and snow slow the next turn (WADING_SLOW), embers burn
	_trail = null  ## the footsteps cool with the turn
	_burn_in_fire(bu)
	var doomed := bu.has_status(BattleUnit.DOOM) and int(bu.statuses[BattleUnit.DOOM]) <= 1
	bu.tick_statuses()
	if doomed and not bu.is_down():  # the countdown ran out
		bu.hp = 0
		bu.tick_notes.append("Doom!")
		unit_knocked_out.emit(bu)
		_check_outcome()
	current = null
	turn_ended.emit(bu)


## Turns `bu` to face its nearest living foe (an orthogonal board direction). Kept as it is when none is left.
func face_nearest_foe(bu: BattleUnit) -> void:
	var best := nearest_foe(bu)
	if best != null:
		bu.facing = dir_toward(bu.cell, best.cell)


## The nearest standing unit of the other side (by steps, ties to the first found), or null.
func nearest_foe(bu: BattleUnit) -> BattleUnit:
	var best: BattleUnit = null
	var best_d := 1 << 30
	for f in all_units():
		if f.team == bu.team or f.is_down() or not f.on_field:
			continue
		var d := absi(f.cell.x - bu.cell.x) + absi(f.cell.y - bu.cell.y)
		if d < best_d:
			best_d = d
			best = f
	return best


## A unit that is asleep or stunned loses its turn: it ends at once (the turn costs what waiting costs). Returns whether it did.
func skip_if_helpless(bu: BattleUnit) -> bool:
	if bu == null or bu != current or not bu.loses_turn():
		return false
	end_turn()
	return true


## Defend: the unit guards (half damage, DamageFormula.GUARD_PERCENT) until its next turn, and its
## turn ends. Counts as its action for the turn order. Not after acting.
func defend(bu: BattleUnit) -> bool:
	if not is_turn_of(bu) or acted or bu.is_down():
		return false
	bu.guarding = true
	acted = true
	end_turn()
	return true


func is_turn_of(bu: BattleUnit) -> bool:
	return bu != null and bu == current


# ---------- moving ----------

func move_range(bu: BattleUnit) -> MovementRange:
	return grid.reachable(bu.cell, move_budget(bu), bu.stat(StatModifier.Stat.JUMP), bu.team)


## Every cell one unit could hit next turn: each tile it can walk to, plus that tile's basic-attack footprint.
func threat_cells_of(e: BattleUnit) -> Array[Vector2i]:
	var seen := {}
	var from := grid.reachable(e.cell, move_budget(e), e.stat(StatModifier.Stat.JUMP), e.team).cells()
	if not from.has(e.cell):
		from.append(e.cell)
	for c in from:
		for t in StyleResolver.targetable(grid, c, geometry_of(e), e.stance(), e.facing):
			seen[t] = true
	var out: Array[Vector2i] = []
	for k in seen:
		out.append(k)
	return out


## Every cell some living enemy could hit next turn: each tile it can walk to, plus that tile's basic-attack footprint (its current
## facing and stance; a skill or a turn on the way can reach a little further). Read only: the player's threat overlay.
func threat_cells() -> Array[Vector2i]:
	var seen := {}
	for e in enemies:
		if e.is_down():
			continue
		var from := grid.reachable(e.cell, move_budget(e), e.stat(StatModifier.Stat.JUMP), e.team).cells()
		if not from.has(e.cell):
			from.append(e.cell)
		for c in from:
			for t in StyleResolver.targetable(grid, c, geometry_of(e), e.stance(), e.facing):
				seen[t] = true
	var out: Array[Vector2i] = []
	for k in seen:
		out.append(k)
	return out


## A whole turn's walk: the MOVE stat, or in a real-time battle all the tiles the clock allows.
func full_walk(bu: BattleUnit) -> int:
	return RealtimeRules.run_tiles(bu) if realtime else bu.stat(StatModifier.Stat.MOVE)


## The move points a walk may use now: the full walk, or what a reopened walk has left.
func move_budget(bu: BattleUnit) -> int:
	if bu.has_status(BattleUnit.ROOT) or is_charging(bu):
		return 0
	var base := walk_budget if walk_budget >= 0 else full_walk(bu)
	return maxi(0, base - bu.slow)


## Walks the current unit to `cell` (once per turn; a skill with allows_move_after reopens it after the action,
## with the move points the walk left). Returns false if not allowed.
func move(bu: BattleUnit, cell: Vector2i) -> bool:
	if not is_turn_of(bu) or moved or cell == bu.cell or is_charging(bu):
		return false
	var r := move_range(bu)
	if not r.can_reach(cell):
		return false
	var path := r.path_to(cell)
	var from := path[path.size() - 2] if path.size() > 1 else bu.cell
	_undo = {"cell": bu.cell, "facing": bu.facing, "walked": walked, "budget": walk_budget}
	walked += r.cost_to(cell)
	grid.move_occupant(bu, cell)
	bu.cell = cell
	bu.facing = dir_toward(from, cell)
	if bu.team == 0:
		face_nearest_foe(bu)  # a player unit that finishes a move looks at the nearest enemy (it can still turn: `face`); enemies keep their last step
	moved = true
	unit_moved.emit(bu, path)
	return true


## Takes back this turn's walk (owner, Nov 2026, the B key): only after moving and before acting; the unit goes back to where it began, with its old facing
## and the move points it had, and may walk again. Returns false when there is nothing to take back (or the old tile has been taken since).
func undo_move(bu: BattleUnit) -> bool:
	if not is_turn_of(bu) or not moved or acted or _undo.is_empty():
		return false
	var back: Vector2i = _undo.cell
	if grid.occupant(back) != null and grid.occupant(back) != bu:
		return false
	var from := bu.cell
	grid.move_occupant(bu, back)
	bu.cell = back
	bu.facing = _undo.facing
	walked = _undo.walked
	walk_budget = _undo.budget
	moved = false
	_undo = {}
	move_undone.emit(bu, from)
	return true


## Turns a unit toward one of the four directions at any time on its turn before it acts (owner, Nov 2026: first "after movement", then "everyone should be
## able to turn when selecting skills or attack, not just after movement"), since its style and stance hit the way it faces (the Rook, Bishop and Pawn only
## attack forward). A unit that does not turn keeps the direction of its last step (or the one it was placed with). `dir` is a unit step ((1, 0), (-1, 0),
## (0, 1) or (0, -1)). Returns false when it is not allowed (not its turn, it has acted, a bad direction).
func face(bu: BattleUnit, dir: Vector2i) -> bool:
	if not is_turn_of(bu) or acted or absi(dir.x) + absi(dir.y) != 1:
		return false
	bu.facing = dir
	unit_faced.emit(bu)
	return true


# ---------- actions ----------

## Everything the unit can use: the basic attack, then its skills (learned and studied skills, relic
## skills including the Temp-Relic, signature skills, enemy skills). Includes skills it cannot afford.
func actions(bu: BattleUnit) -> Array[BattleAction]:
	var out: Array[BattleAction] = [BattleAction.attack()]
	if bu.has_status(BattleUnit.SILENCE):
		return out  # silenced: the basic attack only
	for s in skills_of(bu):
		out.append(BattleAction.use(s))
	return out


func skills_of(bu: BattleUnit) -> Array[SkillData]:
	var out: Array[SkillData] = []
	var d := bu.data
	if d is EnemyData and (d as EnemyData).basic_attack_only:
		out.append_array(extra_skills)
		out.append_array(enemy_extra_skills if bu.team != 0 else ally_extra_skills)
		return out
	if d.skill_tree:
		out.append_array(d.skill_tree.usable_skills())
	if d is CoCaptainData:
		out.append_array((d as CoCaptainData).signature_skills)
	if d is EnemyData:
		if not (d as EnemyData).skills_only:
			out.append_array(SkillLibrary.enemy_pool())  # enemies can use the owner's rank E physical skills
		out.append_array((d as EnemyData).skills)
	if d.loadout:
		out.append_array(d.loadout.skills())
	out.append_array(extra_skills)
	out.append_array(enemy_extra_skills if bu.team != 0 else ally_extra_skills)
	var seen: Array[SkillData] = []
	for s in out:
		if not seen.has(s):
			seen.append(s)
	return seen


## Level a unit uses a skill at: its tree level for studied/learned skills, 0 otherwise.
func skill_level(bu: BattleUnit, skill: SkillData) -> int:
	if skill == null or bu.data.skill_tree == null:
		return 0
	return bu.data.skill_tree.skill_level(skill)


## The bare footprint (the style's geometry and reach, no stance) that skills of the other five proficiencies use.
func footprint(bu: BattleUnit, action: BattleAction) -> GeometryPattern:
	return StanceRules.footprint(bu.style(), bu.stance(), bu.facing, VERTICAL_REACH, action.skill)


## Whether the action follows the weapon style and stance (the basic attack and Physical skills) rather than the bare footprint.
## (owner, Nov 30 2026: skill range no longer comes from the equipment) Only the basic attack does: every skill has its own reach and shape (SkillShape).
func is_styled(action: BattleAction) -> bool:
	return action.skill == null


## A straight-line skill (fx "line": N tiles): it fires along one of the four board directions from the user and hits everyone on the
## first N tiles, through bodies; a wall, a tree, a gap or a climb above the reach ends it. Any tile on a line aims down that line.
func line_tiles(from: Vector2i, dir: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var oh := grid.height(from)
	for i in range(1, n + 1):
		var c := from + dir * i
		if not grid.in_bounds(c) or grid.is_void(c) or grid.is_obstacle(c) or absf(grid.height(c) - oh) > VERTICAL_REACH:
			break
		out.append(c)
	return out


func _line_aims(bu: BattleUnit, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in TacticalMath.ORTHOGONAL:
		out.append_array(line_tiles(bu.cell, d, n))
	return out


## A charged line lands on the tiles it marked, from where the caster stood when it began (a charging caster cannot walk, but a push or a
## pull can still move it).
func _line_area(bu: BattleUnit, n: int, aim: Vector2i) -> TargetArea:
	var from := _land_from if _landing and _land_from != TacticalGrid.NO_CELL else bu.cell
	var area := TargetArea.new()
	area.origin = from
	area.aim = aim
	var d := aim - from
	if (d.x != 0 and d.y != 0) or d == Vector2i.ZERO:
		return area
	var tiles := line_tiles(from, Vector2i(signi(d.x), signi(d.y)), n)
	if not tiles.has(aim):
		return area
	area.tiles = tiles
	for t in tiles:
		if t != bu.cell and grid.is_occupied(t):
			area.occupants.append(grid.occupant(t))
	area.tiles.assign(area.tiles.filter(func(t): return t != bu.cell))  # a caster who walked into its own line is not hit by it
	return area


## A square skill (fx "square": N tiles a side, "range": R): aimed at any tile within R steps of the user, it covers the N x N tiles round
## that tile (an even N reaches one further toward +x and +y). Walls, trees, gaps and ground out of the vertical reach are left out.
func square_tiles(centre: Vector2i, n: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not grid.in_bounds(centre):
		return out
	var oh := grid.height(centre)
	for dy in n:
		for dx in n:
			var c := centre + Vector2i(dx - (n - 1) / 2, dy - (n - 1) / 2)
			if grid.in_bounds(c) and not grid.is_void(c) and not grid.is_obstacle(c) and absf(grid.height(c) - oh) <= VERTICAL_REACH:
				out.append(c)
	return out


func _square_aims(bu: BattleUnit, reach: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy in range(-reach, reach + 1):
		for dx in range(-reach + absi(dy), reach - absi(dy) + 1):
			var c := bu.cell + Vector2i(dx, dy)
			if grid.in_bounds(c) and not grid.is_void(c) and not grid.is_obstacle(c):
				out.append(c)
	return out


func _square_area(bu: BattleUnit, n: int, aim: Vector2i) -> TargetArea:
	var area := TargetArea.new()
	area.origin = bu.cell
	area.aim = aim
	area.tiles = square_tiles(aim, n)
	area.tiles.assign(area.tiles.filter(func(t): return t != bu.cell))  # never the caster itself
	for t in area.tiles:
		if grid.is_occupied(t):
			area.occupants.append(grid.occupant(t))
	return area


## A skill's own area (SkillShape) aimed at `aim`: every wave together. Empty when `aim` is not one it can be aimed at. A shape set on the user
## (a shockwave) never hits the user; a single-tile skill hits the aimed tile.
func shape_area(bu: BattleUnit, skill: SkillData, aim: Vector2i, known_aimable: Variant = null) -> TargetArea:
	var area := TargetArea.new()
	area.origin = bu.cell
	area.aim = aim
	var aimable: Array = known_aimable if known_aimable != null else SkillShape.aims(grid, skill, bu.cell, bu.facing)
	if not aimable.has(aim):
		return area
	var single := SkillShape.shape_of(skill) in ["tile", "near"] and not SkillShape.has_shape(skill)
	for t in SkillShape.all_tiles(grid, skill, bu.cell, aim):
		if t != bu.cell or single:
			area.tiles.append(t)
	for t in area.tiles:
		if grid.is_occupied(t):
			area.occupants.append(grid.occupant(t))
	return area


## A charge landing: exactly the tiles it marked (the caster's own tile never).
func _marked_area(bu: BattleUnit, aim: Vector2i) -> TargetArea:
	var area := TargetArea.new()
	area.origin = _land_from if _land_from != TacticalGrid.NO_CELL else bu.cell
	area.aim = aim
	for t in _land_tiles:
		if t != bu.cell:
			area.tiles.append(t)
			if grid.is_occupied(t):
				area.occupants.append(grid.occupant(t))
	return area


## The marks a charged skill puts down: one per wave, each with its tiles and its delay after the first (SkillShape.waves).
func charge_marks(bu: BattleUnit, skill: SkillData, aim: Vector2i, first_tiles: Array) -> Array:
	if not SkillShape.has_shape(skill):
		return [{"tiles": first_tiles, "delay": 0.0}]
	var out := []
	for p in SkillShape.waves(skill):
		var tl: Array = SkillShape.tiles(grid, p, bu.cell, aim, SkillShape.shape_of(skill)).filter(func(t): return t != bu.cell)
		out.append({"tiles": tl, "delay": float(p.get("delay", 0.0))})
	return out


## Turns a skill must still rest after use (fx "cooldown": the enemies' arts), or 0.
func resting(bu: BattleUnit, skill: SkillData) -> int:
	if skill == null:
		return 0
	return int(bu.cooldowns.get(skill.id, 0))


## The unit's weapon style geometry (King without a style).
func geometry_of(bu: BattleUnit) -> TacticalMath.Geometry:
	return bu.style().geometry if bu.style() else TacticalMath.Geometry.KING


## Tiles to highlight: where the action can be aimed.
func highlights(bu: BattleUnit, action: BattleAction) -> Array[Vector2i]:
	if action.item != null:
		return item_reach(bu, action.item)
	if action.skill != null and action.skill.hop:
		return _hop_cells(bu)
	if SkillFx.flag(action.skill, "self_only"):
		return [bu.cell]
	if SkillFx.num(action.skill, "line") > 0:
		return _line_aims(bu, SkillFx.num(action.skill, "line"))
	if SkillFx.num(action.skill, "square") > 0:
		return _square_aims(bu, SkillFx.num(action.skill, "range", 5))
	if is_styled(action):
		return StyleResolver.targetable(grid, bu.cell, geometry_of(bu), bu.stance(), bu.facing)
	return SkillShape.aims(grid, action.skill, bu.cell, bu.facing)


## SP an action spends: its cost, or everything left for the SP Finisher (healing proficiency).
func _sp_spent(bu: BattleUnit, action: BattleAction) -> int:
	if action.skill != null and action.skill.support == "sp_finisher":
		return bu.sp
	return ChassisField.sp_less(bu, action.sp_cost()) if chassis != null else action.sp_cost()


## Why `bu` cannot do `action` at `aim` now, or "".
func action_error(bu: BattleUnit, action: BattleAction, aim: Vector2i) -> String:
	if outcome != Outcome.ONGOING:
		return "the battle is over"
	if _landing:
		return ""  # a telegraphed attack lands as it was aimed
	if action.skill != null and _charged(action.skill) and telegraphs.any(func(t): return t.user == bu):
		return "already charging"
	if not is_turn_of(bu):
		return "not this unit's turn"
	if acted:
		return "already acted this turn"
	if action.item != null:
		if bag == null or bag.count(action.item.id) <= 0:
			return "none left"
		if not item_reach(bu, action.item).has(aim):
			return "out of reach"
		return ""
	if action.skill != null and not skills_of(bu).has(action.skill):
		return "skill not available"
	if resting(bu, action.skill) > 0:
		return "resting (%d more turn%s)" % [resting(bu, action.skill), "" if resting(bu, action.skill) == 1 else "s"]
	if action.skill != null and bu.has_status(BattleUnit.SILENCE):
		return "silenced"
	if action.skill != null and action.skill.support == "sp_finisher":
		if bu.sp <= 0:
			return "not enough SP"  # it spends all of it, so it needs some
	elif bu.sp < action.sp_cost():
		return "not enough SP"
	if not highlights(bu, action).has(aim):
		return "out of reach"
	return ""


## The chance (percent) that `bu`'s damaging hit on `target` is critical. See CRIT_BASE for the formula.
func crit_percent_for(bu: BattleUnit, target: BattleUnit, action: BattleAction) -> float:
	if surge_unit == bu:
		return 100.0  # a Surge is always critical
	var c := CRIT_BASE
	c += (bu.stat(StatModifier.Stat.WILL) - target.stat(StatModifier.Stat.WILL)) / 2.0
	c += (bu.stat(StatModifier.Stat.SPEED) - target.stat(StatModifier.Stat.SPEED)) / 4.0
	c += SkillFx.num(action.skill, "crit")
	return clampf(c, 0.0, CRIT_MAX)


## The allies that follow up when `bu` hits `target`: a same-side, standing, awake unit on the tile directly opposite `bu` across the target
## (`bu` must be next to the target, so the two surround it). Empty when they do not.
func flankers(bu: BattleUnit, target: BattleUnit) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	var d := target.cell - bu.cell
	if absi(d.x) + absi(d.y) != 1 or target.is_down() or target.team == bu.team:
		return out
	var other = grid.occupant(target.cell + d)
	if other is BattleUnit and other != bu and other.team == bu.team and not other.is_down() and not other.has_status(BattleUnit.SLEEP) and not other.has_status(BattleUnit.STUN):
		out.append(other)
	return out


## What the action would do, without changing anything (ignores whose turn it is).
## `known_aimable`: the `highlights` list for this unit and action when the caller (the enemy AI) already has it and `aim` comes from it.
## `known_area`: the area this (styled, non-blast) aim covers when the caller has already resolved it (it is only read, never changed).
func preview(bu: BattleUnit, action: BattleAction, aim: Vector2i, mult := -1.0, known_aimable: Variant = null, known_area: TargetArea = null) -> ActionResult:
	if action.item != null:
		return _item_preview(bu, action, aim)
	var r := ActionResult.new()
	r.action = action
	if action.skill != null and action.skill.hop:
		r.area = TargetArea.new()
		r.area.aim = aim
		r.area.tiles = [aim]
		r.ok = aim == hop_destination(bu)
		r.sp_spent = action.sp_cost()
		return r
	if SkillFx.num(action.skill, "footsteps") > 0:  # Elemental Footsteps: nothing is struck, the user's next steps burn
		r.area = TargetArea.new()
		r.area.origin = bu.cell
		r.area.aim = bu.cell
		r.area.tiles = [bu.cell]
		r.ok = aim == bu.cell
		r.sp_spent = action.sp_cost()
		return r
	if SkillFx.flag(action.skill, "self_only"):
		r.area = TargetArea.new()
		r.area.origin = bu.cell
		r.area.aim = bu.cell
		r.area.tiles = [bu.cell]
		r.area.occupants = [bu]
	elif _landing and not _land_tiles.is_empty():
		r.area = _marked_area(bu, aim)
	elif SkillFx.num(action.skill, "line") > 0:
		r.area = _line_area(bu, SkillFx.num(action.skill, "line"), aim)
	elif SkillFx.num(action.skill, "square") > 0:
		r.area = _square_area(bu, SkillFx.num(action.skill, "square"), aim)
	elif known_area != null and is_styled(action):
		r.area = known_area
	elif is_styled(action):
		r.area = StyleResolver.affected(grid, bu.cell, geometry_of(bu), bu.stance(), bu.facing, aim, known_aimable)
	else:
		r.area = shape_area(bu, action.skill, aim, known_aimable)
	if not r.area.is_empty() and SkillFx.num(action.skill, "blast") > 0 and not (_landing and not _land_tiles.is_empty()):  # a blast also reaches the tiles around the aimed one
		for c in SkillFx.blast_tiles(grid, r.area.aim, SkillFx.num(action.skill, "blast")):
			if c != bu.cell and not r.area.tiles.has(c):
				r.area.tiles.append(c)
	r.ok = not r.area.is_empty()
	r.sp_spent = _sp_spent(bu, action)
	var effect := DamageFormula.effect_of(action.category())
	var lv := skill_level(bu, action.skill)
	var support := SupportRules.is_support(action.skill)
	for t in r.area.tiles:
		var target = grid.occupant(t)
		var fx := SkillFx.has(action.skill)
		if not target is BattleUnit or target.is_down() or (effect == DamageFormula.Effect.NONE and not support and not fx):
			continue
		if (support or fx or SkillFx.needs_target(action.skill)) and not SupportRules.may_target(bu, target, action.skill):
			continue
		var h := ActionResult.Hit.new()
		h.target = target
		h.tile = t
		if support:
			SupportRules.preview(bu, target, action.skill, h, r.area, t, lv)
			r.hits.append(h)
			continue
		h.heal = effect == DamageFormula.Effect.HEAL or (effect == DamageFormula.Effect.NONE and action.skill.allies_only)
		h.amount = 0 if effect == DamageFormula.Effect.NONE else DamageFormula.amount(bu, target, action, lv, r.area, t, mult)
		if not h.heal and effect == DamageFormula.Effect.DAMAGE:
			h.amount = SpreadRules.band(bu, target, action, r.area, t, h.amount)  # a skill: more than a plain attack, never much more
		if fx:
			h.amount = SkillFx.adjust(bu, target, action.skill, h.amount, h.heal)
			if not h.heal and effect == DamageFormula.Effect.DAMAGE:
				h.amount = SpreadRules.ceiling(bu, target, action, r.area, t, h.amount)  # several strikes or a scale stay near the attack
		if not h.heal and effect == DamageFormula.Effect.DAMAGE:
			h.amount = SpreadRules.limit(bu, target, action, t, lv, h.amount)  # a many-tile skill lands softer
		var ground := TerrainRules.adjust(grid, t, action, h.amount)  # water conducts lightning, snow feeds ice... (TerrainRules)
		h.amount = int(ground[0])
		if bonds != null and not h.heal and effect == DamageFormula.Effect.DAMAGE and target.team != bu.team:
			h.amount = bonds.boost(bu, h.amount)  # side by side with a bonded ally (Bonds)
		if chassis != null and not h.heal and effect == DamageFormula.Effect.DAMAGE and target.team != bu.team:
			h.amount = chassis.adjust_damage(bu, target, action, h.amount)  # chassis passives and a preferred style (ChassisField)
		elif chassis != null and h.heal and h.amount > 0:
			h.amount = chassis.adjust_heal(bu, h.amount)
		h.terrain_note = String(ground[1])
		if realtime and not h.heal and h.amount > 0 and effect == DamageFormula.Effect.DAMAGE:  # no hit chance: the target's guard by direction cuts it
			h.amount = maxi(1, h.amount * RealtimeRules.damage_percent(grid, bu, target, action) / 100)
		if action.skill != null and action.skill.spare and not h.heal:
			h.amount = mini(h.amount, maxi(0, target.hp - 1))  # Pity Pity: never takes the target below 1 HP
		h.knocked_out = not h.heal and h.amount >= target.hp
		h.blocked = target.guarding and not h.heal and h.amount > 0
		if not h.heal and effect == DamageFormula.Effect.DAMAGE:
			h.crit_percent = crit_percent_for(bu, target, action)
		r.hits.append(h)
	return r


## Performs the current unit's action: spends SP, applies the hits, levels the skill by use.
func perform(bu: BattleUnit, action: BattleAction, aim: Vector2i) -> ActionResult:
	var err := action_error(bu, action, aim)
	if err != "":
		return ActionResult.refused(err)
	if action.item != null:
		return _use_item(bu, action, aim)
	if action.skill != null and SkillFx.num(action.skill, "footsteps") > 0:
		var lit := preview(bu, action, aim)
		bu.sp -= lit.sp_spent
		acted = true
		moved = false  # the run goes on (or starts): from here every step leaves fire
		_trail = bu
		_trail_turns = SkillFx.num(action.skill, "footsteps")
		return lit
	if action.skill != null and _charged(action.skill) and not _landing:
		# a telegraphed attack (the Soul Warden's Final Absolution): the aim is marked now, the blow lands when the caster's next turn comes
		# (in a real-time battle every strong spell charges, and it also lands when its countdown of burst time runs out: tick_charges)
		var pre := preview(bu, action, aim)
		bu.sp -= pre.sp_spent
		acted = true
		if realtime and aim != bu.cell:  # a real-time caster turns to its spell and holds that way until it goes off (owner, Nov 27 2026)
			bu.facing = dir_toward(bu.cell, aim)
			bu.look = Vector2.ZERO
			unit_faced.emit(bu)
		var marks := charge_marks(bu, action.skill, aim, pre.area.tiles.duplicate())
		var all_tiles := []
		for i in marks.size():
			var secs: float = RealtimeRules.charge_seconds(action.skill) + float(marks[i].delay) if realtime else INF
			# an enemy art's countdown runs only while its foes run (EnemyArts): the side it threatens always gets the time to move
			telegraphs.append({"user": bu, "action": action, "aim": aim, "tiles": marks[i].tiles, "origin": bu.cell, "time": secs, "total": secs,
				"wave": i, "waves": marks.size(), "foe_clock": EnemyArts.is_art(action.skill)})
			for c in marks[i].tiles:
				if not all_tiles.has(c):
					all_tiles.append(c)
		_rest(bu, action.skill)
		telegraph_set.emit(bu, all_tiles)
		pre.hits.clear()
		pre.ok = true
		return pre
	# a physical skill rolls its rank multiplier inside the band on every use
	var mult := action.skill.roll(rng) if action.skill != null and action.skill.is_physical() else -1.0
	var r := preview(bu, action, aim, mult)
	if (SupportRules.is_support(action.skill) or SkillFx.needs_target(action.skill)) and r.hits.is_empty():
		return ActionResult.refused("no valid target there")
	for h in r.hits:
		if not h.heal and h.target == force_miss:  # a real-time Clash: this target dodged the blow
			h.missed = true
			h.amount = 0
			h.blocked = false
			h.knocked_out = false
		elif not h.heal and not SkillFx.never_misses(action.skill) and rng.randf() < miss_chance_for(bu, h.target, action):
			h.missed = true
			h.resisted = action.skill != null and action.skill.category == Proficiency.Category.STATUS
			h.amount = 0
			h.blocked = false
			h.knocked_out = false
	if SupportRules.is_support(action.skill):
		SupportRules.roll(bu, r, action.skill, rng)
	if SkillFx.has(action.skill):
		SkillFx.roll(r, action.skill, rng)
	for h in r.hits:  # a critical hit: 1.5x, still capped by Pity Pity, and it can turn a hit into a kill
		var sure := surge_unit == bu and not h.missed and not h.heal and h.amount > 0
		if not sure and (h.missed or h.heal or h.amount <= 0 or h.crit_percent <= 0.0 or crit_scale <= 0.0):
			continue
		if sure or crit_rng.randf() * 100.0 < h.crit_percent * crit_scale:
			r.surged = r.surged or sure
			h.crit = true
			h.amount = maxi(h.amount + 1, h.amount * CRIT_PERCENT / 100)
			if action.skill != null and action.skill.spare:
				h.amount = mini(h.amount, maxi(0, h.target.hp - 1))
			h.knocked_out = h.amount >= h.target.hp
	if r.surged:
		surge_unit = null  # spent on this blow
	if chassis != null:
		chassis.before_apply(bu, action, r)  # once-a-battle wards and Last Prayer (ChassisField)
	bu.sp -= r.sp_spent  # in a classic battle attacking does not turn the unit: its facing is its last step (or where it was placed)
	acted = true
	if not _landing:
		_rest(bu, action.skill)
	if realtime and not _landing and not (action.skill != null and action.skill.hop):  # a landing charge already faces its spell
		_turn_to(bu, aim)
	if action.skill != null and action.skill.hop:
		r.pushed.append({"unit": bu, "from": bu.cell, "to": aim})  # the stage slides it there
		grid.move_occupant(bu, aim)
		bu.cell = aim
	# Quick Jab (allows_move_after): the walk is open again with the move points the first walk left
	if action.skill != null and action.skill.allows_move_after and moved and full_walk(bu) > walked:
		walk_budget = full_walk(bu) - walked
		moved = false
	for h in r.hits:
		if h.missed:
			continue
		if h.heal:
			if h.target.has_status(BattleUnit.CURSE):
				h.amount = h.amount / 2  # a cursed unit is healed by half
			h.amount = mini(h.amount, h.target.max_hp() - h.target.hp)
			h.target.hp += h.amount
		else:
			h.amount = mini(h.amount, h.target.hp - 1 if fleeing.has(h.target) else h.target.hp)  # a fleeing unit is never finished off
			h.knocked_out = h.knocked_out and not fleeing.has(h.target)
			h.target.hp -= h.amount
			if h.amount > 0:
				h.target.statuses.erase(BattleUnit.SLEEP)  # a blow wakes the sleeper
			if fleeing.has(h.target) and h.target.hp * 100 <= h.target.max_hp() * int(fleeing[h.target]):
				_flee(h.target)
	_flank_followups(bu, r)
	_counters(bu, action, r)  # real time: everyone with Counter; a turn battle: only a chassis Counter
	if chassis != null:
		chassis.after_hits(bu, action, r)
	if SkillFx.has(action.skill):
		SkillFx.apply(self, bu, action.skill, r, rng)
	_push_back(bu, action, r)
	_slow_hits(action, r)
	_retreat(bu, action, aim, r)
	_inflict(bu, action, r)
	if not _landing:
		_break_charges(bu, r)
	var carried := action.skill != null and bu.data.loadout != null and bu.data.loadout.skills().has(action.skill)  # an equipped relic carries it
	var learned := bu.data.skill_tree != null and action.skill != null and bu.data.skill_tree.can_use(action.skill)
	if action.skill != null and carried and not learned:
		# owner, Nov 2026: using a skill an equipped relic carries trains it; at level 1 it is learned for good (kept without the relic) and the relic breaks
		var tree := SkillTree.of(bu.data)
		r.skill_before = _skill_points(tree, action.skill)
		var pr := tree.practice_skill(action.skill, bu.data.stats, bu.data.loadout, rng)
		r.skill_levels_gained = pr.levels
		if pr.learned:
			r.skill_learned = action.skill
			r.relic_broken = _break_relic(bu, action.skill)
		r.skill_after = _skill_points(tree, action.skill)
	elif action.skill != null and learned:
		# a learned skill keeps levelling with use
		var tree2 := bu.data.skill_tree
		r.skill_before = _skill_points(tree2, action.skill)
		r.skill_levels_gained = tree2.practice_skill(action.skill, bu.data.stats, bu.data.loadout, rng).levels
		r.skill_after = _skill_points(tree2, action.skill)
	summary.add_action(bu, r)
	action_performed.emit(r)
	for h in r.hits:
		if h.knocked_out:
			unit_knocked_out.emit(h.target)
			_drop_sword(h.target)
	for f in r.followups:
		if f.hit.knocked_out:
			unit_knocked_out.emit(f.hit.target)
			_drop_sword(f.hit.target)
	_check_outcome()
	return r


## [level, bar points] of `skill` in `tree` ([0, 0] when it was never used).
static func _skill_points(tree: SkillTree, skill: SkillData) -> Array:
	var m := tree.mastery_of(skill) if tree != null else null
	return [m.level, m.progress] if m != null else [0, 0]


## The pincer: every damaging hit that landed on a target still standing is followed up by the ally across from `bu` (see `flankers`) with
## a basic attack for FOLLOWUP_PERCENT of its damage. It rolls the normal miss chance, never crits, never finishes a fleeing unit, and does not
## start another follow-up. A target an earlier follow-up knocked out is not struck again.
func _flank_followups(bu: BattleUnit, r: ActionResult) -> void:
	for h in r.hits.duplicate():
		if h.missed or h.heal or h.amount <= 0 or h.target.is_down():
			continue
		for f in flankers(bu, h.target):
			var atk := BattleAction.attack()
			var fh := ActionResult.Hit.new()
			fh.target = h.target
			fh.tile = h.target.cell
			var area := TargetArea.new()
			area.origin = f.cell
			area.aim = h.target.cell
			area.tiles = [h.target.cell]
			var full := DamageFormula.amount(f, h.target, atk, skill_level(f, null), area, h.target.cell)
			if full > 0 and rng.randf() < miss_chance_for(f, h.target, atk):
				fh.missed = true
			elif full > 0:
				fh.amount = maxi(1, full * ChassisField.followup_percent(f, FOLLOWUP_PERCENT) / 100)  # Pincer Master
				fh.amount = mini(fh.amount, h.target.hp - 1 if fleeing.has(h.target) else h.target.hp)
				fh.blocked = h.target.guarding
				fh.knocked_out = fh.amount >= h.target.hp and not fleeing.has(h.target)
				h.target.hp -= fh.amount
				if fh.amount > 0:
					h.target.statuses.erase(BattleUnit.SLEEP)
				if fleeing.has(h.target) and h.target.hp * 100 <= h.target.max_hp() * int(fleeing[h.target]):
					_flee(h.target)
			var fu := ActionResult.FollowUp.new()
			fu.unit = f
			fu.hit = fh
			r.followups.append(fu)


## Breaking a charge: a charging unit cannot turn, so a foe that runs round behind it and lands a damaging blow on its back breaks its
## concentration: every mark it has down is wiped, unlanded (its cooldown is still spent). Real-time battles read the back from its tracked look.
func _break_charges(bu: BattleUnit, r: ActionResult) -> void:
	for h in r.hits:
		var t := h.target
		if h.missed or h.heal or h.amount <= 0 or t.team == bu.team or t.is_down() or not is_charging(t):
			continue
		if angle_of(bu, t) != Angle.BACK:
			continue
		for m in telegraphs.filter(func(x): return x.user == t):
			telegraphs.erase(m)
		h.notes.append("Charge broken!")
		charge_broken.emit(t)


## A skill with a cooldown (fx "cooldown": N) cannot be used again for N - 1 of its user's turns.
func _rest(bu: BattleUnit, skill: SkillData) -> void:
	if skill != null and SkillFx.num(skill, "cooldown") > 0:
		bu.cooldowns[skill.id] = SkillFx.num(skill, "cooldown")


## Lands every telegraphed attack `bu` charged on its last turn (call at the start of its turn); returns what each one did.
## A caster charging a spell is locked (owner, Nov 27 2026): casting ends its turn facing the spell, and until the spell goes off (by its
## countdown, or at the start of the caster's next turn, which it then plays as usual) it cannot walk, run, roll or turn.
func is_charging(bu: BattleUnit) -> bool:
	return telegraphs.any(func(t): return t.user == bu)


func land_telegraphs(bu: BattleUnit) -> Array[ActionResult]:
	var out: Array[ActionResult] = []
	for t in telegraphs.filter(func(t): return t.user == bu):
		telegraphs.erase(t)
		if bu.is_down():
			continue
		var was := acted
		_landing = true
		_land_from = t.get("origin", TacticalGrid.NO_CELL)
		_land_tiles = t.get("tiles", [])
		acted = false
		var r := perform(bu, t.action, t.aim)
		_landing = false
		_land_from = TacticalGrid.NO_CELL
		_land_tiles = []
		acted = was
		bu.sp += r.sp_spent  # it was paid for when the aim was marked
		telegraph_landed.emit(bu, t.tiles)
		out.append(r)
	return out


# ---------- real-time turns (RealtimeRules) ----------

## Whether a skill waits on a charge: a "telegraph" skill always; in a real-time battle every strong spell (RealtimeRules.charges).
func _charged(skill: SkillData) -> bool:
	if skill == null:
		return false
	return SkillFx.flag(skill, "telegraph") or EnemyArts.is_art(skill) or (realtime and RealtimeRules.charges(skill))


## Runs the charges' countdowns by `delta` seconds of burst time; returns the ones that are due, oldest first (the stage lands them).
## `runner`: the unit whose run the time belongs to; an enemy art (foe_clock) only counts down while one of its caster's foes runs.
func tick_charges(delta: float, runner: BattleUnit = null) -> Array:
	var due := []
	for t in telegraphs:
		if t.get("foe_clock", false) and runner != null and runner.team == (t.user as BattleUnit).team:
			continue
		if t.has("time") and is_finite(float(t.time)):
			t.time = float(t.time) - delta
			if float(t.time) <= 0.0:
				due.append(t)
	return due


## Lands one charge now, whoever's turn it is (its countdown ran out). The turn in progress keeps what it had done.
func land_charge(t: Dictionary) -> ActionResult:
	if not telegraphs.has(t):
		return ActionResult.refused("already landed")
	telegraphs.erase(t)
	var bu: BattleUnit = t.user
	if bu.is_down() or not bu.on_field:
		return ActionResult.refused("the caster is down")
	var keep := {"acted": acted, "moved": moved, "walked": walked, "budget": walk_budget}
	_landing = true
	_land_from = t.get("origin", TacticalGrid.NO_CELL)
	_land_tiles = t.get("tiles", [])
	acted = false
	var r := perform(bu, t.action, t.aim)
	_landing = false
	_land_from = TacticalGrid.NO_CELL
	_land_tiles = []
	acted = keep.acted
	moved = keep.moved
	walked = keep.walked
	walk_budget = keep.budget
	bu.sp += r.sp_spent  # it was paid for when the aim was marked
	telegraph_landed.emit(bu, t.tiles)
	return r


## A blow struck from the next tile with the basic attack or a physical skill.
func _melee(bu: BattleUnit, target: BattleUnit, action: BattleAction) -> bool:
	if action == null or action.item != null:
		return false
	if not (action.is_attack() or (action.skill != null and action.skill.is_physical())):
		return false
	return absi(bu.cell.x - target.cell.x) + absi(bu.cell.y - target.cell.y) == 1


## Counter: every unit `bu` struck in melee that is still standing, can react and has Counter strikes back once (RealtimeRules.COUNTER_PERCENT).
func _counters(bu: BattleUnit, action: BattleAction, r: ActionResult) -> void:
	var done := {}
	for h in r.hits.duplicate():
		var t: BattleUnit = h.target
		if done.has(t) or h.heal or t.team == bu.team or bu.is_down() or not bu.on_field or t == no_counter:
			continue
		if h.amount <= 0:
			continue
		if not _melee(bu, t, action) or not RealtimeRules.can_react(t) or not RealtimeRules.has_reaction(t, "counter"):
			continue
		var pct := ChassisField.counter_percent(t)
		if not realtime and pct <= 0:
			continue  # in a turn battle only a chassis Counter strikes back
		done[t] = true
		var fu := reaction_strike(t, bu, pct if pct > 0 else RealtimeRules.COUNTER_PERCENT, "Counter!", false)
		if fu != null:
			r.followups.append(fu)


## One reaction blow: `by` strikes `target` with its basic attack for `percent` of its damage (it rolls the usual miss chance, never crits and never
## finishes a fleeing unit). Used by Counter and the Clash. Returns the follow-up (to be shown), or null when nothing could be struck.
## `announce` false leaves the knock-out signal to the caller (perform announces its follow-ups itself).
func reaction_strike(by: BattleUnit, target: BattleUnit, percent: int, label: String, announce := true) -> ActionResult.FollowUp:
	if by == null or target == null or target.is_down() or not target.on_field or by.is_down():
		return null
	if realtime:
		_turn_to(by, target.cell)  # nobody strikes without facing the one it strikes (owner, Nov 28 2026)
	var atk := BattleAction.attack()
	var fh := ActionResult.Hit.new()
	fh.target = target
	fh.tile = target.cell
	var area := TargetArea.new()
	area.origin = by.cell
	area.aim = target.cell
	area.tiles = [target.cell]
	var full := DamageFormula.amount(by, target, atk, skill_level(by, null), area, target.cell)
	if realtime and full > 0:
		full = maxi(1, full * RealtimeRules.damage_percent(grid, by, target, atk) / 100)  # the target's guard by direction
	if full > 0 and rng.randf() < miss_chance_for(by, target, atk):
		fh.missed = true
	elif full > 0:
		fh.amount = maxi(1, full * percent / 100)
		fh.amount = mini(fh.amount, target.hp - 1 if fleeing.has(target) else target.hp)
		fh.blocked = target.guarding
		fh.knocked_out = fh.amount >= target.hp and not fleeing.has(target)
		target.hp -= fh.amount
		if fh.amount > 0:
			target.statuses.erase(BattleUnit.SLEEP)
		if fleeing.has(target) and target.hp * 100 <= target.max_hp() * int(fleeing[target]):
			_flee(target)
	var fu := ActionResult.FollowUp.new()
	fu.unit = by
	fu.hit = fh
	fu.label = label
	if fh.knocked_out and announce:
		unit_knocked_out.emit(target)
		_drop_sword(target)
		_check_outcome()
	return fu


## A real-time blow turns its striker to the tile `at` (owner, Nov 28 2026: the enemy "can attack without facing the player"). A striker
## that already has the tile in its front quarter keeps its facing.
func _turn_to(bu: BattleUnit, at: Vector2i) -> void:
	var d := at - bu.cell
	if d == Vector2i.ZERO:
		return
	var along := d.x * bu.facing.x + d.y * bu.facing.y
	var across := absi(d.x * bu.facing.y - d.y * bu.facing.x)
	if along <= 0 or along < across:
		bu.facing = dir_toward(bu.cell, at)
	bu.look = Vector2.ZERO
	unit_faced.emit(bu)


## Turns `bu` at the end of its real-time turn (after it acted or its time ran out): any of the four directions.
func lock_facing(bu: BattleUnit, dir: Vector2i) -> bool:
	if not is_turn_of(bu) or absi(dir.x) + absi(dir.y) != 1 or is_charging(bu):  # a charging caster keeps facing its spell
		return false
	bu.facing = dir
	bu.look = Vector2.ZERO
	unit_faced.emit(bu)
	return true


## A step of a real-time run: `bu` goes from its tile to the neighbouring `to` (the stage checks the rules and the clock). It counts as
## the turn's walk for the turn order.
func run_step(bu: BattleUnit, to: Vector2i) -> bool:
	if not is_turn_of(bu) or is_charging(bu) or not grid.move_occupant(bu, to):
		return false
	var from := bu.cell
	bu.cell = to
	bu.facing = dir_toward(from, to)
	bu.look = Vector2.ZERO
	moved = true
	walked += 1
	_undo = {}
	if _trail == bu:
		light_fire(from, bu, _trail_turns)  # behind its heels: the tile it just left
	return true


# ---------- burning tiles (Elemental Footsteps) ----------

## Whether `bu`'s steps are leaving fire right now.
func laying_fire(bu: BattleUnit) -> bool:
	return bu != null and _trail == bu


## Sets `cell` alight for `turns` of `owner`'s turns to come (not on water or ground nobody can walk on).
func light_fire(cell: Vector2i, owner: BattleUnit, turns: int) -> void:
	if turns <= 0 or not grid.is_passable(cell) or grid.terrain(cell) == "w":
		return
	fires[cell] = {"team": owner.team, "owner": owner, "turns": turns}
	grid.fire_teams[cell] = owner.team
	fires_changed.emit()


## As `bu`'s turn starts its fires lose a cycle; fires of a knocked-out unit die with it.
func _age_fires(bu: BattleUnit) -> void:
	var changed := false
	for c in fires.keys():
		var f: Dictionary = fires[c]
		var gone: bool = f.owner.is_down()
		if f.owner == bu:
			f.turns -= 1
			changed = true
			gone = gone or f.turns <= 0
		if gone:
			fires.erase(c)
			grid.fire_teams.erase(c)
			changed = true
	if changed:
		fires_changed.emit()


## A unit of another side that ends its turn in the flames is scorched (never to knock-out).
func _burn_in_fire(bu: BattleUnit) -> void:
	if bu.is_down() or not grid.burns(bu.cell, bu.team):
		return
	var amount := mini(maxi(1, bu.max_hp() * FIRE_BURN_PERCENT / 100), bu.hp - 1)
	if amount > 0:
		bu.hp -= amount
		bu.tick_notes.append("Flames -%d" % amount)


## A fleeing unit reaches its HP percent: it leaves the field alive (counted as beaten, no sword), and the stage is told.
func _flee(bu: BattleUnit) -> void:
	fleeing.erase(bu)
	bu.fled = true
	bu.hp = 0
	grid.remove(bu)
	unit_fled.emit(bu)


## An enemy that goes down leaves its tile (the body is gone, the tile can be walked on) and a sword there with its style and stance.
func _drop_sword(bu: BattleUnit) -> void:
	if bu.team == 0 or not enemies.has(bu):
		return
	grid.remove(bu)
	var s := bu.style()
	if s == null:
		return
	swords[bu.cell] = {"geometry": s.geometry, "stance": bu.stance()}
	sword_dropped.emit(bu.cell, s.geometry, bu.stance())


## A player-side unit ends its turn on a sword (walking over one is not enough): it takes it, and only that unit gets its style and stance.
func _collect_sword_at(bu: BattleUnit) -> void:
	if bu.team != 0 or bu.is_down() or not swords.has(bu.cell):
		return
	var c := bu.cell
	var sw: Dictionary = swords[c]
	swords.erase(c)
	var key := PartyRoster.style_key(sw.geometry, sw.stance)
	var is_new := not bu.data.known_style_keys().has(key)
	for f in summary.styles_found:
		if f.unit == bu and f.key == key:
			is_new = false
	if is_new:
		summary.styles_found.append({"unit": bu, "key": key})
	sword_collected.emit(bu, c, sw.geometry, sw.stance, is_new)


## Push (Shield Prod): a standing target next to the user is moved `push` tiles straight away from it. A
## target with no free tile to land on (wall, unit, void) stays where it is.
func _push_back(bu: BattleUnit, action: BattleAction, r: ActionResult) -> void:
	var push := action.skill.push if action.skill != null else 0
	if push <= 0:
		return
	for h in r.hits:
		var t := h.target
		var off := t.cell - bu.cell
		if h.missed or h.heal or t.is_down() or absi(off.x) + absi(off.y) != 1:
			continue
		var dest := t.cell + off * push
		if not grid.can_stand(dest) or not ChassisField.pushable(t):  # Heavy Step
			continue
		var from := t.cell
		grid.move_occupant(t, dest)
		t.cell = dest
		r.pushed.append({"unit": t, "from": from, "to": dest})


## Slow (Hamstring Cut): every target that is hit and survives loses `slow` movement points on its next turn.
func _slow_hits(action: BattleAction, r: ActionResult) -> void:
	var slow := action.skill.slow if action.skill != null else 0
	if slow <= 0:
		return
	for h in r.hits:
		if not h.missed and not h.heal and not h.target.is_down():
			h.target.slow = maxi(h.target.slow, slow)


## Retreat (Step-Aside Strike): the user steps 1 tile diagonally backward from `aim` if a free tile is there;
## otherwise it stays. Recorded in `pushed` so the stage slides it like a pushed unit.
func _retreat(bu: BattleUnit, action: BattleAction, aim: Vector2i, r: ActionResult) -> void:
	if action.skill == null or not action.skill.retreat:
		return
	var off := aim - bu.cell
	if off == Vector2i.ZERO:
		return
	var back := Vector2i(-signi(off.x), -signi(off.y))
	var steps: Array[Vector2i] = [back]
	if back.x == 0:
		steps = [Vector2i(1, back.y), Vector2i(-1, back.y)]
	elif back.y == 0:
		steps = [Vector2i(back.x, 1), Vector2i(back.x, -1)]
	for s in steps:
		var to := bu.cell + s
		if grid.can_stand(to):
			var from := bu.cell
			grid.move_occupant(bu, to)
			bu.cell = to
			r.pushed.append({"unit": bu, "from": from, "to": to})
			return


## Chance that a hit by `bu` on `target` misses: the base chance, plus the attacker's mild blind, minus the
## mark on a physically hit target.
func miss_chance_for(bu: BattleUnit, target: BattleUnit, action: BattleAction) -> float:
	return 1.0 - hit_percent_for(bu, target, action) / 100.0


## Where `bu` stands against `target`'s facing: in front of it (it sees the blow coming), beside it, or behind it. The dominant axis of the offset decides
## (a tie counts as the side).
static func angle_of(bu: BattleUnit, target: BattleUnit) -> Angle:
	var d := bu.cell - target.cell
	if d == Vector2i.ZERO:
		return Angle.SIDE
	if target.look != Vector2.ZERO:  # a real-time battle: the target has turned to some angle tracking a runner (RealtimeRules)
		return RealtimeRules.angle_from(Vector2(bu.cell), Vector2(target.cell), target.look)
	var along := d.x * target.facing.x + d.y * target.facing.y  # positive: the attacker is on the side the target faces
	var across := absi(d.x * target.facing.y - d.y * target.facing.x)
	if absi(along) <= across:
		return Angle.SIDE
	return Angle.FRONT if along > 0 else Angle.BACK


static func angle_name(a: Angle) -> String:
	return ["FRONT", "SIDE", "BACK"][a]


## The chance (percent, 0 to 100) that a hit by `bu` on `target` lands. See the header of this section for the rule.
func hit_percent_for(bu: BattleUnit, target: BattleUnit, action: BattleAction) -> float:
	if realtime:
		return 100.0  # no hit chance in a real-time battle: the guard by direction cuts the damage instead (RealtimeRules.damage_percent)
	if surge_unit == bu:
		return 100.0
	if miss_chance <= 0.0:
		return 100.0
	if miss_chance >= 1.0:
		return 0.0
	var h := (1.0 - miss_chance) * 100.0
	match angle_of(bu, target):
		Angle.FRONT:
			h += FRONT_HIT
		Angle.BACK:
			h += BACK_HIT
	var dh := grid.height(bu.cell) - grid.height(target.cell)
	if absf(dh) >= HEIGHT_MIN:  # one level up is not enough of a difference to matter (owner, Nov 2026)
		h += clampf(float(dh) * HEIGHT_HIT, -2.0 * HEIGHT_HIT, 2.0 * HEIGHT_HIT)
	h += clampf(float(bu.stat(StatModifier.Stat.SPEED) - target.stat(StatModifier.Stat.SPEED)) / 4.0, -5.0, 5.0)
	if target.has_status(BattleUnit.MARKED) and action.category() == Proficiency.Category.PHYSICAL:
		h += MARK_HIT
	if chassis != null:
		h += ChassisField.hit_bonus(bu)  # Steady, Sovereign
	var floor_hit := float(MIN_HIT)
	if bu.has_status(BattleUnit.BLIND):
		h -= BLIND_HIT
		floor_hit = float(BLIND_FLOOR)
	elif bu.has_status(BattleUnit.MILD_BLIND):
		h -= MILD_BLIND_HIT
		floor_hit = float(BLIND_FLOOR)
	return clampf(h, floor_hit, 100.0)


## Gives the status the skill inflicts (Marked, Mild blind) to every unit it hits and that is not missed.
func _inflict(bu: BattleUnit, action: BattleAction, r: ActionResult) -> void:
	var s := action.skill
	if s == null or s.status == "":
		return
	for h in r.hits:
		if h.missed or h.heal or h.target.is_down():
			continue
		var turns := (s.status_turns if s.status_turns > 0 else rng.randi_range(1, 3)) + (ChassisField.linger(bu) if chassis != null else 0)
		h.target.add_status(s.status, turns)


## Where a Hop lands: the tile 1 ahead (its facing) if it can be stood on and is at most HOP_CLIMB levels above.
func hop_destination(bu: BattleUnit) -> Vector2i:
	var to := bu.cell + bu.facing
	if grid.can_stand(to) and grid.height(to) - grid.height(bu.cell) <= HOP_CLIMB:
		return to
	return TacticalGrid.NO_CELL


func _hop_cells(bu: BattleUnit) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d := hop_destination(bu)
	if d != TacticalGrid.NO_CELL:
		out.append(d)
	return out


# ---------- the end ----------

## Ends the battle and returns its summary. On a victory the enemy XP pool is divided among the units that took part (ExperienceSystem), levelling them up.
func finish(roster: PartyRoster = null) -> BattleSummary:
	for bu in all_units():
		summary.line(bu).knocked_out = bu.is_down()
	summary.outcome = outcome
	ExperienceSystem.distribute(summary)
	summary.relics_secured.append_array(deployment.end_battle())
	swords.clear()  # swords nobody ended a turn on are lost
	for f in summary.styles_found:  # each unit keeps the styles it found
		var s := PartyRoster.style_from_key(f.key)
		if s != null:
			(f.unit as BattleUnit).data.learn_style(s.geometry, s.stance)
	if roster:
		roster.receive_relics(summary.relics_secured)
	if outcome == Outcome.WON and bag != null:  # war trophies: an item or two the beaten foes leave behind, into the party's bag
		var trophies := ItemCatalog.trophies(drop_rng, enemies.size())
		for id in trophies:
			bag.add(id, int(trophies[id]))
			summary.items_found[id] = int(summary.items_found.get(id, 0)) + int(trophies[id])
	return summary


# ---------- items (ConsumableItem from the party's bag; Nov 2026) ----------

## Hides `n` finds on free standing tiles at least `min_dist` tiles from every party unit (so they are worth walking to), each an item drawn by rarity.
## Returns the cells.
func hide_treasures(n: int, rng: RandomNumberGenerator, min_dist := 5) -> Array[Vector2i]:
	var party := all_units().filter(func(u): return u.team == 0)
	var cand: Array[Vector2i] = []
	for y in grid.depth:
		for x in grid.width:
			var c := Vector2i(x, y)
			if not grid.can_stand(c) or grid.is_occupied(c) or swords.has(c) or treasures.has(c):
				continue
			if party.any(func(u): return absi(u.cell.x - c.x) + absi(u.cell.y - c.y) < min_dist):
				continue
			cand.append(c)
	var out: Array[Vector2i] = []
	for k in n:
		if cand.is_empty():
			break
		var c: Vector2i = cand.pop_at(rng.randi_range(0, cand.size() - 1))
		var drawn := ItemCatalog.trophies(rng, 1)
		treasures[c] = drawn.keys()[0]
		out.append(c)
		cand = cand.filter(func(o): return absi(o.x - c.x) + absi(o.y - c.y) >= 4)  # spread them out
	return out


func _find_treasure(bu: BattleUnit) -> void:
	if bu.team != 0 or bu.is_down() or not treasures.has(bu.cell) or bag == null:
		return
	var c := bu.cell
	var it := ItemCatalog.get_item(treasures[c])
	treasures.erase(c)
	if it == null:
		return
	bag.add(it.id)
	summary.items_found[it.id] = int(summary.items_found.get(it.id, 0)) + 1
	treasure_found.emit(bu, c, it)


## Where `item` can be used from `bu`'s tile: within its reach (0 = only the user) and VERTICAL_REACH levels up or down. A handed item (no blast) needs a
## unit it works on there; a thrown one (blast) can be aimed at any tile in reach.
func item_reach(bu: BattleUnit, item: ConsumableItem) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := item.reach
	for dx in range(-r, r + 1):
		for dy in range(-r, r + 1):
			if absi(dx) + absi(dy) > r:
				continue
			var c := bu.cell + Vector2i(dx, dy)
			if not grid.in_bounds(c) or grid.is_void(c) or absf(grid.height(c) - grid.height(bu.cell)) > VERTICAL_REACH:
				continue
			if item.blast > 0 or _item_works_on(bu, item, grid.occupant(c)):
				out.append(c)
	return out


## Whether `item` does something to `o` used by `bu`: allies (its own side) for everything but DAMAGE, foes for DAMAGE; a knocked-out ally only for a
## revive; a cure only on someone with one of its ailments, a potion or an ether only on someone short of HP or SP.
func _item_works_on(bu: BattleUnit, item: ConsumableItem, o: Variant) -> bool:
	if not o is BattleUnit:
		return false
	var t: BattleUnit = o
	if t.fled:
		return false
	match item.effect:
		ConsumableItem.Effect.DAMAGE:
			return t.team != bu.team and not t.is_down()
		ConsumableItem.Effect.REVIVE:
			return t.team == bu.team and t.is_down()
		ConsumableItem.Effect.CURE:
			return t.team == bu.team and not t.is_down() and item.cures.any(func(s): return t.has_status(s))
		ConsumableItem.Effect.HEAL:
			return t.team == bu.team and not t.is_down() and t.hp < t.max_hp()  # never wasted on someone at full HP
		ConsumableItem.Effect.SP:
			return t.team == bu.team and not t.is_down() and t.sp < t.max_sp()
		_:
			return t.team == bu.team and not t.is_down() and (t.hp < t.max_hp() or t.sp < t.max_sp() or BattleUnit.NEGATIVE.any(func(s): return t.has_status(s)))


func _item_preview(bu: BattleUnit, action: BattleAction, aim: Vector2i) -> ActionResult:
	var item := action.item
	var r := ActionResult.new()
	r.action = action
	r.area = TargetArea.new()
	r.area.origin = bu.cell
	r.area.aim = aim
	r.area.tiles = [aim]
	if item.blast > 0:
		for c in SkillFx.blast_tiles(grid, aim, item.blast):
			r.area.tiles.append(c)
	for t in r.area.tiles:
		var o = grid.occupant(t)
		if not _item_works_on(bu, item, o):
			continue
		var target: BattleUnit = o
		var h := ActionResult.Hit.new()
		h.target = target
		h.tile = t
		h.heal = item.on_allies()
		match item.effect:
			ConsumableItem.Effect.HEAL:
				h.amount = mini(item.restore_for(target), target.max_hp() - target.hp)
			ConsumableItem.Effect.SP:
				h.notes.append("SP +%d" % mini(item.restore_for(target), target.max_sp() - target.sp))
			ConsumableItem.Effect.REVIVE:
				h.amount = maxi(1, target.max_hp() * item.percent / 100)
				h.revived = true
				h.notes.append("Revived")
			ConsumableItem.Effect.CURE:
				h.notes.append("Cured")
			ConsumableItem.Effect.ELIXIR:
				h.amount = target.max_hp() - target.hp
				h.notes.append("SP full")
			ConsumableItem.Effect.DAMAGE:
				h.amount = mini(item.amount, target.hp)
				h.knocked_out = h.amount >= target.hp
		r.hits.append(h)
	r.ok = not r.hits.is_empty()
	return r


## Uses one `action.item` from the bag on `aim` (action_error has passed): it never misses and is never critical; it takes the unit's action.
func _use_item(bu: BattleUnit, action: BattleAction, aim: Vector2i) -> ActionResult:
	var item := action.item
	var r := _item_preview(bu, action, aim)
	if r.hits.is_empty():
		return ActionResult.refused("no one it would help there" if item.on_allies() else "no foe there")
	bag.take(item.id)
	acted = true
	for h in r.hits:
		var t := h.target
		match item.effect:
			ConsumableItem.Effect.HEAL:
				if t.has_status(BattleUnit.CURSE):
					h.amount = h.amount / 2  # a cursed unit is healed by half
				t.hp += h.amount
			ConsumableItem.Effect.SP:
				t.sp = mini(t.max_sp(), t.sp + item.restore_for(t))
			ConsumableItem.Effect.REVIVE:
				t.hp = h.amount
				t.statuses.clear()
				t.buffs.clear()
				t.guarding = false
			ConsumableItem.Effect.CURE:
				for s in item.cures:
					t.statuses.erase(s)
			ConsumableItem.Effect.ELIXIR:
				t.hp = t.max_hp()
				t.sp = t.max_sp()
				for s in BattleUnit.NEGATIVE:
					t.statuses.erase(s)
			ConsumableItem.Effect.DAMAGE:
				t.hp -= h.amount
				if h.amount > 0:
					t.statuses.erase(BattleUnit.SLEEP)
	summary.add_action(bu, r)
	action_performed.emit(r)
	for h in r.hits:
		if h.knocked_out:
			unit_knocked_out.emit(h.target)
			_drop_sword(h.target)
	_check_outcome()
	return r


## The equipped relic that carried `skill` breaks (Relic Slot 1 or 2 of `bu`) because `bu` has mastered it. Returns it, or null when none carried it.
func _break_relic(bu: BattleUnit, skill: SkillData) -> RelicItem:
	var l := bu.data.loadout
	if l == null:
		return null
	for slot in [EquipmentLoadout.Slot.RELIC_SLOT_1, EquipmentLoadout.Slot.RELIC_SLOT_2]:
		var rel := l.get_slot(slot) as RelicItem
		if rel != null and rel.skill == skill:
			if slot == EquipmentLoadout.Slot.RELIC_SLOT_1:
				l.relic_slot_1 = null
			else:
				l.relic_slot_2 = null
			summary.relics_broken.append(rel)
			relic_broken.emit(bu, rel)
			return rel
	return null


## Every enemy that is knocked out, by any means (a hit, a status, a follow-up), leaves the party one relic with a random skill.
func _on_knocked_out(bu: BattleUnit) -> void:
	if bu == null or bu.team == 0 or not enemies.has(bu) or _dropped.has(bu):
		return
	_dropped[bu] = true
	var relic := RelicDrop.make(drop_chapter, drop_rng)
	summary.relics_secured.append(relic)
	relic_dropped.emit(relic, bu)


func _on_deployed(bu: BattleUnit) -> void:
	if started:
		turns.add(bu)


func _check_outcome() -> void:
	if outcome != Outcome.ONGOING:
		return
	var ours := deployment.field_units()
	if not ours.is_empty() and ours.all(func(u): return u.is_down()):
		outcome = Outcome.LOST
	elif not enemies.is_empty() and enemies.all(func(e): return e.is_down()):
		outcome = Outcome.WON
	if outcome != Outcome.ONGOING:
		battle_ended.emit(outcome)


## Orthogonal board direction from `a` toward `b` (the larger axis wins; ties go to x).
static func dir_toward(a: Vector2i, b: Vector2i) -> Vector2i:
	var d := b - a
	if d == Vector2i.ZERO:
		return Vector2i(0, 1)
	if absi(d.x) >= absi(d.y):
		return Vector2i(signi(d.x), 0)
	return Vector2i(0, signi(d.y))
