class_name ActionResult
extends RefCounted
## What an action did (or would do, for a preview).

## One unit's share of an action.
class Hit:
	var target: BattleUnit
	var tile: Vector2i
	var amount := 0  ## HP lost (damage) or gained (heal)
	var heal := false
	var knocked_out := false
	var missed := false  ## rolled a miss: nothing lands on this target
	var resisted := false  ## the miss was a status skill shrugged off (shown as "Resisted"); presentation only
	var blocked := false  ## the target was guarding (Defend) and took reduced damage; presentation only
	var parried := false  ## real-time battles: the target parried a melee blow from the front (a miss shown as "Parry!")
	var crit := false  ## a critical blow (BattleController.crit_percent_for): 1.5x damage
	var crit_percent := 0.0  ## the chance this hit had to be critical, as shown in a forecast
	var revived := false  ## an item (Phoenix Down) brought the knocked-out target back
	var notes: Array[String] = []  ## what else happened to the target (a cure, poison, a buff), shown on screen
	var terrain_note := ""  ## the ground under the target changed the amount ("Water +25%", TerrainRules); shown in the forecast


## A follow-up basic attack by an ally on the far side of the target (BattleController.flank_followups).
class FollowUp:
	var unit: BattleUnit
	var hit: Hit
	var label := ""  ## what to call it on screen ("" = "Follow-up!"; real-time reactions: "Counter!", "First Strike!")


var ok := false
var error := ""  ## why it was refused
var action: BattleAction
var area: TargetArea
var sp_spent := 0
var hits: Array[Hit] = []
var skill_levels_gained := 0
var skill_learned: SkillData  ## the user took this skill from level 0 to 1: it is learned for good
var relic_broken: RelicItem  ## the equipped relic that carried it broke when it was learned
var followups: Array[FollowUp] = []  ## pincer follow-ups, applied after the hits
## The user's level and bar points for the skill it used, before and after this use ([level, progress]); empty when the use trained nothing.
var skill_before: Array = []
var skill_after: Array = []
var surged := false  ## the action spent a Surge (BattleController.surge_unit): every damaging hit was a sure critical
var pushed: Array[Dictionary] = []  ## units moved back by the action: {unit, from, to}


static func refused(why: String) -> ActionResult:
	var r := ActionResult.new()
	r.error = why
	return r


func hit_on(bu: BattleUnit) -> Hit:
	for h in hits:
		if h.target == bu:
			return h
	return null
