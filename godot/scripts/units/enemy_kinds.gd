class_name EnemyKinds
extends RefCounted
## The kinds of enemy a battle can be built from: base stats and the rank E skills each one uses. The sheet is found by the display name
## (UnitLook.ENEMY_CHARACTERS). hp/atk/def/mag/res/spd/will/move/jump are the stats before the level's 2% a level on HP and SP.

const KINDS := {
	"hound": {"name": "Rot-Hound", "hp": 25, "atk": 6, "def": 2, "mag": 0, "res": 2, "spd": 8, "will": 6, "move": 5, "jump": 3, "exp": 22,
		"skills": ["Hamstring Cut"]},
	"alpha": {"name": "Rot-Hound Alpha", "hp": 38, "atk": 7, "def": 4, "mag": 0, "res": 3, "spd": 7, "will": 8, "move": 5, "jump": 3, "exp": 40,
		"skills": ["Hamstring Cut", "Crescent Strike"]},
	"slime": {"name": "Sewer Slime", "hp": 40, "atk": 4, "def": 6, "mag": 2, "res": 1, "spd": 3, "will": 6, "move": 3, "jump": 1, "exp": 24,
		"skills": ["Grip Loosen"]},
	"watchman": {"name": "Town Watchman", "hp": 34, "atk": 6, "def": 6, "mag": 0, "res": 3, "spd": 4, "will": 6, "move": 4, "jump": 2, "exp": 30,
		"skills": ["Shield Prod", "Quick Jab"]},
	"scout": {"name": "Watch Scout", "hp": 25, "atk": 7, "def": 3, "mag": 0, "res": 3, "spd": 8, "will": 8, "move": 5, "jump": 3, "exp": 32,
		"skills": ["Feinting Lunge", "Dirty Sand Kick", "Step-Aside Strike"]},
	"brute": {"name": "Watch Sergeant", "hp": 48, "atk": 8, "def": 7, "mag": 0, "res": 3, "spd": 3, "will": 6, "move": 3, "jump": 1, "exp": 55,
		"skills": ["Shield Prod", "Grip Loosen"]},
	# new enemy types (owner's sheets, Nov 2026): a mushroom that sneezes sparks and spits poison, a crab in a rusted shell
	"sporecap": {"name": "Spore Cap", "hp": 30, "atk": 3, "def": 4, "mag": 6, "res": 4, "spd": 4, "will": 8, "move": 3, "jump": 1, "exp": 28,
		"skills": ["Spark Sneeze", "Itch Powder", "Poison Spit"]},
	"rustcrab": {"name": "Rustshell Crab", "hp": 40, "atk": 6, "def": 8, "mag": 0, "res": 3, "spd": 3, "will": 6, "move": 3, "jump": 1, "exp": 40,
		"skills": ["Shield Prod", "Grip Loosen", "Cripple"]},
	"squire": {"name": "Ashen Squire", "hp": 32, "atk": 6, "def": 5, "mag": 0, "res": 3, "spd": 5, "will": 6, "move": 4, "jump": 2, "exp": 30,
		"skills": ["Quick Jab", "Crescent Strike"]},
	"aide": {"name": "Captain's Aide", "hp": 42, "atk": 7, "def": 6, "mag": 0, "res": 4, "spd": 5, "will": 8, "move": 4, "jump": 2, "exp": 60,
		"skills": ["Feinting Lunge", "Shield Prod", "Bonk"]},
	"guard": {"name": "Royal Guard", "hp": 46, "atk": 8, "def": 9, "mag": 0, "res": 4, "spd": 3, "will": 6, "move": 3, "jump": 1, "exp": 50,
		"skills": ["Shield Prod", "Hamstring Cut"]},
	"mage": {"name": "Battle-Mage", "hp": 25, "atk": 3, "def": 3, "mag": 11, "res": 7, "spd": 6, "will": 14, "move": 4, "jump": 2, "exp": 45,
		"skills": ["Ember Flick", "Frost Prick", "Static Snap"]},
	"priest": {"name": "Battle-Mage", "hp": 28, "atk": 3, "def": 4, "mag": 10, "res": 8, "spd": 5, "will": 16, "move": 4, "jump": 2, "exp": 45,
		"skills": ["Bandage Hat", "Hum a Tune", "Soak"]},
	"vesper": {"name": "Vesper", "hp": 78, "atk": 10, "def": 8, "mag": 6, "res": 6, "spd": 7, "will": 10, "move": 5, "jump": 3, "exp": 140,
		"skills": ["Feinting Lunge", "Hamstring Cut", "Step-Aside Strike", "Dirty Sand Kick"]},
}


static func cell(a: Array) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


static func stats(kind: String, level: int) -> CharacterStats:
	var k: Dictionary = KINDS[kind]
	var c := CharacterStats.new()
	c.display_name = k.name
	c.level = level
	c.base_max_hp = int(k.hp)
	c.attack = int(k.atk)
	c.defense = int(k.def)
	c.magic = int(k.mag)
	c.resistance = int(k.res)
	c.speed = int(k.spd)
	c.will = int(k.will)
	c.move = int(k.move)
	c.jump = int(k.jump)
	return c
