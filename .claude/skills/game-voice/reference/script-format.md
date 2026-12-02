# Scene script format

A scene is one JSON file. Smallest working scene:

```json
{
  "scene": "first_meeting",
  "cast": { "MIRA": { "voice": "af_heart" } },
  "lines": [ { "who": "MIRA", "text": "Oh! I didn't hear you come in." } ]
}
```

## Top level

| key | meaning |
|---|---|
| `scene` | short name; becomes the folder and file prefix (`first_meeting_01_mira.ogg`) |
| `title` | display title, copied into the manifest |
| `defaults` | scene-wide settings, below |
| `pronounce` | `{"Aelra": "Ell-rah"}`: respellings applied to the spoken text only (subtitles keep the real spelling). Whole words, case-insensitive. |
| `cast` | characters, keyed by an ID you use in `who` |
| `lines` | the dialogue, in order |
| `note` | free text for you; ignored |

### defaults

| key | default | meaning |
|---|---|---|
| `filter` | none | filter(s) applied to every line after the character's own, e.g. `"ps2"` or `["room", "ps2"]` |
| `gap` | 0.35 | seconds of silence after each line (in the timeline) unless a line sets `pause_after` |
| `sentence_gap` | 0.28 | silence between sentences inside one line |
| `speed` | 1.0 | multiplies every line's pace |
| `loudness` | -20 | target speech loudness in dBFS. Lines are levelled to this so nobody is louder than anyone else. |
| `format` | `"ogg"` | `"ogg"`, `"wav"` or `"both"` |
| `rate` | 24000 | output sample rate. 24000 is the model's own; use 44100/48000 only if the engine insists |

## Cast member

| key | meaning |
|---|---|
| `voice` | a voice name, or a blend: `"af_heart:0.6+bf_emma:0.4"` (weights are normalised). Blends make a voice no other game has. |
| `name` | display name for subtitles (defaults to the ID) |
| `speed` | pace multiplier, e.g. 0.9 for a slow old man |
| `pitch` | semitones, e.g. -3 for a big villain, +2 for a child or fairy. Pace is kept. Beyond about ±4 it starts to sound processed, which can suit monsters and spirits. |
| `gain` | dB added to this character's level (e.g. -3 for someone shy) |
| `filter` | the character's own filter(s), e.g. `"radio"` for someone always on comms |
| `emotion` | the character's default emotion preset |
| `lang` | override the language (rarely needed; it comes from the voice) |
| `color` | optional subtitle colour, copied to the manifest for the game to use |
| `note` | free text; ignored |

## Line

| key | meaning |
|---|---|
| `who` | cast ID (required) |
| `text` | what's said (required). Everything except `[tags]` is spoken. |
| `id` | optional; defaults to `01`, `02`... in order. Set explicit IDs if lines may be reordered later. |
| `emotion` | preset, below |
| `speed`, `pitch`, `gain` | added on top of the character's values for this line only |
| `filter` | extra filter(s) for this line (e.g. the hero speaks once through a radio) |
| `voice` | override the voice for this line (e.g. a character disguised) |
| `pause_before` | extra seconds before the line, added to the previous line's gap. Negative tightens the gap; go past the gap (e.g. -0.6 with the default 0.35 gap) to start over the end of the previous line, for an interruption. |
| `pause_after` | seconds after the line (overrides `defaults.gap`) |
| `pronounce` | per-line respellings, merged with the scene's |
| `subtitle` | show this text instead (e.g. a translation, or to hide a respelling) |
| `phonemes` | expert: speak these IPA phonemes instead of the text (subtitles still show `text`) |
| `note` | free text, e.g. stage directions or a camera note. Not spoken. |

### Tags inside `text`

| tag | effect |
|---|---|
| `[beat]` or `[pause]` | 0.45 s pause |
| `[short pause]` or `[breath]` | 0.25 s |
| `[long pause]` | 1.0 s |
| `[pause 0.8]` or `[0.8]` | that many seconds |

Unknown tags are ignored (and warned about), never spoken.

### Writing for the voice

- Punctuation is the main acting tool. `...` hesitates, `!` lifts, `?` rises, `,` breathes, `.` lands.
- Write numbers and symbols the way they're said if it matters: "ninety-four percent", "Unit seven".
- Avoid ALL CAPS for loudness (it may be spelled out); use the `shout` or `angry` emotion.
- Interjections work if spelled as words: "Hah.", "Hmm...", "Ugh!", "Oh, no."
- Keep a line under roughly 2 to 3 sentences; split long speeches into several lines.

## Emotion presets

They nudge pace, pitch and loudness; the words do the real acting.

