---
name: game-voice
description: Write and voice game dialogue (cutscenes, story scenes, narration, barks, radio chatter) as natural human-sounding speech, entirely offline and free. Claude writes a JSON scene script with a cast of characters, and the local Kokoro TTS model renders one audio file per line plus a manifest with timing, subtitles (SRT/VTT) and lip-sync mouth shapes. Includes voice blending for unique characters, pitch, pace and emotion presets, and filters (radio, phone, robot, monster, ghost, cave, hall, PS1/PS2-era console grit). Use whenever the game needs spoken lines, voice acting, a narrator or voiced cutscenes.
---

# Game voice acting

You write the scenes; the scripts in `scripts/` (next to this file) turn them into speech. Everything runs on the user's computer, free, with no account or API key. Run scripts with the skill folder's full path, using `python3` (on Windows, `python`).

- `render_scene.py` renders a scene script (JSON) to one audio file per line, a manifest the game loads, subtitles, and a full-scene preview.
- `audition.py` reads one line in many voices (or a blend) so the user can cast a character. `--list` shows every voice with its quality grade, plus filters and emotions.
- `setup_voice.py` is the one-time model download and self-test. `--check` reports whether it's ready.
- `examples/` has four finished scenes to copy from: `reactor_breach` (sci-fi, radio + robot AI), `elder_and_spirit` (fantasy cave, blended ghost voice), `boss_confrontation` (villain with pitch, monster filter, an interruption), `opening_narration` (narrator with pauses, PS1-era filter).
- `reference/script-format.md` is the full scene format and the voice list. **Read it before writing your first scene in a session.**
- `reference/game-integration.md` shows how to play a scene in the game: audio, subtitles, portraits, mouth flaps, skipping.

## First run

If `setup_voice.py --check` says it isn't ready, tell the user the one-time setup (the kit's README has it): `python3 -m pip install kokoro-onnx soundfile numpy`, then `python3 <skill-dir>/scripts/setup_voice.py`, which downloads the free model (about 340 MB, once per computer). Installing packages and downloading the model are the user's call on their own computer, so ask before running them. kokoro-onnx needs Python 3.10 to 3.13.

## Workflow

1. **Know the scene.** What happens, who's in it, the tone, roughly how long. Look at the project for existing story docs, character names, a style guide or earlier scenes in `voice/src/`, and match them. Ask the user only if the scene is genuinely unclear.
2. **Cast it.** Each character gets a voice. Leads should use voices graded B- or better where possible (`af_heart`, `af_bella`, `af_nicole`, `bf_emma`); C/C+ voices are fine for supporting roles. Keep casting consistent across scenes: reuse the same cast block (keep it in `voice/src/cast.json` and copy it into each scene, or note it in the project's docs). For a voice nobody else has, blend two voices and/or shift pitch. To let the user choose, run `audition.py` with a line in the character's mood and offer to play the reel.
3. **Write the script** to `voice/src/<scene>.json`. Write dialogue that sounds spoken: contractions, short sentences, interruptions. The voice's emotion comes mostly from the words and punctuation (`...` hesitates, `!` lifts, `?` rises, commas add breath), so write the feeling into the line, then add an `emotion` preset to nudge pace and pitch. Use `[beat]` and `[pause 0.6]` for dramatic timing. Spell tricky names in `pronounce`. Never put stage directions in the text, because everything outside `[tags]` is read aloud; use `note` for those.
4. **Check** (instant, no audio):
   ```bash
   python3 <skill-dir>/scripts/render_scene.py voice/src/intro.json --check
   ```
   Fix every ERROR; read the warnings (ALL CAPS, brackets read aloud, weak voices for leads, overlong lines).
5. **Render:**
   ```bash
   python3 <skill-dir>/scripts/render_scene.py voice/src/intro.json --out voice
   ```
   Output goes to `voice/intro/`: `intro_01_kane.ogg`, ..., `intro.json` (manifest), `intro.srt`/`.vtt`, `intro_full.ogg` (the whole scene on its timeline). Rendering is fast on CPU (a 30-second scene takes well under a minute) and caches unchanged sentences, so edits re-render quickly. It prints one JSON line with the files and any warnings.
6. **Let the user listen.** You can't hear the result, so offer to open `<scene>_full.ogg` (macOS `open f.ogg`, Windows `start "" f.ogg`, Linux `xdg-open f.ogg`) and ask what to change. Typical fixes: a word mispronounced (add it to `pronounce`), a line too fast or flat (`speed`, `emotion`, rewrite with punctuation), a character sounding wrong (`pitch`, a blend, another voice), timing (`pause_before`/`pause_after`). Re-render only what changed with `--only 03,05`.
7. **Hook it up** if the user wants: read `reference/game-integration.md`, find the project's engine and audio folder, and write the cutscene player or wire the manifest into the existing one. Copy the rendered scene folder into the game's assets if `voice/` isn't already there.

## Era sound

`defaults.filter` applies to every line in the scene, after each character's own filter. For an early-2000s console cutscene feel use `"ps2"`; for late-90s lo-fi use `"ps1"`. Add `"room"` or `"hall"` to place dry voices in a space. Character filters (`radio`, `phone`, `robot`, `helmet`, `monster`, `ghost`, `megaphone`, `distant`, `cave`) go on the cast member or a single line.

## Limits to be honest about

- Kokoro reads; it doesn't act on command. It can't truly whisper, scream, laugh, cry or sing. Emotion presets only adjust pace, pitch, loudness and tone colour. For a laugh or sob, write it as words ("Ha! You really thought...") or suggest a sound effect.
- English (US and UK) is by far the best. Spanish, French, Italian, Portuguese and Hindi voices exist but are weaker. Japanese and Chinese need extra packages that this kit doesn't set up.
- Long monologues sound more natural split into several lines.
- Don't imitate a real person's voice, a real actor's performance or a famous character's catchphrases. Write original characters and dialogue.

## Don't

- Don't render every scene in the game unasked; do the one the user is working on, let them listen, then continue.
- Don't edit the rendered audio by hand; change the script and re-render, so the manifest, subtitles and lip sync stay in step.
- Don't delete `voice/src/`: it's the source of every line. `voice/.voice_cache/` is only a speed-up and can be deleted (or git-ignored) any time.
