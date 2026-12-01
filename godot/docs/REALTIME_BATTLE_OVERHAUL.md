# Real-time turn battles: design notes (experiment)

**Status:** part of the main game since Nov 29 2026 (owner: "add the battle we've been working on to the main game so it's all one thing"),
merged into `claude/hollowmark-new-maps`. The tag `before-realtime-merge` marks the game as it was just before. The old experiment branch
and folder are no longer worked on. Where the notes below say "experiment", "this branch" or "Proving Grounds only", they are history.

Written Nov 27 2026 by Claude from the owner's brief. The owner's rules are marked **(owner)**; everything else is Claude's reasoning and
recommendation, open to change.

**Owner's decisions (Nov 27 2026):** "use your camera rule" (the locked camera; the push-in only as a switch), "add onto our current battle
system, don't start from scratch", "do all the steps".

## 0. What is built (all five steps), and how to play it

**Where it is on:** **every battle** (`RealtimeRules.on_for_all`; false brings back the classic turns). Headless tests keep the classic turns
(they drive taps, not a clock). In story battles, lantern bearers still walk their Move in tiles, and war standards, soul-binders and the
memorial never turn, guard or counter.

**Line skills in the test duel** (owner, Nov 27 2026; `RealtimeTest.line_skills`, given to everyone on the field through
`BattleSetup.test_skills` → `BattleController.extra_skills`, so no skill file or save changes):
- **Lightning Lance** (Elemental, 5 SP): charges for **4 seconds** (`fx.charge`), then hits everyone on a **6-tile** straight line. The line
  is fixed when it is cast, and anyone who steps off the marked tiles dodges it ("... hits nothing").
- **Void Collapse** (the enemy only, `BattleSetup.enemy_test_skills`; owner, Nov 28 2026): charges **6 seconds**, then hits everyone in a
  **4 x 4** square (`fx.square`) put on any tile within 5 steps (`fx.range`); 2 SP.
- **Casting a charge ends the turn** (owner, Nov 27 2026; `BattleController.is_charging`, `BattleStage._perform`): the caster turns to face
  its spell and the turn ends at once (no facing pick). Until the spell goes off it cannot walk, run, roll or turn, and it does not track
  runners. It goes off either when its countdown reaches 0 during someone else's turn (the turns then carry on as normal) or at the start
  of the caster's next turn, which the caster then plays as usual (move and act). This holds for every charged spell, not just the lance.
- **Piercing Thrust** (Physical rank C, 3 SP): goes off at once and hits everyone on a **3-tile** straight line ahead.
- A line (`fx.line`: N tiles) fires along one of the four board directions, through bodies; a wall, tree, gap or a climb past the reach
  ends it. Any tile on a line aims down that line. A frontal Piercing Thrust can start a Clash like any physical blow, even from range.

**Controls in a real-time turn**
| Key | What it does |
|---|---|
| WASD / arrows | run (in screen directions; works in any of the four camera views) |
| Click a glowing tile | run there |
| Attack / Abilities / Items | open the menu. Before the first step it is untimed (plan the turn); **once the unit has moved the clock keeps running** through menus and aiming (owner, Nov 30 2026). If time runs out there, the unit stands where it is and may still finish the action |
| Q / E or click a tile beside the unit | turn (after acting: the end-of-turn facing) |
| While aiming: WASD / arrows or Q / E, then Enter | turn and aim that way (a foe in reach first), then confirm (a click still works) |
| Enter or End turn | end the turn |
| F9 | turn length 6 / 8 / 10 seconds |
| F10 | the optional push-in camera (off by default; the locked view otherwise) |

