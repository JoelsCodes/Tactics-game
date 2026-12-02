# Playing a voiced scene in the game

Every engine does the same five things with the manifest (`<scene>.json`):

1. Load the manifest and the line files (they sit next to it).
2. For each line: show the speaker's name and portrait, play its audio file.
3. While it plays, show the subtitle cue whose `[start, end]` contains the playback time (times are relative to the line).
4. Drive the mouth from `visemes`: find the last `[time, shape]` at or before the playback time and show that mouth sprite (or set the jaw to `mouth_open[shape]`).
5. Advance: either on a click/button (dialogue boxes) or automatically when the line ends plus `pause_after` (cinematic cutscenes; `start` gives each line's place on the timeline, and a negative gap means an interruption that starts before the previous line ends).

Also give players a skip button (stop audio, jump to the next line) and a subtitle toggle, and keep voice on its own volume slider (voice usually sits a little above music).

Find the project's engine first and write the player in its own style; the sketches below show the shape.

## Mouth sprites

Rhubarb-style shapes: draw up to 9 mouths (`X` rest, `A` closed M/B/P, `B` slightly open, `C` open, `D` wide, `E` rounded, `F` puckered, `G` F/V, `H` L). Fewer is fine. Common reductions:

- 2 frames (PS1 style): closed for `X A`, open for everything else.
- 3 frames: closed `X A G`; half `B E F H`; open `C D`.
- 3D jaw: rotate by `mouth_open[shape] * max_angle`, smoothed over ~50 ms.

## Godot 4.2+ (GDScript)

```gdscript
extends Node
# Child nodes: AudioStreamPlayer "Voice", Label "Subtitle", Label "Speaker", AnimatedSprite2D "Mouth"
# (Mouth has animations/frames named X, A, B, ... or map them below)

var scene: Dictionary
var folder := ""
var line_i := -1
var line: Dictionary

func play_scene(manifest_path: String) -> void:
    scene = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
    folder = manifest_path.get_base_dir()
    line_i = -1
    next_line()

func next_line() -> void:
    line_i += 1
    if line_i >= scene.lines.size():
        $Subtitle.text = ""; $Speaker.text = ""; return
    line = scene.lines[line_i]
    $Speaker.text = line.name
    # Load directly (not with load()) because the .ogg files may be added at runtime;
    # if they're imported into the project, load(folder + "/" + line.file) works too.
    $Voice.stream = AudioStreamOggVorbis.load_from_file(folder + "/" + line.file)
    $Voice.play()

func _process(_delta: float) -> void:
    if line.is_empty() or not $Voice.playing: return
    var t: float = $Voice.get_playback_position()
    var sub := ""
    for c in line.cues:
        if t >= c[0] and t <= c[1]: sub = c[2]
    $Subtitle.text = sub
    var shape := "X"
    for v in line.visemes:
        if v[0] <= t: shape = v[1]
        else: break
    $Mouth.play(shape)

func _on_voice_finished() -> void:   # connect Voice.finished
    $Mouth.play("X")
    await get_tree().create_timer(line.pause_after).timeout
    next_line()

func _unhandled_input(e: InputEvent) -> void:
    if e.is_action_pressed("ui_accept"): $Voice.stop(); next_line()   # skip
```

## Unity (C#)

Put the scene folder under `Assets/StreamingAssets/voice/<scene>/` so files load at runtime, or import the clips and reference them by name.

```csharp
// Minimal: parse with JsonUtility-friendly classes (cues/visemes arrive as arrays of arrays, so use
// Newtonsoft Json.NET, available as com.unity.nuget.newtonsoft-json, to read them as List<List<object>>).
IEnumerator PlayLine(Line line, string folder) {
    using var req = UnityWebRequestMultimedia.GetAudioClip("file://" + Path.Combine(folder, line.file), AudioType.OGGVORBIS);
    yield return req.SendWebRequest();
    voice.clip = DownloadHandlerAudioClip.GetContent(req);
    speaker.text = line.name;
    voice.Play();
    while (voice.isPlaying) {
        float t = voice.time;
        subtitle.text = CueAt(line, t);      // cue with start <= t <= end
        mouth.sprite = mouths[ShapeAt(line, t)]; // last viseme with time <= t
        yield return null;
    }
    mouth.sprite = mouths["X"];
    yield return new WaitForSeconds(line.pause_after);
}
```

## Python / pygame

```python
import json, pygame, os

def play_scene(manifest_path, screen, font, mouths):  # mouths: {"X": Surface, "A": Surface, ...}
    scene = json.load(open(manifest_path, encoding="utf-8"))
    folder = os.path.dirname(manifest_path)
    clock = pygame.time.Clock()
    for line in scene["lines"]:
        snd = pygame.mixer.Sound(os.path.join(folder, line["file"]))
        ch = snd.play()
        t0 = pygame.time.get_ticks()
        while ch.get_busy():
            for e in pygame.event.get():
                if e.type == pygame.KEYDOWN and e.key in (pygame.K_SPACE, pygame.K_RETURN):
                    ch.stop()  # skip
            t = (pygame.time.get_ticks() - t0) / 1000
            sub = next((c[2] for c in line["cues"] if c[0] <= t <= c[1]), "")
            shape = "X"
            for vt, vs in line["visemes"]:
                if vt <= t: shape = vs
                else: break
            # draw background, portrait, mouths[shape], line["name"], sub ...
            pygame.display.flip(); clock.tick(60)
        pygame.time.wait(int(line["pause_after"] * 1000))
```

Initialise the mixer at the manifest's rate for best quality: `pygame.mixer.init(frequency=scene_rate)` (24000 by default).

## JavaScript (Phaser, Pixi, plain HTML)

```js
async function playScene(url) {
  const scene = await (await fetch(url)).json();
  const base = url.slice(0, url.lastIndexOf('/') + 1);
  for (const line of scene.lines) {
    const audio = new Audio(base + line.file);
    speakerEl.textContent = line.name;
    await audio.play();
    await new Promise(done => {
      const tick = () => {
        const t = audio.currentTime;
        subtitleEl.textContent = (line.cues.find(c => t >= c[0] && t <= c[1]) || [,, ''])[2];
        let shape = 'X'; for (const [vt, vs] of line.visemes) { if (vt <= t) shape = vs; else break; }
        mouthEl.src = `mouths/${shape}.png`;
        if (audio.ended) done(); else requestAnimationFrame(tick);
      };
      tick();
    });
    await new Promise(r => setTimeout(r, line.pause_after * 1000));
  }
}
```

Safari can't play OGG Vorbis in some versions: render with `--format both` and fall back to the WAV (`file_wav`) there.

## Ren'Py

Use `voice "voice/intro/intro_01_kane.ogg"` before each line of dialogue (Ren'Py plays OGG natively), with the line's text as the say statement. The manifest's `text` gives the matching dialogue.
