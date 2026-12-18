# The Bohemian Rhapsody Experience - Godot rebuild

Native rebuild of the 2016 Google / Enosis VR / Queen Cardboard app for Steam Frame, SteamOS/Linux and Windows.
No Cardboard SDK, no 32-bit code, no expiry date.

**Code only.** No music, artwork or original app data is in this repo. You need your own copy of build 15
(`com.withgoogle.bohemianrhapsody`, APK + `main.15` OBB).

## How it works
`tools/convert.py` reads the project AssetRipper exports and turns it into plain data: scene graph, meshes, sprites,
materials, sampled animation curves, baked GAF (Flash) and Spine characters, and the master timeline.
The Godot side (`src/`) is a small Unity-like runtime plus ports of the show scripts.

| File | What |
|---|---|
| `src/world.gd` | Builds the scene, runs the timeline, sky, video |
| `src/comps.gd` | Renderers, animator, GAF/Spine player, every show script |
| `src/go.gd` | GameObject stand-in |
| `src/umat.gd` + `shaders/` | Materials, ported from the original GLSL |
| `src/main.gd` | OpenXR, audio, menu, test mode |
| `tools/gaf.py`, `tools/spine.py` | Format readers |

## Building
1. Export the APK + OBB data with AssetRipper (reassemble the `.splitN` files first).
2. Decode the three audio clips to WAV.
3. `BR_ASSETS=<ExportedProject/Assets> python3 tools/convert.py`
4. `python3 tools/media.py <ExportedProject/Assets> <obb>/assets <wav folder>`
5. `BR_ASSETS=<ExportedProject/Assets> python3 tools/intro.py .` (opening screens; rename `IntroCards_TapToContinue.png` to `title.png`)
5. Open in Godot 4.8, set `tex/` to VRAM Compressed + High Quality + Mipmaps, export.

Needs Python with numpy, Pillow and PyYAML, plus ffmpeg.

## Test mode
`BoRhapVR -- --sim --sweep --out=/tmp --shots=42@0,118@-20@5@60` fast-forwards and saves frames (`time@yaw@pitch@fov`).
`-- --auto --from=180` starts at that second.
