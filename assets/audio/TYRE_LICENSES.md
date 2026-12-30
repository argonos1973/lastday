# Tyre recordings

Both recordings are released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

| Loop | Recording | HQ source |
| --- | --- | --- |
| `tyre_squeal.wav` | [Car peels off](https://freesound.org/people/therisingorder/sounds/271337/) by therisingorder | [peel.mp3](https://cdn.freesound.org/previews/271/271337_2196252-hq.mp3) |
| `tyre_scrub.wav` | [CAR_TYRES_SLIDING_ON_DIRT_2](https://freesound.org/people/TomaszBuga/sounds/728817/) by TomaszBuga | [earth.mp3](https://cdn.freesound.org/previews/728/728817_2364780-hq.mp3) |

Run `python3 tools/audio/prepare_tyres.py <source-directory>` with both MP3s
named as above and ffmpeg on PATH. The clips are filtered, downmixed to mono,
crossfaded and normalized before import. Keep forward looping enabled in Godot.
