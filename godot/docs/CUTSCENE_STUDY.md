# Cutscene study: Final Fantasy Tactics, Tactics Advance, Phantom Brave

Owner, Dec 1 2026: "Study cutscenes of final fantasy tactics, phantom brave, and tactics advance so you can learn how to make it. Make sure to
save the learned stuff." This file is that study, and the plan it leads to for Hollowmark's scenes (`scripts/stage/cutscene_3d.gd`).

## How this was studied, and its limits

- No video was watched. The study used reviews, fan wikis, the Tactics Advance script format that fans decoded (Data Crystal), and a long
  Phantom Brave playthrough blog. Where a point comes from general knowledge of the games rather than a source read this session, it is marked
  *(from memory)*. Check those before leaning on them.
- Blocked or unreadable: the FFHacktics wiki (the full FFT event-instruction list) refused automated reads, and an archived copy was not tried
  further. Hardcore Gaming 101 was down for maintenance. One TCRF page returned instructions aimed at AI tools instead of its article; they
  were ignored. Reading the FFHacktics "Event Instructions" page by hand would fill the biggest gap: FFT's exact command list.

## Final Fantasy Tactics (PS1, 1997; The Ivalice Chronicles, 2025)

**Where scenes happen.** In the engine, on the same isometric diorama maps the battles use. A scene usually sits right before or after a battle on
the same map, so story and fight share one space. Reviews of the 2025 remaster still single out the "dialogue cutscenes on well-presented
isometric spaces" and how voice acting made them feel like theatre.

