class_name Skirmish
extends RefCounted
## The Proving Grounds (Claude, Nov 2026, for the owner's "smaller map class"; the place, its name and its fights are drafts the owner can rename or
## remove): three compact FFT-scale maps (samples/skirmish_1..3.json, tools/make_skirmish_maps.py, about 150 tiles against our chapters' 384) and the owner's
## 10x24 Sacred Canal Bridge (pg_6: samples/sacred_canal.json, SacredCanalScenery) and the owner's
## Claude's Hollowmark maps pg_7..pg_29 (HollowmarkScenery: the Drowned Reliquary, the Last Terrace Garden, three train maps, the Colosseum, the Orrery and
## four thug hideouts: the Rat's Wharf, the Crooked Cellar, Blackrock Quarry and the Crow's Roost; four foggy swamps: the Drowned Chapel, Hangman's Fen, the Stilt Hollows and the Sunken Causeway; the Bog Sanctum, the owner's swamp boss arena; four sky islands: the Broken Stair, the Windward Colonnade, the Sky Harbor and the Crystal Spire; the Ashen Throne and the Sundered Ward, two final boss arenas), and the owner's
## 11x11 Last Benediction cathedral (pg_4: samples/last_benediction.json, tools/make_last_benediction_map.py, drawn from a GLB by Board3D's scenery mode) to
## replay at any time once the base is open. No story: four of the Riverford Watch's kinds (EnemyKinds.KINDS) at the level the player picks, every
## map at five levels. What they give (XP, relics) is kept, like any replay.

const MAPS := {"map_1": "res://samples/map_1.json", "map_2": "res://samples/map_2.json", "map_3": "res://samples/map_3.json", "map_4": "res://samples/map_4.json", "map_5": "res://samples/map_5.json", "map_6": "res://samples/map_6.json", "map_7": "res://samples/map_7.json", "map_8": "res://samples/map_8.json", "map_9": "res://samples/map_9.json", "map_10": "res://samples/map_10.json", "map_11": "res://samples/map_11.json", "pg_1": "res://samples/skirmish_1.json", "pg_2": "res://samples/skirmish_2.json", "pg_3": "res://samples/skirmish_3.json", "pg_4": "res://samples/last_benediction.json", "pg_6": "res://samples/sacred_canal.json", "pg_7": "res://samples/sluice_vault.json", "pg_8": "res://samples/last_terrace_garden.json", "pg_9": "res://samples/passenger_car.json", "pg_10": "res://samples/dining_car.json", "pg_11": "res://samples/train_station.json", "pg_12": "res://samples/colosseum.json", "pg_13": "res://samples/star_gazer.json", "pg_14": "res://samples/rats_wharf.json", "pg_15": "res://samples/crooked_cellar.json", "pg_16": "res://samples/blackrock_quarry.json", "pg_17": "res://samples/crows_roost.json", "pg_18": "res://samples/drowned_chapel.json", "pg_19": "res://samples/hangmans_fen.json", "pg_20": "res://samples/stilt_hollows.json", "pg_21": "res://samples/sunken_causeway.json", "pg_22": "res://samples/bog_sanctum.json", "pg_23": "res://samples/broken_stair.json", "pg_24": "res://samples/windward_colonnade.json", "pg_25": "res://samples/sky_harbor.json", "pg_26": "res://samples/crystal_spire.json", "pg_27": "res://samples/ashen_throne.json", "pg_28": "res://samples/sundered_ward.json", "pg_29": "res://samples/unmade_reach.json"}
const NAMES := {"map_1": "Story's Beginning", "map_2": "Giltworks Alley", "map_3": "Guild Exchange Square", "map_4": "The Broken Aqueduct", "map_5": "Hollowmark Station", "map_6": "The Night Express", "map_7": "The Dining Car", "map_8": "The Rat's Wharf", "map_9": "The Crooked Cellar", "map_10": "Blackrock Quarry", "map_11": "The Crow's Roost", "pg_1": "Thistle Rise", "pg_2": "The Sunken Span", "pg_3": "Cinder Shrine", "pg_4": "The Last Benediction", "pg_6": "Sacred Canal Bridge", "pg_7": "The Drowned Reliquary", "pg_8": "The Last Terrace Garden", "pg_9": "The Night Express", "pg_10": "The Dining Car", "pg_11": "Hollowmark Station", "pg_12": "The Colosseum", "pg_13": "The Star-Watcher's Orrery", "pg_14": "The Rat's Wharf", "pg_15": "The Crooked Cellar", "pg_16": "Blackrock Quarry", "pg_17": "The Crow's Roost", "pg_18": "The Drowned Chapel", "pg_19": "Hangman's Fen", "pg_20": "The Stilt Hollows", "pg_21": "The Sunken Causeway", "pg_22": "The Bog Sanctum", "pg_23": "The Broken Stair", "pg_24": "The Windward Colonnade", "pg_25": "The Sky Harbor", "pg_26": "The Crystal Spire", "pg_27": "The Ashen Throne", "pg_28": "The Sundered Ward", "pg_29": "The Unmade Reach"}
## Shelved maps (not on the world map, not in MAPS): built and tested but put aside until their art is fixed. Emberwell Village (pg_5, the owner's burning village)
## waits for the owner to fix its white materials in Blender (Nov 2026). `setup` still builds them (tests, screenshots); `is_skirmish` and the world map do not list them.
## To bring one back: move its line into MAPS and NAMES and its place entry back into WorldData (see git history, "Emberwell Village").
const SHELVED := {"pg_5": "res://samples/emberwell_village.json"}
## A rank-and-file enemy's weapon (the heroes' are 8): four a side against five or six, the party has to hit harder than it is hit.
const ENEMY_WEAPON := 4
## The story's enemies keep up with the party (which gains about a level a map and grows 5% a level, while an enemy's own numbers do not grow):
## on story map N an enemy's HP, Attack, Defense, Magic and Resistance are this much higher for each map before it.
const STORY_GROWTH := 0.035
const LEVELS: Array[int] = [3, 10, 20, 35, 55]  ## the enemies' level for each of a map's levels (1-based)