**Game controller** (`scripts/stage/battle_pad.gd`, `BattlePad`, on every battle screen on this branch; owner, Nov 27 2026: "Could we add
controller support?"). Xbox names; on a PlayStation pad A = Cross, B = Circle, X = Square, Y = Triangle.
| Button | What it does |
|---|---|
| Left stick | real-time turn: run · classic turn: move the gold tile cursor · after acting: turn the unit |
| D-pad | up / down: the command bars (and the open list); while aiming: move the cursor |
| A | press the lit command / list entry; while aiming: aim at the cursor, A again confirms; classic turn: walk to the cursor; after acting: end the turn |
| B | back / cancel |
| Y | Surge |
| LB / RB | turn the unit; in Abilities: previous / next tab |
| LT / RT | turn the camera |
| Start | End turn / Wait; on the results screen: continue |
| Back / View | enemy threat range |
Only the battle screen has it: the barracks, world map and base still need a mouse or keyboard.

**On screen:** a TIME bar under the turn order; while you run, red cones on the ground show where each enemy is guarding
(they turn to follow you, slow units slowly); a charging spell shows its name and seconds left over the caster and its red tiles on the ground;
"Counter!" pops up when it fires; the damage preview shows **Guard -30% / -15% / 0%** instead of a hit chance.

**Code (all additions to the existing battle):**
| File | What |
|---|---|
| `scripts/battle/realtime_rules.gd` (new) | every number and rule: run speed, turn rate, which spells charge and for how long, reactions, angles |
| `scripts/stage/realtime_burst.gd` (new) | the turn on screen: clock, free running, click-runs, rolls, tracking, cones, charge countdowns, enemy runs, the clock ring, the push-in |
| `scripts/battle/battle_controller.gd` | `realtime` switch; `angle_of` reads a tracked `look`; no hit chance (`hit_percent_for` 100) and the guard by direction in `preview` and `reaction_strike`; Counter (`_counters`); `reaction_strike`; charges with a time (`tick_charges`, `land_charge`); `run_step`, `lock_facing` |
| `scripts/stage/battle_stage.gd` | creates the burst for real-time battles and hands it the turn's moments (commands, taps, turning, enemy walks, end of turn); `land_charge`, `show_warnings` |
| `scripts/units/battle_unit.gd` | `look` (a free angle while tracking) |
| `scripts/battle/battle_setup.gd`, `action_result.gd`, `stage/hit_feedback.gd` | `realtime` flag; `FollowUp.label`; the Guard column in the damage preview (`damage_forecast.gd`, `ui/hud/forecast_panel.gd`) |
| `tests/realtime_check.tscn` (new) | rules, controller and an animated real-time turn |

**Decisions made while building (easy to change, all in `RealtimeRules`):**
- When time runs out you **stop where you are but may still act** (menus are untimed), turn, or end the turn. The strict reading ("time up =
  turn over") is a one-line change in `RealtimeBurst._stop`.
- **The turn clock is a ring (owner, Nov 28 2026), not an on-screen bar.** A thin ring under the running unit's feet unwraps clockwise from
  the top of the screen (`ClockRing`, `shaders/clock_ring.gdshader`). It dims while the clock is stopped, warms to red over the last 30% and is
  gone when the time is spent. The "TIME" pop-up in the middle of the screen went with the bar.
- **Haste and Slow squeeze the clock (owner, Nov 28 2026).** A hasted unit has **8.5 s** against a plain 6, a slowed one **3.5 s** (both
  cancel; F9's longer turns scale the same way). Both sides. Neither changes the pace of a tile any more; both still move the turn order.
- **Berserk / Confused party units (owner, Nov 28 2026)** sprint at the nearest unit of either side while their clock runs. WASD / arrows /
  left stick only bend the run, up to 55 degrees (`RealtimeRules.NUDGE_MAX`), building at 150 degrees a second. The run ends beside the
  target or when the clock is spent, and the unit then acts by itself from there. Computer units that are unruly walk as before.
- **Elemental Footsteps (owner, Nov 28 2026).** A cast (4 SP, the turn's action; the clock keeps its time) after which every step of that
  turn leaves a burning tile behind. The fire lasts **2 turn cycles** (it goes out as the caster's second turn after starts; lower flames in
  the last one) or until the caster is knocked out. It **shuts the tile to the other side's walking** (the AI paths round it, or comes up to
  the wall); the caster's side walks through. Ranged attacks, spells, shoves and hops still cross; a unit shoved into the flames loses 10% of
  max HP as its turn ends (never below 1). Water cannot be lit. In the test duel Alaric has it (`BattleSetup.ally_test_skills`).
- **Test duel keys:** 1 Haste, 2 Slow, 3 Berserk, 4 Confuse on Alaric, from his next turn (3 turns each; press again to turn off).
- **No stamina (owner, Nov 28 2026: "remove stamina").** Only the clock limits a run, for both sides: at average Speed, 12 open tiles in 6 s
  (`BattleController.full_walk`; the enemy planner and the threat view use it too). Rough ground and climbs slow the runner; a slowed unit
  (water and the like) starts with less clock; rooted and charging units cannot move. The Move stat no longer matters in real-time turns.
  The design sections below still describe stamina and the dodge-roll as the original proposal.
- **No dodge-roll (owner, Nov 28 2026: "get rid of dodge roll").** Shift and the pad's X do nothing on the battle screen.
- **The computer runs faster (owner, Nov 28 2026: "make the ai run faster").** Its units take 60% of a player's time per tile (`AI_PACE`:
  0.3 s at average Speed). Reach is unchanged; charge countdowns stay in real seconds, so they get further before a spell lands.
- Charged spells: elemental and void spells of rank B (3 s), A (4.5 s), S (6 s), plus any "telegraph" skill. Heals, buffs, status and physical
  skills go off at once.
- **No hit chance (owner, Nov 27 2026: "remove hit chance and instead add damage reduction per direction").** Every blow and status lands.
  The target's guard cuts the damage by where the attacker stands: **front -30%, side -15%, back 0%** (`RealtimeRules.FRONT_GUARD`...). A unit
  that is asleep or stunned guards nothing. What used to move the hit chance now moves the damage: 2+ levels of height ±5% a level (up to
  10%), a blinded attacker -30% (mildly -15%), a marked target +10% from physical blows. Critical hits still roll. Parry (a 25% chance to
  miss) is gone: the front guard replaces it. Classic battles keep their hit chance.
- **The Clash (owner, Nov 27 2026; made small on the owner's word: "subtle so everything is smooth and fast", arrows like FFT's end-turn
  facing).** When a basic attack or physical skill aimed at one foe is struck by a unit facing that foe while the foe faces it back (both
  able to react), everything waits: three small glass arrows lie on the ground round each unit, a small CLASH hangs over each head with a
  thin 2-second bar under it. The **attacker picks forward, left or right; the defender back, left or right**. Picks are board directions, so
  **attacker forward + defender back is a dodge**, and so is the same side (the two face each other: the attacker's left is the defender's
  right). One press picks (arrows / WASD in screen directions, the D-pad or stick, or a click on an arrow); the computer picks at random.
  **A dodge:** the defender steps that way and back (an afterimage, its facing unchanged), "Dodged!", the blow misses, then "Counter!": the
  roles swap under the same rules, until someone guesses wrong (at most 10 rounds) and that blow lands. A defender who does not pick is hit;
  an attacker who does not pick swings at random. First blow landed: the normal attack (no Counter reaction on top). First blow dodged: the
  attack is spent (SP, the turn's action) and the last undodged counter (a basic attack, cut by the front guard) lands. Code:
  `RealtimeBurst.clash_target / clash`, `ClashOverlay`, `BattleStage._resolve_clash`, `BattleController.force_miss / no_counter`.
- **Every blow faces its target (owner, Nov 28 2026).** An attack, skill, Counter or Clash blow turns its striker toward the target unless
  the target is already in its front quarter; it stays turned that way (`BattleController._turn_to`). Real-time battles only.
- **Curtain beams (owner, Nov 28 2026: every skill; the basic attack and items keep plain columns).** One ragged wall of light round the whole damage
  area with rising pixel streaks, a patterned ground border, coloured light and sparks (`AreaCurtain`, `area_curtain.gdshader`,
  `area_border.gdshader`; blue while aiming, red while charging). Element styles and countdown timing are not built.
- Reactions until reactions can be equipped: Counter (75% of a basic attack, cut by the guard) comes with Physical rank B or better.
- **No First Strike (owner, Nov 27 2026: "remove first strike as an option").** Running into an enemy's front is safe until a blow is
  struck. The design sections below still mention it as the original proposal.
- Enemies only **turn** during your run (they do not move); when they run, your units turn to track them the same way.
- No undo of a real-time run.

**Enemy arts and skill shapes (owner, Nov 30 2026: "enemy skills and timing that take up a lot of area in fun and different ways that
promotes strategical movement... get bigger and harder to dodge and stronger as the story progresses"; "skill range... won't be by
equipment anymore").**
- **A skill's reach is its own** (`SkillShape`). Only the basic attack still follows the weapon style and stance. A skill without its own
  shape hits one tile: physical skills within 2 steps **ahead or beside the user, never behind** (owner, Nov 30 2026: keep facing in
  the tactics; the user may turn before it strikes), spells within 3 every way (rank C/B +1, A/S +2). The Abilities detail line says it
  ("one tile, range 2, front and sides"). Shapes a skill may name in its fx: tile, near, diamond, ring (a safe eye), box, boxring, cross, xcross, star,
  checker, beam (from the user, any width), band (whole rows across the map), centred on the user or aimed, and **waves**: several marks,
  each with its own countdown a beat apart.
- **Enemy arts** (`EnemyArts`, `data/skills/enemy_arts.json`): each kind has one charged art per tier, the enemies' alone (never on a relic
  or a party member). Chapter one = tier 1, chapter two = 2, chapter three = 3 (a replay at level 4-5 adds one; the Proving Grounds go by
  level). Each tier covers more ground, charges no slower and is a higher rank. **A regular enemy's art has at most two waves**
  (owner, Nov 30 2026: "we will save the bullet hell fights for bosses"); enemies keep their instant physical skills beside it.
  | Kind | Tier 1 | Tier 2 | Tier 3 |
  |---|---|---|---|
  | Watchman | Halberd Thrust: beam 4 | Phalanx Drive: beam 6 x 3 wide | Iron Tide: cross 5 each way, then the diagonals |
  | Sergeant | Ground Pound: radius 2 round him | Quake Ring: a ring 2-3 out, safe beside him | Earthsplitter: 5x5 round him, then a square ring out to 4 |
  | Scout | Caltrop Toss: 3x3 checkerboard | Caltrop Field: 5x5 checkerboard | Bolt Storm: 5x5, one colour then the other |
  | Rot-Hound | Pack Lunge: small cross | Howling Cross: star | Hunting Ground: cross 4, then the diagonals |
  | Hound Alpha | Encircle: ring, safe inside | Encircle: ring, then the middle | Pack Ambush: a bigger ring, then the middle |
  | Slime | Acid Puddle | Acid Spill | Acid Flood: pool, then a ring (poison) |
  | Battle-Mage | Fire Pillar | Flame Row: one row across the map | Starfall: one row, then a cross 4 each way |

  **Boss arts** (`EnemyArts.for_boss(kind)`, rank S, three or four waves; nobody has them until a boss fight is written): Quake Ripple
  (three rings running outward), World Splitter (rings out to 6, then the middle again), Bolt Tempest (three volleys swapping colour),
  Endless Hunt (ring, middle, ring), Meteor Shower (three rows, a great cross, then a star).
- **Rules of an art:** it is always charged (classic battles too: it lands at the caster's next turn). Its countdown runs **only while one of
  its foes runs** (`foe_clock`), so the party always gets time to answer; it still lands at the caster's next turn at the latest. It costs
  no SP and rests (`cooldown`: usable every 2nd or 3rd turn); the unit card shows "ready" or "rests N". It never strikes the enemy's own
  side. Damage is scaled per tier (`scale` 0.5 / 0.58 / 0.68) since a caught unit can be hit by several waves.
- **On screen:** one countdown over the caster ("Iron Tide 2.4s +1 wave"); the next wave to land gets the curtain of light, the later waves
  are plain red tiles. A shaped spell bursts across its tiles when it lands. **The turn-order bar** (`TurnOrderBar.show_fuses`, owner,
  Nov 30 2026) puts the same seconds on every card of a charging unit: a badge over its portrait ("2.4s", red in the last second) and an
  orange fuse line along the card's foot that drains with it. Nothing is added to the layout.
- **Breaking a charge** (any charged skill, either side): a damaging blow on the **back** of a charging unit wipes all its marks
  ("Charge broken!"). A charging unit cannot turn, so running round it is the answer to an art you cannot step out of.
- **The AI** mixes its instant skills and basic attacks with its art: it throws the art when it can catch a foe (worth more the harder the marks are to leave), ends its turns off the other side's marks,
  and goes for the back of a charging foe.
- **Tests:** `tests/arts_check` (rules); `tests/arts_playtest` plays the story maps to the end with the computer on both sides and reports
  each art: cast, caught at cast, still there when it landed, damage (`-- only=map_8 party=6 runs=2 arts=0` for a run without arts).

---

## 1. The idea in one paragraph

Keep everything that makes the game a tactics game: the turn-order timeline, Speed, Haste and Slow, the tiles, the heights, skill shapes and
facing. Change only what happens **inside** a turn. When a unit's turn comes up, it gets a **6-second real-time burst** in which it moves
freely, as far as its stamina and the clock allow. Opening the Attack or Skill menu **freezes time**, so choosing is never rushed. Strong
spells don't go off at once: they get a **countdown over the caster's head** that keeps running through other units' bursts, with the danger
area shown on the ground, and they fire when the countdown runs out, or when the caster's next turn comes, whichever is first.
The reference is the fan game *Pokémon Arena* (a real-time PvP take on Pokémon: move, aim, dodge), blended into a Final Fantasy Tactics-style
turn order.

## 2. What the owner asked for

1. **(owner)** Turn order stays: the CT timeline at the top of the screen, Speed, Haste and Slow decide who acts when.
2. **(owner)** Each turn is a 6-second real-time burst. No move count: move as much as you can in the burst.
3. **(owner)** At average Speed, one tile takes **0.5 s**. Speed buffs and higher stats move you farther.
4. **(owner)** Choosing Attack or a Skill stops time. Picking the attack direction stops time too.
5. **(owner)** Some strong skills use a **charge timer** over the unit's head, showing the skill's area until it fires. The timer runs during
   other units' turns. When it runs out, everyone freezes and the skill goes off, whoever's turn it is. If the caster's own turn comes
   round first, it goes off then, however much time was left. The timer also stops while anyone is in a menu or picking a direction.
6. **(owner)** The Move stat becomes a **stamina bar** that drains as you run, vault ledges or dodge-roll.
7. **(owner)** Facing and flanks in real time: enemies **turn to track you** during your turn, with a turn-rate limit. Running round a heavy
   knight to hit its back before your stamina runs out is the point.
8. **(owner)** End-of-turn facing lock: when the timer ends or you use your main action, you choose a facing; until your next turn the unit
   follows **reaction rules**: it parries attacks from the front, and Counter or First Strike passives fire when an enemy enters its threat cone.
9. **(owner)** The camera drops from the overhead view into a tighter third-person or high-angle action view during the burst.

## 3. How it fits the game we already have

The current battle code makes this more doable than it sounds:

| Already there | Where | Use in the new mode |
|---|---|---|
| CT turn order (Speed fills CT, act at 100; cost 100/80/60) | `TurnManager` | Unchanged. The burst happens inside a turn. |
| Turn-order bar at the top | `TurnOrderBar` in `BattleHud` | Unchanged. |
| Facing and FRONT / SIDE / BACK angles that change hit chance | `BattleController.angle_of`, `hit_percent_for` | Kept. The angle is worked out from a real direction instead of one of 4. |
| Slow and Haste type effects (Speed down, `slowed`) | skill data | Also change run speed in the burst. |
| Quick Jab reopens the walk (`walk_budget`) | `BattleController` | Becomes "refills some stamina". |
| Free movement with WASD, Shift to run | `BaseArea` (the base) | The controls and walking code to borrow for the burst. |
| Enemy turns are planned per tile, then walked | `EnemyAI` | Kept: the AI picks a tile and an action, then walks it in real time. |
| Skills and attacks hit tiles (shapes, heights, terrain) | `GeometryPattern`, `StyleResolver` | Kept. Actions still land on tiles; only movement is free. |

## 4. Problems with the idea, and what I recommend

### 4.1 The 6 seconds and 0.5 s per tile allow 12 tiles of movement (the big balance problem)
Today an average unit moves 4 to 5 tiles. 6 s at 0.5 s per tile is **12 tiles**, which is half the width of most maps (16 x 24). Units would
reach anyone on turn one, and height, chokepoints and walls would stop mattering. Your own stamina rule (point 6) solves this, so the
two limits should work together:

- **Stamina** (from the Move stat) limits **how far** you go: Move 5 = 5 tiles of running. Vaulting up a level costs 1 extra tile of stamina;
  a dodge-roll costs 1.
- **The 6-second clock** limits **how long** you have, so you can't stand still waiting for a perfect opening.
- **Speed** sets **how fast** you run: average Speed = 0.5 s per tile; more Speed or Haste = faster. Fast units reach the spot with time to
  spare to circle round a target; slow units barely get there.

With Move 5, an average unit uses about 2.5 s running and has about 3.5 s left to circle a knight or line up an angle. This keeps today's maps
balanced. **Recommended.** (If you really want 12-tile bursts, the maps would need to be rebuilt bigger; I advise against it.)

### 4.2 Free movement on a tile game
Skills, heights, terrain costs and stepping onto a level all work per tile. Recommendation: **move freely, but the unit always counts as
standing on the tile under its feet.** When you attack or the burst ends, it slides to the middle of that tile. So all of today's skill shapes
and map rules keep working, and the movement still feels smooth. Rules kept: you can't climb 2 levels or more; water and lava still slow you
or hurt you; you can't walk through other units.

### 4.3 What the clock does between turns
The game is not truly real time: the clock runs **only during a burst** (yours or an enemy's), never while menus are open, never during a
skill animation. That's what makes charge timers fair: a spell with "4 s" left goes off during the next 4 s of **someone's** running.

### 4.4 Charge timers (point 5)
Recommended rules:
- The **area stays on the ground where it was aimed** (as in FFT). The target can **run out of it** during their own burst. That's the fun.
- The timer length depends on the skill's rank or power, for example rank C = 3 s, B = 4.5 s, A/S = 6 s.
- If two timers hit zero at once, the one cast first goes first.
- If the caster is knocked out, the spell is lost. (Later: a hit could knock a few seconds off, or interrupt it.)
- When it fires: everything freezes, the spell plays, then the burst that was running carries on.

### 4.5 Enemies turning to track you (point 7)
During your burst, enemies **only turn**; they don't move. Each one turns at a limited rate: light units fast (about 270°/s), heavy
armoured units slow (about 90°/s). The angle you hit from uses the real direction they face at that moment: within 45° of their front =
FRONT, within 45° of their back = BACK, otherwise SIDE (the same three angles as today, so the hit chances stay the same).

### 4.6 Reaction rules after your turn (point 8)
There are no Counter, First Strike or Parry passives in the game yet; they need adding. Smallest set worth trying:
- **Parry:** a melee attack from the FRONT has a chance to be blocked.
- **Counter:** when hit by a melee attack and still standing, strike back once.
- **First Strike:** when an enemy **runs into** the unit's threat cone (the tiles in front of it), freeze, strike, then let the enemy carry on.
  This one only exists because of real-time movement; it makes facing at the end of your turn a real choice.

### 4.7 The camera (point 9): conflicts with an existing owner rule
The project's rule is a **locked battle camera** (fixed angle, lens and distance; no follow, zoom or turning by the player). The action
view breaks that rule, and there's a second problem: the characters are **2D pixel sprites** with 4 directions. Up close or from behind
in a third-person view they'll look blocky, and you'd mostly see their backs.
Recommendation: **start with the locked camera** (it already looks down at a high angle, which works for real-time movement), and try a
**mild push-in** (a little closer, same angle) during bursts later as a switch we can turn on and off. A real third-person camera only if
the push-in feels flat. **Your call.**

### 4.8 Other things to watch
- **Controls:** WASD or a gamepad stick for running, a key for dodge-roll; the mouse still picks targets. Click-to-walk should still work
  (it's how most of the game is played now).
- **Pressure:** 6 s every turn for 20+ turns can be tiring. A setting for a longer burst (8 to 10 s) costs little and helps.
- **Enemy turns:** they play as bursts too, so charge timers tick during them; the AI still chooses the way it does now.
- **CT cost:** keep 100 / 80 / 60 (moved and acted / one / neither). Using little stamina doesn't refund CT, at least at first.
- **Tests and story:** a new `BattleSetup.realtime` flag means only battles that turn it on change. Story battles and every existing test stay
  as they are while we try it.

## 5. Proposed build order (each step playable before the next)

1. **Bursts:** a `realtime` switch on one Proving Grounds map; the 6-second clock and stamina bar on screen; free movement (WASD and
   click); time stops in the Attack/Skill menu; units settle onto their tile. Enemies unchanged.
2. **Real-time facing:** enemies turn toward you at their turn rate; FRONT / SIDE / BACK from the real direction; you pick your facing at
   the end of the turn.
3. **Charge timers:** a countdown over the caster's head, the area shown on the ground, firing on time or on the caster's next turn.
4. **Reaction rules:** Parry, Counter, First Strike.
5. **Polish and options:** dodge-roll, vault, the camera push-in, burst-length setting, enemy bursts, balance on a few maps.

Step 1 is enough to tell whether it feels good. If it doesn't, we stop there and the main game is untouched.

## 6. Decisions waiting on the owner

1. Stamina from the Move stat limits distance, and the clock limits time (4.1). Recommended: yes.
2. Camera: locked camera first, push-in later (4.7). Recommended: yes.
3. Which map to try it on first. Suggested: a small Proving Grounds map such as Thistle Rise (`pg_1`).
