class_name NewGame
extends RefCounted
## A fresh game: Alaric at level 1 with the Rook weapon style, and Bram, Lyra and Rex beside him. The story is being written from scratch;
## who joins when is not decided yet, so everyone playable is here from the start.

const ALARIC := "Alaric"
## Alaric's base HP (the Dec 2026 balance pass: about three of a Watchman's blows at the story's start).
const ALARIC_HP := 96


static func make() -> SaveGame:
	var roster := PartyRoster.new()
	roster.king = SampleParty.make().king
	roster.king.display_name = ALARIC
	roster.king.id = &"alaric"
	roster.king.stats.display_name = ALARIC
	roster.king.stats.level = 1
	roster.king.stats.base_max_hp = ALARIC_HP
	var style := WeaponStyle.new()
	style.display_name = "Rook"
	style.geometry = TacticalMath.Geometry.ROOK
	style.stance = WeaponStyle.Stance.IMPACT
	roster.king.loadout.weapon_style = style
	roster.co_captains.clear()
	roster.king.learn_style(style.geometry, style.stance)  # Rook Impact is the first style in Alaric's collection
	var g := SaveGame.new_game(roster)
	roster.co_captains.append(SampleParty.bram())
	roster.co_captains.append(SampleParty.lyra())
	Rex.recruit(g)
	# everyone starts from the same numbers (CharacterStats.STANDARD), so each starts in a chassis of their own (owner can change these)
	for pair in [[roster.king, "crown"], [roster.co_captains[0], "knight"], [roster.co_captains[1], "mage"]]:
		Chassis.wear(pair[0].stats, pair[1])
	for u in roster.co_captains:
		if u.display_name == "Rex":
			Chassis.wear(u.stats, "brawler")
	for id in WorldData.OPEN_FROM_START:
		g.campaign.unlock_area(id)
	return g