static func is_skirmish(map_id: String) -> bool:
	return MAPS.has(map_id)


## The battle on `map_id` at level `level` (1-based, LEVELS).
static func setup(map_id: String, level: int) -> BattleSetup:
	var path: String = MAPS[map_id] if MAPS.has(map_id) else SHELVED[map_id]
	var sp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))["spawns"]
	var lv: int = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var s := BattleSetup.new()
	s.map_path = path
	s.king_cell = EnemyKinds.cell(sp["king"])
	s.captain_cell = EnemyKinds.cell(sp["captain"])
	var i := 0
	for e in sp["enemies"]:
		i += 1
		var foe := enemy(String(e["kind"]), map_id, i, lv, EnemyArts.tier_of(map_id, level))
		grow_for_story(foe.stats, map_id)
		thin_crowd(foe.stats, map_id, (sp["enemies"] as Array).size())
		s.enemies.append([foe, EnemyKinds.cell(e["at"])])
	s.objective = "Defeat every enemy"
	return s


## A crowd is weaker head by head: a story map with more than CROWD enemies (against a party of four) takes the extra share off each one's HP
## and CROWD_ATTACK of it off its blows, so a six-strong map is not a wall in the early story.
const CROWD := 5
const CROWD_ATTACK := 0.6


static func thin_crowd(stats: CharacterStats, map_id: String, count: int) -> void:
	if not map_id.begins_with("map_") or count <= CROWD:
		return
	var share := float(CROWD) / count
	stats.base_max_hp = maxi(25, roundi(stats.base_max_hp * share))
	stats.attack = maxi(1, roundi(stats.attack * (1.0 - (1.0 - share) * CROWD_ATTACK)))


static func grow_for_story(stats: CharacterStats, map_id: String) -> void:
	if not map_id.begins_with("map_"):
		return
	var k := 1.0 + STORY_GROWTH * maxi(0, int(map_id.trim_prefix("map_")) - 1)
	stats.base_max_hp = roundi(stats.base_max_hp * k)
	stats.attack = roundi(stats.attack * k)
	stats.defense = roundi(stats.defense * k)
	stats.magic = roundi(stats.magic * k)
	stats.resistance = roundi(stats.resistance * k)


## One of the Watch's kinds at `lv`, with its charged arts of `tier` (EnemyArts; 0: none).
static func enemy(kind: String, map_id: String, i: int, lv: int, tier := 0) -> EnemyData:
	var k: Dictionary = EnemyKinds.KINDS[kind]
	var e := EnemyData.new()
	e.id = StringName("%s_%s_%d" % [map_id, kind, i])
	e.display_name = k.name
	e.stats = EnemyKinds.stats(kind, lv)
	e.skills_only = true
	for sk in k.skills:
		var s := SkillLibrary.find(sk)
		if s != null:
			e.skills.append(s)
	if tier > 0:
		e.skills.append_array(EnemyArts.for_kind(kind, tier))
	e.exp_reward = int(k.exp)
	var style := WeaponStyle.new()
	style.geometry = TacticalMath.Geometry.ROOK
	var weapon := WeaponItem.new()
	weapon.base_power = ENEMY_WEAPON
	e.loadout = EquipmentLoadout.make(weapon, style)
	return e
