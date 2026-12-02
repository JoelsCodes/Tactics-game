class_name BattleSummary
extends RefCounted
## What happened in one battle, for the results screen. BattleController fills it in as the battle
## runs and completes it in finish(). Nothing here changes the game state; the lasting changes
## (skill levels, relics into the inventory) have already been applied.

## One unit's battle.
class UnitLine:
	var unit: BattleUnit
	var damage_dealt := 0
	var damage_taken := 0
	var healing_done := 0
	var knockouts := 0  ## enemies (or anyone) it knocked out
	var knocked_out := false  ## was down at the end
	var sp_spent := 0
	var skill_uses := {}  ## SkillData -> uses this battle
	var skill_levels := {}  ## SkillData -> levels gained this battle (0 -> 1 means learned)
	var turns := 0  ## turns it started (a unit with none did not take part)
	var exp_gained := 0  ## its share of the XP pool, given at the end of a victory
	var level_before := 0
	var level_after := 0
	var level_ups: Array[LevelUp] = []


var outcome := BattleController.Outcome.ONGOING
var turns := 0
var lines := {}  ## BattleUnit -> UnitLine
var items_found := {}  ## war trophies put into the party's bag after a win: item id -> how many (BattleController.finish)
var relics_secured: Array[RelicItem] = []  ## went into the permanent inventory
var relics_broken: Array[RelicItem] = []  ## equipped relics that broke because their holder mastered the skill they carried
var relics_lost: Array[RelicItem] = []  ## left on the field or failed the end-of-battle roll
var skills_learned: Array[SkillData] = []  ## reached level 1 this battle
var styles_found: Array = []  ## {"unit": BattleUnit, "key": style key (PartyRoster.style_key)} for each sword a unit ended a turn on that was new to it; added to the unit in finish
## Experience: defeated enemies add their exp_reward here during the fight; nobody gains XP until the
## end (ExperienceSystem.distribute, on victory).
var exp_pool := 0
var enemies_defeated := 0
var participants: Array[BattleUnit] = []  ## player-side units that took at least one turn
var exp_each := 0  ## the even share each participant received (0 unless won)
var exp_distributed := false
var exp_bonus := 0  ## the part of exp_pool that came from the battle's grade (BattleRating), already inside exp_pool
var chassis_learned: Array = []  ## passives and masteries learned in this battle: {name, passive} (ChassisField)
var bond_ups: Array = []  ## bonds that reached a new rank in this battle: {names: [a, b], rank} (Bonds.commit)
var rating: BattleRating  ## the battle's grade and feats, when the stage rated it (a victory)
## Skill training this battle: BattleUnit -> {SkillData -> [level before, points before, level now, points now]} (the results screen's skill bars).
var skill_progress := {}
var collection_have := 0  ## skills the party has mastered, of collection_total (set by the stage for the results screen)
var collection_total := 0
var new_best := false  ## the grade is this map's first or a better one (CampaignState.record_grade)
var exp_before := {}  ## BattleUnit -> [level, exp] before the XP was handed out (the results screen fills the bars from here)


func line(bu: BattleUnit) -> UnitLine:
	if not lines.has(bu):
		var l := UnitLine.new()
		l.unit = bu
		lines[bu] = l
	return lines[bu]


## Records one performed action.
func add_action(user: BattleUnit, r: ActionResult) -> void:
	var u := line(user)
	if r.action.skill != null and not r.skill_before.is_empty() and r.skill_after != r.skill_before:
		if not skill_progress.has(user):
			skill_progress[user] = {}
		var sp: Dictionary = skill_progress[user]
		if sp.has(r.action.skill):
			sp[r.action.skill] = [sp[r.action.skill][0], sp[r.action.skill][1], r.skill_after[0], r.skill_after[1]]
		else:
			sp[r.action.skill] = [r.skill_before[0], r.skill_before[1], r.skill_after[0], r.skill_after[1]]
	u.sp_spent += r.sp_spent
	if r.action.skill:
		u.skill_uses[r.action.skill] = u.skill_uses.get(r.action.skill, 0) + 1
		if r.skill_levels_gained > 0:
			var before: int = u.skill_levels.get(r.action.skill, 0)
			u.skill_levels[r.action.skill] = before + r.skill_levels_gained
			var tree := user.data.skill_tree
			if tree and tree.skill_level(r.action.skill) - r.skill_levels_gained == 0 and not skills_learned.has(r.action.skill):
				skills_learned.append(r.action.skill)
	for fu in r.followups:  # a pincer follow-up counts for the ally that struck it
		var fl := line(fu.unit)
		fl.damage_dealt += fu.hit.amount
		line(fu.hit.target).damage_taken += fu.hit.amount
		if fu.hit.knocked_out:
			fl.knockouts += 1
			if fu.hit.target.data is EnemyData:
				enemies_defeated += 1
				exp_pool += (fu.hit.target.data as EnemyData).exp_reward
	for h in r.hits:
		if h.heal:
			u.healing_done += h.amount
		else:
			u.damage_dealt += h.amount
			line(h.target).damage_taken += h.amount
			if h.knocked_out:
				u.knockouts += 1
				if h.target.data is EnemyData:
					enemies_defeated += 1
					exp_pool += (h.target.data as EnemyData).exp_reward


## One text line per unit, e.g. "Alaric: 24 dealt, 9 taken, 1 KO, Cinder Hymn +1 Lv".
func describe(bu: BattleUnit) -> String:
	var u := line(bu)
	var parts: Array[String] = ["%d dealt" % u.damage_dealt, "%d taken" % u.damage_taken]
	if u.healing_done:
		parts.append("%d healed" % u.healing_done)
	if u.knockouts:
		parts.append("%d KO" % u.knockouts)
	for s in u.skill_levels:
		parts.append("%s +%d Lv" % [s.display_name, u.skill_levels[s]])
	if u.exp_gained:
		parts.append("+%d XP" % u.exp_gained)
	if u.level_after > u.level_before:
		parts.append("Lv %d → %d" % [u.level_before, u.level_after])
	if u.knocked_out:
		parts.append("down")
	return "%s: %s" % [bu.data.display_name, ", ".join(parts)]
