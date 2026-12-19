# Bohemian Rhapsody Experience Reborn

A preservation player for **The Bohemian Rhapsody Experience**, the 2016 Android VR app by Google, Enosis VR and Queen.
The original was built to stop working in July 2017. This brings it back on Steam Frame and SteamVR headsets.

**None of the original is included.** No music, video, artwork or app files. You need your own copy of the original
Android app, and the converter turns it into a data file on your own machine.

This is an unofficial fan project. It isn't affiliated with or endorsed by Queen, Google or Enosis VR.

## What you need
- Your copy of the original app, version 1.0 (build 15): the `.xapk`, or the `.apk` **and** its `.obb`.
  The `.apk` alone isn't enough; the show itself is in the `.obb`.  APKPure is a good place to start looking.
- A Steam Frame, or a PC with SteamVR and a headset. It also runs flat in a window.

## Setup
**Windows**
1. Unzip the Windows download into a folder.
2. Drag your `.xapk` onto `bhe-converter.exe` (or put it in the folder and double-click). It takes a few minutes, once.
3. Start SteamVR, then run `BoRhapVR.exe`.

**Steam Frame**
1. Unpack the SteamFrame download into a folder on the headset and put your `.xapk` in it.
2. In a terminal in that folder: `./bhe-converter`
   (Or convert on a PC and copy `BoRhapVR-data.pck` over. It works on every system.)
3. Add `Run-SteamFrame.sh` to Steam as a non-Steam game.

**Mac** (plays in a window; SteamVR doesn't run on macOS): follow `START HERE.txt` in the macOS download.

**Linux PC / Steam Deck**: the same with the Linux download. Run `./bhe-converter`, then `./BoRhapVR.x86_64`.

## Controls
| | Start / skip | Pause |
|---|---|---|
| VR | any button | B or menu |
| Flat | Space, click or any gamepad button | Space or Start (Esc quits) |

Look around. Things react to your gaze.

## If something's wrong
- **Opens on the monitor instead of the headset:** set SteamVR as the active OpenXR runtime in SteamVR's settings.
- **Black in the headset on Windows:** run `BoRhapVR-Vulkan.bat`.
- **The log:** `%APPDATA%\BoRhapVR\logs\godot.log` on Windows, `~/.local/share/BoRhapVR/logs/godot.log` on Linux.

## Options
Put these after `--`, for example `BoRhapVR.exe -- --trivia=all`.
- `--trivia=all` shows all five trivia cards. `--trivia=random` picks two, as the original app did.

## Building
- **Player:** open this folder in Godot 4.8 and export.
- **Converter:** `converter/build.sh` (see the notes at the top of it).
- **Downloads:** GitHub builds all four on every code change (Actions tab). Publishing a release, such as `v1.01`, builds them with that version number and attaches them to it.
- **Test mode:** `BoRhapVR -- --sim --sweep --out=/tmp --shots=42@0,118@-20@5@60` fast-forwards and saves frames (`time@yaw@pitch@fov`).

See `THIRD-PARTY.txt` for the open-source software used.
