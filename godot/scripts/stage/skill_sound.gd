class_name SkillSound
extends RefCounted
## Which sounds an action makes (event names for CombatAudio). Every skill has its own voice, played as it starts, and a magic
## skill lands with its element's hit; what happens to each target (a status, a cure, a stat change) adds its own sound.
## The per-skill table is data/sound_map.json, written with the sounds themselves by tools/audio/forge_sfx.py. Presentation
## only: nothing here changes a rule.

const MAP_PATH := "res://data/sound_map.json"
const MAX_STATUS_SOUNDS := 2  ## per hit: more than two at once is noise
const ITEM_VOICE := {ConsumableItem.Effect.HEAL: "item_heal", ConsumableItem.Effect.SP: "item_sp", ConsumableItem.Effect.REVIVE: "item_revive",
	ConsumableItem.Effect.CURE: "item_cure", ConsumableItem.Effect.ELIXIR: "item_elixir", ConsumableItem.Effect.DAMAGE: "item_bomb"}
const STATUSES := ["burn", "poison", "root", "stun", "sleep", "silence", "mild_blind", "blind", "exposed", "marked", "atk_down", "slowed",
	"haste", "ward", "regen", "confuse", "berserk", "doom", "curse"]
const NOTE_EVENTS := {"Resisted": "st_resist", "Cleansed": "st_cleanse", "Cured": "st_cleanse", "Guarding": "st_guard", "Delayed": "st_delay",
	"Hastened": "st_rush", "Full heal": "heal_big", "Half HP taken": "st_recoil", "SP full": "st_sp_give"}
## The ground notes of TerrainRules ("Water +25%") are not stat changes.
const TERRAIN_NAMES := ["Water", "Snow", "Sand", "Cinder"]
## Footsteps by the map's terrain code (Terrain.LOOK); anything else is stone.
const GROUND := {"g": "grass", "t": "grass", "k": "grass", "d": "dirt", "m": "dirt", "a": "sand", "n": "snow", "c": "cinder",
	"l": "cinder", "w": "water", "W": "water", "b": "wood"}

static var _skills := {}
static var _loaded := false


static func table() -> Dictionary:
	if not _loaded:
		_loaded = true
		var f := FileAccess.open(MAP_PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		_skills = (parsed as Dictionary).get("skills", {}) if parsed is Dictionary else {}
	return _skills


static func entry(a: BattleAction) -> Dictionary:
	if a == null or a.skill == null:
		return {}
	var found: Dictionary = table().get(a.skill.display_name, {})
	if not found.is_empty() or a.skill.is_physical():
		return found
	var look := SkillLook.art(a.skill)  # a skill made after the table: its element's cast and hit
	return {} if look == "" else {"voice": "cast_" + look, "hit": "hit_" + look, "fly": "fly_" + look, "tier": 0}


## The sound an action opens with: the skill's own voice, an item's, or "" (a basic attack keeps its weapon's swing).
static func voice(a: BattleAction) -> String:
	if a != null and a.item != null:
		return String(ITEM_VOICE.get(a.item.effect, "item_heal"))
	return String(entry(a).get("voice", ""))


## A magic skill's impact (its element, bigger from rank A), "" for physical ones (their weapon's impact plays).
static func hit(a: BattleAction) -> String:
	if a != null and a.item != null:
		return "hit_fire" if a.item.effect == ConsumableItem.Effect.DAMAGE else ""
	return String(entry(a).get("hit", ""))


## The sound of its projectile in flight, "" when it has none of its own.
static func flight(a: BattleAction) -> String:
	return String(entry(a).get("fly", ""))


static func tier(a: BattleAction) -> int:
	return int(entry(a).get("tier", 0))


static func heal(a: BattleAction) -> String:
	return "heal_big" if tier(a) >= 2 else "heal"


## The sounds of what a hit did besides its damage, from the notes the rules wrote on it (ActionResult.Hit.notes).
static func note_events(notes: Array) -> Array[String]:
	var out: Array[String] = []
	for n in notes:
		var e := event_for_note(String(n))
		if e != "" and not out.has(e) and out.size() < MAX_STATUS_SOUNDS:
			out.append(e)
	return out


## Everything a landed hit should be heard doing besides its impact: the notes' sounds, plus what a physical skill does
## without writing a note (its status, its slow) and being dragged or traded places.
static func hit_events(a: BattleAction, h: ActionResult.Hit) -> Array[String]:
	var out := note_events(h.notes)
	var s: SkillData = a.skill if a != null else null
	if s == null or h.missed or h.heal:
		return out
	var more: Array[String] = []
	if s.status != "" and STATUSES.has(s.status) and h.target != null and h.target.has_status(s.status):
		more.append("st_" + s.status)
	if s.slow > 0:
		more.append("st_slowed")
	if s.fx.has("pull"):
		more.append("st_pull")
	if s.fx.has("swap"):
		more.append("st_swap")
	for e in more:
		if not out.has(e) and out.size() < MAX_STATUS_SOUNDS:
			out.append(e)
	return out


static func event_for_note(note: String) -> String:
	if note.begins_with("User: "):
		return "st_recoil" if note.ends_with("Recoil") else ""
	if NOTE_EVENTS.has(note):
		return NOTE_EVENTS[note]
	for s in STATUSES:
		if note == SkillFx.status_label(s):
			return "st_" + s
	if note.ends_with(" cured"):
		return "st_cleanse"
	if note.begins_with("Drained"):
		return "st_drain_life"
	if note.ends_with(" SP"):
		return "st_sp_drain" if note.begins_with("-") else "st_sp_give"
	if note.begins_with("SP +"):
		return "st_sp_give"
	if note.ends_with("%") and not TERRAIN_NAMES.any(func(t): return note.begins_with(t + " ")):  # a stat, not the ground's bonus
		return "st_buff_up" if note.contains(" +") else ("st_buff_down" if note.contains(" -") else "")
	return ""


## The sound of a note written when a turn ends (poison is shown apart: "tick_poison").
static func tick_event(note: String) -> String:
	if note.begins_with("Doom"):
		return "st_doom"
	if note.begins_with("Regen"):
		return "tick_regen"
	if note.begins_with("Flames"):
		return "fire_burn_step"
	if note.begins_with("Burn") or note.begins_with("Cinder") or note.begins_with("Fire"):
		return "tick_burn"
	return ""


static func step(grid: TacticalGrid, c: Vector2i) -> String:
	var g: String = GROUND.get(grid.terrain(c), "") if grid != null else ""
	return "step" if g == "" else "step_" + g
