class_name RealtimeRules
extends RefCounted
## The rules of the real-time turn experiment (owner, Nov 27 2026; design in docs/REALTIME_BATTLE_OVERHAUL.md). Only numbers and pure
## functions live here, so the stage (RealtimeBurst) and the rules (BattleController) agree and the tests can read them.
##
## The turn order is the usual CT timeline. Inside a turn the acting unit gets a burst: BURST_SECONDS of real time (frozen while a menu is
## open) and runs freely until it ends: there is no stamina (owner, Nov 28 2026). Speed sets how fast it runs. Strong spells are charged: they
## wait CHARGE_SECONDS of burst time (anyone's) or until their caster's next turn, whichever comes first. Units not acting turn toward a
## unit running near them at their turn rate, guard by direction (no hit chance: FRONT_GUARD...) and react with Counter.

## Seconds of free movement in a turn. The F9 key cycles BURST_CHOICES (a calmer pace); saved for the session only.
const BURST_CHOICES: Array[float] = [6.0, 8.0, 10.0]
static var burst_seconds := 6.0

## Haste and Slowed squeeze or stretch the clock itself (owner, Nov 28 2026): against a plain unit's 6 s, a hasted unit has 8.5 s and a slowed
## one 3.5 s (both at once cancel out). With F9's longer turns they scale in the same shares. They still move the turn order through Speed,
## but no longer change how fast a unit runs a tile.
const HASTE_SECONDS := 8.5
const SLOW_SECONDS := 3.5
const BASE_SECONDS := 6.0

## A confused or berserk party unit sprints at the nearest target by itself; holding a direction bends its run by at most NUDGE_MAX degrees.
## The bend builds (and falls away) at NUDGE_RATE degrees a second, so the stick has to be fought for.
const NUDGE_MAX := 55.0
const NUDGE_RATE := 150.0

## At average Speed one tile takes this long (owner: 0.5 s).
const SECONDS_PER_TILE := 0.5
const AVERAGE_SPEED := 6.0  ## CharacterStats.speed starts at 6
const FASTEST_TILE := 0.25  ## nobody runs a tile faster than this...
const SLOWEST_TILE := 0.9  ## ...or slower than this

## Climbing a level (a vault) takes this many extra tiles' time.
const VAULT_COST := 1

## The computer's units take this share of a player's time per tile (owner, Nov 28 2026: "make the ai run faster"): 0.3 s at average Speed.
## How far they go is unchanged (run_tiles); a charge's countdown stays in real seconds, so they cover more ground before it lands.
const AI_PACE := 0.6

## Turn rate (degrees a second) of a unit tracking a runner: Speed-based, so heavy, slow units are easy to get round.
const TURN_RATE_AT_AVERAGE := 200.0
const TURN_RATE_MIN := 90.0
const TURN_RATE_MAX := 330.0

## FRONT within this many degrees of where a unit looks, BACK within it of the opposite way, SIDE between.
const FRONT_HALF_ANGLE := 45.0

## No hit chance in a real-time battle (owner, Nov 27 2026: "remove hit chance and instead add damage reduction per direction"): every blow
## lands, and the target's guard cuts it by where the attacker stands. A unit that cannot react (asleep, stunned) guards nothing.
const FRONT_GUARD := 30  ## percent of the damage a target turns aside when struck from the front
const SIDE_GUARD := 15
const BACK_GUARD := 0
## What used to move the hit chance now moves the damage: height (2 or more levels apart) 5% a level up to 10%, a blinded attacker deals 30% less
## (mildly blinded 15%), a marked target takes 10% more from physical blows.
const HEIGHT_DAMAGE := 5
const BLIND_DAMAGE := 30
const MILD_BLIND_DAMAGE := 15
const MARK_DAMAGE := 10

## Reactions (until a unit's next turn).
const COUNTER_PERCENT := 75  ## of the counter-attacker's basic attack

## Every battle on screen uses the real-time turns (owner, Nov 29 2026: "add the battle we've been working on to the main game so it's all one
## thing"). false brings back the classic turns, except where a setup asks for real time (BattleSetup.realtime).
static var on_for_all := true
## Tests and tools may force it on for any battle.
static var force := false


