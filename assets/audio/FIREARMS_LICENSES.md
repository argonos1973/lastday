# Firearm sound recordings

These sounds are derived from recordings released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

| Game files | Original recording | Author |
| --- | --- | --- |
| `shotgun_fire.wav` | [Shotgun Shots.flac](https://freesound.org/people/qubodup/sounds/184418/) | qubodup; extracted from a public-domain US government training video |
| `shotgun_pump.wav`, `shotgun_insert.wav` | [Shotgun Reload Sound effects](https://opengameart.org/content/shotgun-reload-sound-effects), `Rack.mp3` and `Subsequent Shells.mp3` | zer0_sol |
| `casing_hard_1.wav`, `casing_hard_2.wav`, `casing_hard_3.wav`, `casing_soft.wav` | [Object_Bullet_Shell_Concrete.wav](https://freesound.org/people/Nox_Sound/sounds/490309/) | Nox_Sound |
| `glass_shatter.wav` | [Glass Break](https://opengameart.org/content/glass-break), `glass_breaking.wav` | Till Behrend (TinyWorlds) |

The cues are trimmed, filtered, converted to mono and peak-normalized with
headroom. Soft ground uses a shorter, muffled casing impact. Firing, pumping,
inserting shells and cases touching the ground are separate playback events.

Rebuild the shotgun and casing cues with `python3 tools/build_firearm_audio.py`.
Use `--source-dir <directory>` to reuse downloaded originals. The script
uses the Freesound HQ previews and the OpenGameArt archive, and requires ffmpeg.
