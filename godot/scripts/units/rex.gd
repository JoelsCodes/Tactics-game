class_name Rex
extends RefCounted
## Rex (owner, Nov 2026: "He's a playable member"): a bare-fisted brawler in a long coat and red scarf, drawn from the `rex` sheet (the owner's
## 5-view prototype, cut by tools/art/cut_anim_v3.gd with its stray specks cleaned). Fast and hard-hitting, light on defence and magic.
## DRAFT (Claude's): his numbers, relics and skills.


static func make() -> CoCaptainData:
	return Companions.make("Rex", &"rex", {"hp": 90, "atk": 10, "def": 6, "mag": 2, "res": 5, "spd": 8, "will": 8, "move": 4, "jump": 2}, "Bare Fists",
		[["Taped Knuckles", "Quick Jab"], ["Red Scarf", "Stunning Blow"]])


## He joins for good, one level below Alaric (Companions.join_at_level). Safe to call twice.
static func recruit(g: SaveGame) -> SaveGame:
	var owned: Array[CoCaptainData] = g.roster.co_captains
	if not owned.any(func(o): return o.display_name == "Rex"):
		owned.append(Companions.join_at_level(make(), g))
	return g
