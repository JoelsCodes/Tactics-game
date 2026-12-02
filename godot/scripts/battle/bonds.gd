class_name Bonds
extends RefCounted
## Bonds between the party's members (owner, Dec 2026: "ranks up in battle anytime you step next to them ... we don't want a system that
## involves gifts"). A bond grows only by fighting together, never by giving things:
##
##   side by side   +1 for each ally standing beside a unit (the four tiles round it) when its turn ends
##   tending        +2 when one heals, cures or strengthens the other (a support skill or a healing item on it)
##   pincer         +2 when one joins the other's attack from the far side of the foe (a follow-up)
##   won together   +3 at a victory for every pair that earned something in it
## A pair earns at most PER_BATTLE in one battle, so one long fight cannot carry a bond all the way.
##
## Ranks: C, B, A, S at RANK_AT points. A bond is worth something in battle: a unit beside a bonded ally deals BOOST_PER_RANK percent more
## damage per rank of their bond (the best bond beside it counts, they do not add up: C +3%, B +6%, A +9%, S +12%). It shows in the damage
## forecast ("Side by side, Bond B +6%"). The points are saved in the campaign (CampaignState.bonds); a rank reached is announced on the
## results screen (and is where a bond scene between the two would go, once the story has them).
##
## One Bonds lives for a battle (BattleStage makes it from the campaign's points and hands it to the BattleController); `commit` writes what
## was earned back into the campaign when the battle is over. A lost battle gives everything back (the stage restores the save), bonds too.

const RANKS := ["", "C", "B", "A", "S"]
const RANK_AT := [0, 8, 20, 36, 56]  ## points for each rank
const BOOST_PER_RANK := 3  ## damage percent per rank, beside the partner
const PER_BATTLE := 12  ## the most one pair can earn in one battle (the victory's share included)
const SIDE := 1
const TEND := 2
const PINCER := 2
const WON := 3

var battle: BattleController
var points := {}  ## pair key -> points before this battle (the campaign's)
var gained := {}  ## pair key -> points earned in this battle
var names := {}  ## pair key -> [name, name], for the results


func _init(b: BattleController = null, saved: Dictionary = {}) -> void:
	battle = b
	points = saved.duplicate()
	if battle != null:
		battle.bonds = self
		battle.turn_ended.connect(_on_turn_ended)
		battle.action_performed.connect(_on_action)


# ---------- rules (pure) ----------

## A member's name in the bond table: its id, or its name when it has none. "" for anyone outside the party.
static func who(bu: BattleUnit) -> String:
	if bu == null or bu.team != 0 or bu.data == null:
		return ""
	return String(bu.data.id) if String(bu.data.id) != "" else bu.data.display_name


## The table's key for a pair (the same either way round).
static func key(a: String, b: String) -> String:
	return "%s|%s" % [a, b] if a < b else "%s|%s" % [b, a]


static func rank_of(p: int) -> int:
	var r := 0
	for i in RANK_AT.size():
		if p >= RANK_AT[i]:
			r = i
	return r


static func rank_name(p: int) -> String:
	return RANKS[rank_of(p)]


## Points still needed for the next rank (0 at S).
static func to_next(p: int) -> int:
	var r := rank_of(p)
	return 0 if r >= RANK_AT.size() - 1 else RANK_AT[r + 1] - p


# ---------- in battle ----------

func total(k: String) -> int:
	return int(points.get(k, 0)) + int(gained.get(k, 0))


## The allies beside `bu` (alive, in the party).
func beside(bu: BattleUnit) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	if battle == null or who(bu) == "":
		return out
	for c in battle.grid.neighbors4(bu.cell):
		var o = battle.grid.occupant(c)
		if o is BattleUnit and o != bu and not o.is_down() and who(o) != "":
			out.append(o)
	return out


## The best bond rank between `bu` and an ally beside it (0 when none), and that ally.
func best_beside(bu: BattleUnit) -> Array:  # [rank, BattleUnit or null]
	var best := 0
	var mate: BattleUnit = null
	for o in beside(bu):
		var r := rank_of(int(points.get(key(who(bu), who(o)), 0)))  # what the bond was when the battle began: it is not raised mid-fight
		if r > best:
			best = r
			mate = o
	return [best, mate]


## The damage percent `bu` gains from a bonded ally beside it (0 when none).
func bonus_percent(bu: BattleUnit) -> int:
	return int(best_beside(bu)[0]) * BOOST_PER_RANK


## `amount` with the bond's boost.
func boost(bu: BattleUnit, amount: int) -> int:
	var pct := bonus_percent(bu)
	return amount if pct <= 0 or amount <= 0 else amount * (100 + pct) / 100


func earn(a: BattleUnit, b: BattleUnit, n: int) -> int:
	var wa := who(a)
	var wb := who(b)
	if wa == "" or wb == "" or wa == wb or n <= 0:
		return 0
	for u in [a, b]:  # Rally Cry (a chassis passive)
		for p in ChassisField.with_key(u, "bond_plus"):
			n += int(p.bond_plus)
	var k := key(wa, wb)
	var room := PER_BATTLE - int(gained.get(k, 0))
	var add := mini(n, maxi(0, room))
	if add > 0:
		gained[k] = int(gained.get(k, 0)) + add
		names[k] = [a.data.display_name, b.data.display_name] if wa < wb else [b.data.display_name, a.data.display_name]
	return add


func _on_turn_ended(bu: BattleUnit) -> void:
	if bu.is_down():
		return
	for o in beside(bu):
		earn(bu, o, SIDE)


func _on_action(r: ActionResult) -> void:
	var user := battle.current
	if user == null or r == null or not r.ok:
		return
	for h in r.hits:
		if h.target != user and h.target != null and h.target.team == user.team and not h.missed:
			earn(user, h.target, TEND * (2 if ChassisField.has(user, "tend_double") else 1))  # a heal, a cure, a blessing (SupportRules, items); Tend Bond doubles it
	for f in r.followups:
		if f.unit != null and f.unit != user and f.unit.team == user.team:
			earn(user, f.unit, PINCER)


## The battle is over: a victory adds its share to every pair that earned something, then the points go into `campaign`.
## Returns the ranks reached: [{names: [a, b], rank: "B"}], in the order the pairs were met.
func commit(campaign: CampaignState, won: bool) -> Array:
	var ups := []
	if won:
		for k in gained.keys():
			gained[k] = mini(PER_BATTLE, int(gained[k]) + WON)
	for k in gained.keys():
		var before := int(campaign.bonds.get(k, 0))
		var after := before + int(gained[k])
		campaign.bonds[k] = after
		if rank_of(after) > rank_of(before):
			ups.append({"names": names.get(k, k.split("|")), "rank": rank_name(after)})
	return ups
