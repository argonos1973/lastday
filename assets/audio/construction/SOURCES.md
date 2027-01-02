# Construction recordings

These four field recordings are [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
The game uses filtered mono excerpts with edited timing and levels.

| Cue | Freesound recording and author | HQ source |
| --- | --- | --- |
| `handsaw.wav` | [handsaw](https://freesound.org/people/daddy_z/sounds/635376/) by daddy_z | [635376.mp3](https://cdn.freesound.org/previews/635/635376_2345688-hq.mp3) |
| `axe.wav` | [chopping wood_heavy](https://freesound.org/people/ElSchorscho/sounds/847816/) by ElSchorscho | [847816.mp3](https://cdn.freesound.org/previews/847/847816_16937828-hq.mp3) |
| `hammer.wav` | [Hammering the nail](https://freesound.org/people/16F_Panska_Veltrusky_David/sounds/498517/) by 16F_Panska_Veltrusky_David | [498517.mp3](https://cdn.freesound.org/previews/498/498517_10808581-hq.mp3) |
| `fittings.wav` | [05-2 Hammer with nail](https://freesound.org/people/domiscz/sounds/461739/) by domiscz | [461739.mp3](https://cdn.freesound.org/previews/461/461739_7991093-hq.mp3) |

With the four MP3s named as above, NumPy and ffmpeg, run
`python3 tools/audio/build_construction_audio.py <source-directory>`.
Import each WAV as a forward loop, mono at 44100 Hz without normalization or trimming. The gaps
between tools touching the wood are intentional.