static func enabled(setup: BattleSetup) -> bool:
	return force or on_for_all or (setup != null and setup.realtime)


## Next burst length (F9), wrapping round.
static func cycle_burst() -> float:
	var i := BURST_CHOICES.find(burst_seconds)
	burst_seconds = BURST_CHOICES[(i + 1) % BURST_CHOICES.size()]
	return burst_seconds


## Seconds `bu` takes to run one tile: 0.5 at average Speed, less when faster (Haste and buffs count through `stat`).
static func seconds_per_tile(bu: BattleUnit) -> float:
	var spd := float(maxi(1, bu.pace_speed()))  # Haste and Slowed are not in it: they change the clock (clock_seconds)
	return clampf(SECONDS_PER_TILE * AVERAGE_SPEED / spd, FASTEST_TILE, SLOWEST_TILE)


## How long `bu`'s clock runs this turn.
static func clock_seconds(bu: BattleUnit) -> float:
	var hasted := bu.has_status(BattleUnit.HASTE)
	var slowed := bu.has_status(BattleUnit.SLOWED)
	if hasted == slowed:
		return burst_seconds
	return burst_seconds * (HASTE_SECONDS if hasted else SLOW_SECONDS) / BASE_SECONDS


## The bend (radians, clockwise positive on the board) of an automatic run after `delta` seconds: it moves toward what the stick asks, at
## most NUDGE_MAX either way. `auto` is where the unit would run by itself, `stick` the held direction (both board vectors; zero: no stick).
static func nudge(bend: float, auto: Vector2, stick: Vector2, delta: float) -> float:
	var want := 0.0
	if stick != Vector2.ZERO and auto != Vector2.ZERO:
		want = clampf(auto.angle_to(stick), -deg_to_rad(NUDGE_MAX), deg_to_rad(NUDGE_MAX))
	return move_toward(bend, want, deg_to_rad(NUDGE_RATE) * delta)


## How many open-ground tiles `bu` can run in one turn's clock (the reach the enemy planner and the threat view use).
static func run_tiles(bu: BattleUnit) -> int:
	return int(clock_seconds(bu) / seconds_per_tile(bu) + 0.001)


## Degrees a second `bu` can turn while tracking a runner.
static func turn_rate(bu: BattleUnit) -> float:
	var spd := float(maxi(1, bu.stat(StatModifier.Stat.SPEED)))
	return clampf(TURN_RATE_AT_AVERAGE * spd / AVERAGE_SPEED, TURN_RATE_MIN, TURN_RATE_MAX)


## Whether a skill is charged (a countdown over the caster, the area marked) when cast in a real-time battle: the strong elemental and void
## spells (rank B and up) and any skill already marked "telegraph". Heals, buffs and status skills go off at once.
static func charges(skill: SkillData) -> bool:
	if skill == null:
		return false
	if SkillFx.flag(skill, "telegraph") or float(skill.fx.get("charge", 0.0)) > 0.0:
		return true
	if SupportRules.is_support(skill):
		return false
	if not skill.category in [Proficiency.Category.ELEMENTAL, Proficiency.Category.VOID]:
		return false
	return skill.rank >= SkillData.Rank.B


## How long a charged skill waits, in seconds of burst time.
static func charge_seconds(skill: SkillData) -> float:
	if skill == null:
		return 4.5
	if float(skill.fx.get("charge", 0.0)) > 0.0:  # a skill's own charge time (fx "charge": seconds)
		return float(skill.fx["charge"])
	match skill.rank:
		SkillData.Rank.S:
			return 6.0
		SkillData.Rank.A:
			return 4.5
		SkillData.Rank.B:
			return 3.0
	return 4.5


## The percent of a blow a target turns aside from this angle (FRONT_GUARD...), or 0 when it cannot react.
static func guard_percent(angle: BattleController.Angle, can: bool) -> int:
	if not can:
		return 0
	match angle:
		BattleController.Angle.FRONT:
			return FRONT_GUARD
		BattleController.Angle.SIDE:
			return SIDE_GUARD
	return BACK_GUARD


