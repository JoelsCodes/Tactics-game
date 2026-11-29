class_name GameSession
extends RefCounted
## The game being played across scenes: the world map, the base and the barracks all use `current()`. A battle sets it when it starts;
## a fresh run of a scene on its own (tests, a scene opened from the editor) loads the newest save, or starts a new game.

static var game: SaveGame


static func current() -> SaveGame:
	if game == null:
		var newest := SaveSystem.newest_slot()
		if newest != "":
			var r := SaveSystem.load_slot(newest)
			if r.ok:
				game = r.game
		if game == null:
			game = NewGame.make()
	for id in WorldData.OPEN_FROM_START:  # a save made before the story was removed gets today's places too
		game.campaign.unlock_area(id)
	return game


## Saves the current game into the autosave slot. Returns the result (a failed write keeps the previous autosave whole: SaveSystem writes a
## temporary file and swaps it in), and warns when it fails.
static func autosave() -> Error:
	if game == null:
		return ERR_UNCONFIGURED
	var err := SaveSystem.save_slot(SaveSystem.AUTOSAVE, game)
	if err != OK:
		push_warning("Autosave failed: %s" % error_string(err))
	return err