`neutral`, `calm`, `warm`, `sad`, `tired`, `serious`, `menacing`, `urgent`, `excited`, `happy`, `playful`, `scared`, `angry` (adds grit), `shout` (louder, grit), `quiet`, `whisper` (softer and airy; Kokoro can't truly whisper), `dying` (slow, soft, airy).

## Filters

| filter | sound |
|---|---|
| `ps2` | early-2000s console cutscene: a bit dull, compressed, light codec grit, small room |
| `ps1` | late-90s console: lo-fi, crunchy, about 11 kHz |
| `room` | small room, makes dry voices sit in a scene |
| `hall` | large hall, throne room, cathedral |
| `cave` | cave or tunnel with a slapback echo |
| `radio` | walkie-talkie or comms, with squelch clicks in and out (timing shifts are handled) |
| `phone` | telephone |
| `helmet` | inside a helmet or mask |
| `megaphone` | PA, megaphone, announcer |
| `distant` | shouting from far away |
| `robot` | robot or AI: ring-modulated and metallic |
| `monster` | growly creature (pair with negative pitch) |
| `ghost` | spirit, memory or dream: airy, echoing |
| `airy` | softens and airs out a quiet line |

Filters chain in order. Typical: character `"radio"` plus scene `"ps2"`.

## Voices

Quality grades are Kokoro's own (from its VOICES.md). The descriptions are rough guides; audition to be sure.

| voice | accent | grade | rough character |
|---|---|---|---|
| af_heart | US female | A | warm, expressive; the best voice |
| af_bella | US female | A- | bright, lively |
| af_nicole | US female | B- | soft, breathy, close |
| af_aoede, af_kore, af_sarah | US female | C+ | gentle / clear / calm, mature |
| af_alloy, af_nova | US female | C | even / crisp |
| af_sky | US female | C- | airy, youthful |
| af_jessica, af_river | US female | D | casual |
| am_michael | US male | C+ | steady everyman hero |
| am_fenrir | US male | C+ | deep, rough |
| am_puck | US male | C+ | playful, youthful |
| am_echo, am_eric, am_liam, am_onyx | US male | D | smooth / plain / young / deep |
| am_santa | US male | D- | jolly old man |
| am_adam | US male | F+ | flat; avoid for leads |
| bf_emma | UK female | B- | polished, composed |
| bf_isabella | UK female | C | warm, refined |
| bf_alice, bf_lily | UK female | D | brisk / soft |
| bm_fable | UK male | C | storyteller, narrator |
| bm_george | UK male | C | older, authoritative |
| bm_lewis | UK male | D+ | deep, measured |
| bm_daniel | UK male | D | soft-spoken |

Other languages (weaker): Spanish `ef_dora`, `em_alex`, `em_santa`; French `ff_siwis`; Italian `if_sara`, `im_nicola`; Brazilian Portuguese `pf_dora`, `pm_alex`, `pm_santa`; Hindi `hf_alpha`, `hf_beta`, `hm_omega`, `hm_psi`.

Male voices are fewer and weaker than female ones. Good tricks for male characters: blend a strong male voice with a little of another (`am_michael:0.8+bm_george:0.2`), or take `am_fenrir`/`bm_george` and adjust pitch by -1 to -3.

## Output and manifest

`render_scene.py` writes into `<out>/<scene>/`:

- `<scene>_<id>_<who>.ogg` (or `.wav`): one file per line, levelled, trimmed, faded.
- `<scene>.json`: the manifest:

```json
{
  "scene": "reactor_breach", "title": "...", "sample_rate": 24000, "duration": 34.1,
  "cast": { "KANE": { "name": "Commander Kane", "voice": "am_michael", "color": "#7fb3ff" } },
  "mouth_open": { "X": 0.0, "A": 0.0, "B": 0.25, "C": 0.6, "D": 1.0, "E": 0.5, "F": 0.35, "G": 0.2, "H": 0.4 },
  "lines": [
    { "id": "02", "who": "KANE", "name": "Commander Kane",
      "text": "Rook, talk to me. What's happening down there?",
      "file": "reactor_breach_02_kane.ogg",
      "start": 8.1, "end": 11.0, "duration": 2.9, "pause_after": 0.35, "emotion": "urgent",
      "cues": [[0.0, 1.08, "Rook, talk to me."], [1.37, 2.68, "What's happening down there?"]],
      "visemes": [[0.0, "X"], [0.12, "F"], [0.2, "E"], [0.31, "B"]] }
  ]
}
```

- `start`/`end`: where the line sits on the scene timeline (use for auto-play cutscenes). For click-to-advance dialogue, ignore them and play lines one by one.
- `cues`: subtitle chunks per sentence, times relative to the line's own start.
- `visemes`: mouth shapes over time, relative to the line's start; each holds until the next. Shapes follow the Rhubarb Lip Sync convention (A closed M/B/P, B slightly open, C open, D wide open, E rounded, F puckered, G F/V, H L, X rest), so existing Rhubarb mouth sprites and plugins work. For a simple jaw or two-frame mouth, use `mouth_open[shape]`.
- `<scene>.srt` / `.vtt`: subtitles for the full timeline, as "Name: text".
- `<scene>_full.ogg`: the whole scene mixed on its timeline, for listening.

Re-render options: `--only 03,05` (others reused), `--no-cache`, `--format both`, `--rate 48000`, `--no-full`, `--models DIR`.