## The percent of its damage `bu`'s blow on `target` does: the target's guard by direction, height, blindness and a mark. At least 10.
static func damage_percent(grid: TacticalGrid, bu: BattleUnit, target: BattleUnit, action: BattleAction) -> int:
	if target == bu:
		return 100
	var pct := 100 - guard_percent(BattleController.angle_of(bu, target), can_react(target))
	var dh := grid.height(bu.cell) - grid.height(target.cell)
	if absf(dh) >= BattleController.HEIGHT_MIN:
		pct += int(clampf(dh * HEIGHT_DAMAGE, -2.0 * HEIGHT_DAMAGE, 2.0 * HEIGHT_DAMAGE))
	if bu.has_status(BattleUnit.BLIND):
		pct -= BLIND_DAMAGE
	elif bu.has_status(BattleUnit.MILD_BLIND):
		pct -= MILD_BLIND_DAMAGE
	if target.has_status(BattleUnit.MARKED) and action != null and action.category() == Proficiency.Category.PHYSICAL:
		pct += MARK_DAMAGE
	return maxi(pct, 10)


## The reactions a unit has until its next turn. Everyone guards by direction; Counter comes with a Physical rank of B or better
## (a stand-in until reactions can be equipped).
static func reactions(bu: BattleUnit) -> Array[String]:
	var out: Array[String] = ["guard"]
	if bu.data != null and bu.data.stats != null and bu.data.stats.chassis != null:  # a chassis: the equipped reaction decides (Chassis)
		if ChassisField.counter_percent(bu) > 0:
			out.append("counter")
		return out
	var rank := TacticalMath.Rank.C
	if bu.data != null and bu.data.stats != null:
		rank = bu.data.stats.rank_of(Proficiency.Category.PHYSICAL)
	if rank <= TacticalMath.Rank.B:
		out.append("counter")
	return out


static func has_reaction(bu: BattleUnit, what: String) -> bool:
	return reactions(bu).has(what)


## The story's objects (EnemyData.behavior): they never turn, guard or strike back.
const OBJECTS: Array[String] = ["device", "standard", "memorial"]


## A unit that can react right now: standing, on the field, awake, not stunned and not one of the story's objects.
static func can_react(bu: BattleUnit) -> bool:
	if bu != null and bu.data is EnemyData and OBJECTS.has((bu.data as EnemyData).behavior):
		return false
	return bu != null and bu.on_field and not bu.is_down() and not bu.fled and not bu.loses_turn()


## Where `bu` looks as a unit vector on the board (x, y): its tracked look, or its facing.
static func look_of(bu: BattleUnit) -> Vector2:
	if bu.look != Vector2.ZERO:
		return bu.look.normalized()
	return Vector2(bu.facing).normalized()


## FRONT / SIDE / BACK of an attacker standing at `from` against a target at `at` looking `look` (board vectors).
static func angle_from(from: Vector2, at: Vector2, look: Vector2) -> BattleController.Angle:
	var d := from - at
	if d.length_squared() < 0.0001 or look == Vector2.ZERO:
		return BattleController.Angle.SIDE
	var c := d.normalized().dot(look.normalized())
	var lim := cos(deg_to_rad(FRONT_HALF_ANGLE))
	if c > lim + 0.0001:
		return BattleController.Angle.FRONT
	if c < -lim - 0.0001:
		return BattleController.Angle.BACK
	return BattleController.Angle.SIDE


## The four-way facing nearest a look vector.
static func snap(look: Vector2) -> Vector2i:
	if look == Vector2.ZERO:
		return Vector2i(0, 1)
	if absf(look.x) >= absf(look.y):
		return Vector2i(signi(int(signf(look.x))), 0)
	return Vector2i(0, int(signf(look.y)))


## Turns `look` toward `want` by at most `max_deg` degrees; both board vectors. Returns the new unit vector.
static func turn_toward(look: Vector2, want: Vector2, max_deg: float) -> Vector2:
	if want == Vector2.ZERO:
		return look
	if look == Vector2.ZERO:
		return want.normalized()
	var a := look.angle()
	var diff := wrapf(want.angle() - a, -PI, PI)
	var step := clampf(diff, -deg_to_rad(max_deg), deg_to_rad(max_deg))
	return Vector2.from_angle(a + step)