**Sprite acting is the core.** Reviewers compare it to stage or film acting: emotion carried by small, clear gestures, from a nod to a
desperate reach and clutch, without overacting. TV Tropes notes that nearly every story action gets its own animation, used almost nowhere
else. In scenes, units stand still; they do not walk in place as they do in battle (a fan mod's note). Typical poses *(from memory)*: nod,
shake head, kneel, bow, fall to knees, collapse, lie down, turn the back, look away, raise or draw a sword, point, arms out, a shocked hop,
hand to chest, slap, embrace.

**Dialogue** *(from memory)*: a box with the speaker's portrait sits near the speaker on the map, with a tail pointing at them. Narration uses a
plain box with no portrait. Lines wait for the player. Text can pause mid-line for a beat.

**Camera** *(from memory)*: in scenes it pans to whoever matters and can rotate the map; in battle the player controls it.

**Screen and framing** *(from memory)*: fades to and from black between beats; a sepia or dimmed tint for flashbacks; chapter title cards; the
world map's "Brave Story" and taverns (rumours) hold extra story outside the scenes; battles can stop mid-fight for a short event
when a turn count or HP threshold is reached.

**Director's view.** Matsuno named the event scenes as his main regret in development: he wanted more of a staged performance than the
hardware allowed. The bar is theatre.

## Final Fantasy Tactics Advance (GBA, 2003)

The fan-decoded scene script (Data Crystal, "Final Fantasy Tactics Advance:Scripting") shows the whole toolkit of a GBA tactics scene. Many
entries are marked unverified by that wiki.

| Purpose | Commands (opcode) | What they take |
|---|---|---|
| Scene type | set map (0x0C), set map type (0x48: cutscene, battle, pub...) | map number, type |
| Units | place character with facing (0x1F, 0x20), teleport (0x2F), enable (0x23), clear positions (0x22) | unit, tile, facing |
| Walking | move to a tile (0x3A, 0x3E), move by an offset (0x39, 0x3D), move in a direction (0x44) | unit, tile or offset, facing while walking, time |
| Facing | change facing (0x25), **look at another unit** (0x26) | unit, direction or other unit |
| Acting | set the unit's sprite/pose (0x27, 0x31), reset animation (0x28), run a unit script (0x41) | unit, pose number |
| Camera | centre on a unit (0x46), centre on a point (0x47) | unit or point, speed (fast or slow) |
| Dialogue | message box (0x0F): line number, **whose portrait**, placement bits (top left by default; middle, right, bottom) | |
| Narration | centred, see-through message (0x11); notices (0x12) | line number |
| Timing | scripted delay (0x15), in hundredths of a second | |
| Screen | fade in or out, from or to black or white, over tenths of a second (0x06); weather: rain, snow, none (0x54); short clips such as the opening book (0x5A) | |
| Sound | set music (0x4B), fade music (0x4D), sound effect (0x4C) | track, volume, time |
| Story hooks | predefined events (0x18): place units, name the clan, save | |

What this teaches: a scene is a **flat list of small steps** on the map: place, walk, face, look at, pose, camera, line, wait, fade, music. Lines
are numbered in a separate text list. The message box's position on screen is chosen per line, so it can sit near the speaker. A fan-made
scene editor exists (ffta-composer on GitHub), which shows the format is simple enough to author with a tool.

## Phantom Brave (PS2, 2004; later ports; The Lost Hero, 2025)

**"Storybook" scenes.** There are no towns or NPCs to talk to: story arrives only in scenes, between battles, from the home island. The tone is
a fairy tale with a narrator.

**Look.** The PS2 original uses large portraits (Disgaea's style). Later ports swapped them for large animated scene sprites over painted
backgrounds, which the playthrough writer preferred. Reviewers of every version praise the painted backgrounds and portraits and criticise
stiff or blurry character animation, and the 2025 game's barely moving 3D models. Lesson: big, expressive art carries a scene; stiff motion
breaks it.

**Framing devices.**
- Episode title cards: "CHAPTER 1", "EPISODE 1: THE POSSESSED", "LEVEL 1: DESERTED QUARRY".
- Each episode opens with a small hook: villagers whispering, a newspaper in the mailbox.
- Time-skip captions: "SOON.", "HOURS LATER.", "SOME FIGHTING LATER." (these come from a summary of the blog, not checked word for word).
- A death fades to black instead of showing it.
- Scenes are skippable and voiced. In widescreen the message box could cover heads (a layout warning for us).

## What Hollowmark already has

`Cutscene3D` (in `scripts/stage/cutscene_3d.gd`) already follows the FFT model: scenes play on the battle's 3D board under the battle's fixed
camera. It can:

- place units, walk, jump and slide them, and turn them to face a direction;
- show a dialogue box with a portrait (Alaric has expression faces, chosen by `FacePicker`), a name and typed text;
- show a narration card, fade to and from black, and play a white flash or a red pulse.

`StoryBark` shows short lines during a battle.

## What is missing, compared with the three games

1. **Acting poses.** Only idle, walk and the battle poses exist. FFT's power is a large set of story poses. Needed first: nod, shake head, kneel,
   bow, collapse, lie down, turn away, point, a shocked hop, arms raised, hand to chest. These are new sprite strips per character (the
   pixel-sprite pipeline), so start with the main cast.
2. **Emote marks** over a head: "!", "?", sweat drop, "...", anger, a heart, music notes. Cheap and very readable at our camera distance.
3. **Look at a unit** (`look_at(v, other)`), not just a grid direction (FFTA's 0x26).
4. **Box placement near the speaker**, or at least top and bottom, so the box never covers who is talking (Phantom Brave's widescreen problem).
   A small marker over the speaker's head when the box sits far from them.
5. **Lines that wait for the player** (tap to advance, hold to fast-forward), plus a **skip scene** button. Today lines auto-hide after a fixed hold.
6. **Pauses inside a line** (a code like `{pause}`), and a slower or faster typing speed per line for whispers and shouts.
7. **Running steps together**: walk two units at once, then wait for both; a camera move while someone talks. Today every step is awaited one by one.
8. **Camera moves in scenes**: pan to a unit or a point, at a speed. The battle camera is fixed by the owner's rule; whether scenes may pan is
   the owner's call. A pan only (no zoom or turn) keeps the look closest to battle.
9. **Screen tints**: sepia or grey for flashbacks, night blue, a slow red for danger. Plus a fade to and from white (FFTA does both colours).
10. **Weather** on cue (rain, snow, mist), and lights dimming or brightening (lanterns lit, a storm flash).
11. **Music and sound cues**: set track, fade track, one-shot sound effects, on the scene's timeline.
12. **Framing cards**: chapter and episode title cards, time-skip captions ("Hours later."), a place-name caption when a scene opens.
13. **Mid-battle events**: a short scene when a turn count, a unit's HP or an area is reached (`StoryBark` covers one line; a full beat needs
    units to move and pose while the battle waits).
14. **Scenes as data**, not code: a list of steps in a file, as FFTA does, so a scene can be written and changed without programming, and a
    test can play every scene headless.

## A scene format for Hollowmark (proposal)

A scene is a JSON list of steps. Each step runs and is waited on, unless it says `"with": true` (start it and go on), then `{"do": "wait_all"}`
waits for everything still running. The step names copy what the three games have in common.

```json
{
  "map": "map_1",
  "music": "story_theme",
  "cast": {
    "alaric": {"sheet": "alaric", "at": [4, 6], "face": "up"},
    "rex": {"sheet": "rex", "at": [9, 2], "face": "down", "hidden": true}
  },
  "steps": [
    {"do": "fade_in", "secs": 1.0},
    {"do": "caption", "text": "Hollowmark, before dawn"},
    {"do": "walk", "who": "alaric", "to": [4, 3], "with": true},
    {"do": "appear", "who": "rex"},
    {"do": "walk", "who": "rex", "to": [6, 2]},
    {"do": "wait_all"},
    {"do": "look_at", "who": "alaric", "at": "rex"},
    {"do": "emote", "who": "alaric", "mark": "!"},
    {"do": "say", "who": "rex", "face": "angry", "text": "You're late.{pause} Again."},
    {"do": "pose", "who": "alaric", "pose": "kneel"},
    {"do": "say", "who": "alaric", "text": "Forgive me."},
    {"do": "tint", "color": "sepia", "secs": 0.8},
    {"do": "sound", "name": "thunder"},
    {"do": "fade_out", "secs": 1.0}
  ]
}
```

Steps: `fade_in`, `fade_out` (black or white), `caption`, `title_card`, `narrate`, `say` (who, face, text, place: auto, top or bottom),
`walk`, `run`, `jump`, `slide`, `face`, `look_at`, `pose`, `emote`, `appear`, `vanish`, `camera` (pan to a unit or a tile, if the owner allows
pans), `tint`, `flash`, `shake`, `weather`, `light`, `music`, `music_fade`, `sound`, `wait`, `wait_all`, `effect` (any LayeredFx or
EffectLibrary piece, so spells in scenes look like spells in battle).

## Principles to keep

- **Same space as the fight.** Play scenes on the battle map with the battle's camera, so story and battle feel like one place (FFT, and
  Hollowmark already does this).
- **Act with the body, small and clear.** One meaningful pose or emote per beat beats a lot of movement. Units stand still between actions.
- **Short beats, then play.** Scenes bookend battles. A mid-battle interruption is a line or two, not a long scene.
- **Frame time and place in text.** Chapter cards, place names, time skips: cheap, and they make a story feel authored.
- **Never cover the speaker.** Place the box away from whoever is talking, or mark them.
- **Hide violence with a cut.** A fade to black at the moment of a death (Phantom Brave).
- **Always skippable; lines wait for the player.**

## Sources

- FFT reviews: [Well Played](https://www.well-played.com.au/final-fantasy-tactics-the-ivalice-chronicles-review/),
  [Engadget](https://www.engadget.com/gaming/final-fantasy-tactics-ivalice-chronicles-review-140000972.html),
  [Game Informer](https://gameinformer.com/review/final-fantasy-tactics-the-ivalice-chronicles/a-historic-undertaking),
  [RPGFan (FFT)](https://www.rpgfan.com/review/final-fantasy-tactics-2/),
  [TV Tropes YMMV](https://tvtropes.org/pmwiki/pmwiki.php/YMMV/FinalFantasyTactics),
  [Nexus Mods idle-animation note](https://www.nexusmods.com/finalfantasytacticstheivalicechronicles/mods/189),
  [GamesRadar on Matsuno](https://gamesradar.com/games/final-fantasy/final-fantasy-tactics-was-originally-an-rts-rpg-inspired-by-the-directors-cult-classic-super-nintendo-game-but-his-boss-said-not-this-one)
- FFTA: [Data Crystal scripting](https://datacrystal.tcrf.net/wiki/Final_Fantasy_Tactics_Advance:Scripting),
  [ffta-composer](https://github.com/ffta-decomp/ffta-composer)
- Phantom Brave: [Super Adventures in Gaming](http://superadventuresingaming.blogspot.com/2017/05/phantom-brave-pc-pc.html),
  [RPGFan (PC)](https://www.rpgfan.com/review/phantom-brave-pc/),
  [Anime News Network (The Lost Hero)](https://www.animenewsnetwork.com/review/game/ps5-and-ps4-nintendo-switch-pc/phantom-brave/the-lost-hero/.220309)
- Not readable this session: [FFHacktics Eventing](https://ffhacktics.com/wiki/Eventing) (blocks automated reads)
