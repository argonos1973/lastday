# Destruction recordings

All sources are [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
The game uses filtered, edited mono mixes, not the source files.

| Cue | Recording and author | HQ source |
| --- | --- | --- |
| `tree_fall.wav` | [Tree cut, crack and fall in forest](https://freesound.org/people/kyles/sounds/637910/) by kyles | [trunk.mp3](https://cdn.freesound.org/previews/637/637910_612689-hq.mp3) |
| `tree_fall_small.wav` | [Dead tree cracking and falling to ground in forest #2](https://freesound.org/people/ozymandias37/sounds/867720/) by ozymandias37 | [pine.mp3](https://cdn.freesound.org/previews/867/867720_11162537-hq.mp3) |
| `wall_break.wav` | [Bricks/Stones/Rocks/Gravel Falling](https://freesound.org/people/iwanPlays/sounds/567249/) by iwanPlays, using CC0 recordings by adamgryu, AlanCat and spookymodem | [bricks.mp3](https://cdn.freesound.org/previews/567/567249_7108319-hq.mp3) |
| `building_collapse.wav` | [Building being torn down in Aachen, Germany](https://freesound.org/people/ShoddyRanger977/sounds/722046/) by ShoddyRanger977 | [aachen.mp3](https://cdn.freesound.org/previews/722/722046_8943771-hq.mp3) |
| `building_collapse.wav` | [Falling Rock](https://freesound.org/people/spookymodem/sounds/202098/) by spookymodem | [rock.mp3](https://cdn.freesound.org/previews/202/202098_3756348-hq.mp3) |
| `building_collapse.wav` | [avl06](https://freesound.org/people/blaukreuz/sounds/162673/) by blaukreuz | [rubble.mp3](https://cdn.freesound.org/previews/162/162673_623488-hq.mp3) |
| `shell_burst.wav` | [Firecracker Explosion](https://freesound.org/people/unfa/sounds/609588/) by unfa | [city.mp3](https://cdn.freesound.org/previews/609/609588_1038806-hq.mp3) |
| `shell_burst.wav` | [Distant Explosion](https://freesound.org/people/VanEngelen/sounds/784660/) by VanEngelen | [blast.mp3](https://cdn.freesound.org/previews/784/784660_9285510-hq.mp3) |

Run `python3 tools/audio/build_strike_audio.py <source-directory>` with the
eight MP3s named as above, NumPy and ffmpeg. Import the WAVs without looping
or normalization. The existing `shell_impact.wav` is for hits on metal.
