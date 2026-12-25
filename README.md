<div align="center">

<img src="docs/br3ds-logo.png" alt="BR3DS" width="320">

**Buckshot Roulette, rebuilt in C++ and running natively on 3DS**

![Console](https://img.shields.io/badge/console-New%203DS%20%C2%B7%20XL%20%C2%B7%202DS%20XL-c2185b)
![3D](https://img.shields.io/badge/3D%20slider-supported-7b1fa2)
![Toolchain](https://img.shields.io/badge/toolchain-devkitARM%20%2B%20citro3d-00897b)
![Game files](https://img.shields.io/badge/game%20files-not%20included-555555)

<img src="docs/screenshots/title.png" alt="Title screen" width="260">
<img src="docs/screenshots/gameplay.png" alt="Your turn at the table" width="260">
<img src="docs/screenshots/split-table.png" alt="The experimental split table view" width="200">

</div>

> **Bring your own game.** This repo ships no game files. Models, textures, sounds, music and text are extracted from your copy at build time, so the builds you make are yours alone.

## Install

1. Build `br3ds.cia` (below).
2. Put it on the SD card.
3. Install with FBI. Made for the New 3DS, New 3DS XL and New 2DS XL. The Old 3DS family is experimental: textures load a size smaller, longer sounds play at half the sample rate, and the frame rate is capped at 30.

## Controls

| | |
| --- | --- |
| Choose · Confirm | D-Pad · A |
| Back · No | B |
| Use an item · Read it | Tap it · Hold it on the bottom screen |
| Pick up the shotgun | Tap or swipe up on its stock |
| Quit | START + SELECT |

The bottom screen is a top-down view of your side of the table. Options → Graphics has anti-aliasing, shadows, 3D depth and an experimental **Split Table** view (the dealer's half on top, yours below).

## Multiplayer

MULTIPLAYER on the title: 2 to 4 players with bots, local wireless or online. Online works from the start; you can also [run your own server](server/README.md). So far it has only been tried on emulated consoles.

## Build

Built from game version **v2.2.0**, multiplayer included. Needs devkitPro (3DS), makerom, bannertool, Python 3, ffmpeg, Godot 4.1 and 4.5 (for the headless scene dumps), and from your own copy:

- `Game Files/`: the Godot project of v1.2.0, the base
- `local/update/raw/` and `local/update/project/`: v2.2.0, unpacked, and the same converted to a Godot project

```
python -m venv tools/.venv && tools/.venv/Scripts/pip install -r tools/requirements.txt
make assets && make cia
```

Without the v2.2.0 files, `make assets` packs v1.2.0 alone: no multiplayer, and the older heaven and credits.

`make dev=0 cia` builds a release without the developer tools.

---

Built with devkitPro, citro3d, citro2d, makerom and [3ds-bannertool](https://github.com/carstene1ns/3ds-bannertool).
Buckshot Roulette is © Mike Klubnika. Unofficial fan project; not affiliated.

*Made with a lot of help from AI (Claude). I'm a college student and didn't have the time to write all of it by hand.*
