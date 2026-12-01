class_name CampaignState
extends RefCounted
## Lifetime campaign tracking, saved with the game.

const COUNTERS: Array[String] = [
	"battles_fought", "battles_won", "battles_lost",
	"relics_secured", "relics_lost", "skills_learned",
]

var battles_fought := 0  ## every finished battle, including ones ended early
var battles_won := 0
var battles_lost := 0
var relics_secured := 0  ## relics that reached the permanent inventory
var relics_lost := 0
var skills_learned := 0  ## skills taken to level 1
var missions_completed: Array[StringName] = []
## World map progress (see WorldData): the places the story has unlocked, and the maps whose story mission has been played
## (cleared) once. A map is locked until then; replaying one unlocks nothing.
var areas_unlocked: Array[StringName] = []
var maps_cleared: Array[StringName] = []
## The best grade earned on each map (map id -> "S", "A", "B", "C" or "D": see BattleRating). A replay can raise it, never lower it.
## Saved (SaveCodec); old saves have none.
var best_grades := {}
## The Skill Journal: every skill someone mastered (reached level 1), in the order it happened: {skill, who, source, place, battle}.
## `source` says where it came from ("the relic X" that carried it, or "practice"), `place` the map's name, `battle` the
## campaign's battle count at the time. Saved (SaveCodec); old saves have none.
var skill_journal: Array[Dictionary] = []
## Bonds between the party's members, earned by fighting side by side (Bonds): pair key ("a|b", Bonds.key) -> points. Saved; old saves have none.
var bonds := {}
## The codex (Codex): every enemy kind met, by sheet id -> {name, seen, defeated, first (the map's name)}. Saved; old saves have none.
var codex_foes := {}


## Writes a mastered skill into the journal (once per unit and skill).
func record_skill(skill_name: String, who: String, source: String, place: String) -> bool:
	if skill_name == "" or who == "":
		return false
	for e in skill_journal:
		if e.skill == skill_name and e.who == who:
			return false
	skill_journal.append({"skill": skill_name, "who": who, "source": source, "place": place, "battle": battles_fought + 1})
	return true


## Records a won battle's grade on a map. Returns true when it is that map's first grade or a better one.
func record_grade(map_id: String, grade: String) -> bool:
	if map_id == "" or grade == "" or BattleRating.ORDER.find(grade) < 0:
		return false
	var old := String(best_grades.get(map_id, ""))
	if old != "" and not BattleRating.better(grade, old):
		return false
	best_grades[map_id] = grade
	return true


func best_grade(map_id: String) -> String:
	return String(best_grades.get(map_id, ""))


## Adds one finished battle (see BattleController.finish). A mission is completed only by a win.
func record_battle(summary: BattleSummary, mission_id: StringName = &"") -> void:
	battles_fought += 1
	match summary.outcome:
		BattleController.Outcome.WON:
			battles_won += 1
			if mission_id != &"" and not missions_completed.has(mission_id):
				missions_completed.append(mission_id)
		BattleController.Outcome.LOST:
			battles_lost += 1
	relics_secured += summary.relics_secured.size()
	relics_lost += summary.relics_lost.size()
	skills_learned += summary.skills_learned.size()


func is_completed(mission_id: StringName) -> bool:
	return missions_completed.has(mission_id)


## Places that open together with another (no story of their own): the Proving Grounds open with the base.
const OPEN_WITH := {&"proving": &"base"}


func is_area_unlocked(id: StringName) -> bool:
	return areas_unlocked.has(id) or (OPEN_WITH.has(id) and areas_unlocked.has(OPEN_WITH[id]))


## Opens a place on the world map (the story does this, one at a time). Returns true when it was new.
func unlock_area(id: StringName) -> bool:
	if areas_unlocked.has(id):
		return false
	areas_unlocked.append(id)
	return true


## A map's story mission was won: the map opens on the world map for replays. Returns true when it was new.
func mark_cleared(map_id: String) -> bool:
	if maps_cleared.has(StringName(map_id)):
		return false
	maps_cleared.append(StringName(map_id))
	return true


func is_map_cleared(map_id: String) -> bool:
	return maps_cleared.has(StringName(map_id))
