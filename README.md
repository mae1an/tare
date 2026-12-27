# Tare

**Your Mac's trackpad is a scale.** Rest a finger on the side, set something down, and a big dial turns to its weight.

| Weighing | Weighed, in dark mode |
|---|---|
| ![The dial turning as an object lands](docs/weighing.png) | ![The dial turned red](docs/weighed-dark.png) |

These pictures use the built-in simulator, which is why the receipt says so.

## Which Macs

Tare opens on every Mac with **macOS 13 or later**, Intel or Apple silicon. To weigh, it needs a trackpad with a force sensor:

- the built-in trackpad of a Force Touch MacBook, or
- a Magic Trackpad 2 or later, on any Mac.

Without one, Tare says so instead of making up a number. It reads the trackpad through a private macOS driver, which a macOS update could change.

## Install

Download `Tare.dmg` from the [latest release](../../releases/latest) and drag Tare to Applications. The app is not signed with a paid Apple certificate, so the first time you open it, go to **System Settings → Privacy & Security → Open Anyway**.

Or build it yourself, with Xcode installed:

```bash
tools/package.sh
```

This makes `dist/Tare.app` and `dist/Tare.dmg`.

## Weigh something

1. Rest one fingertip on the left or right side of the trackpad, lightly.
2. Set the object in the middle and let go of it. Keep the finger down.
3. When the dial turns red, lift everything. The weight stays, and prints on the receipt.

Objects should weigh more than about 10 g. With plastic, glass or wood, which the trackpad cannot see, hold the finger very still. Nothing heavy, wet or sharp.

| Key | What it does |
|---|---|
| Space | Zero with whatever is on the trackpad |
| R | Next object |
| U | Grams, ounces, tola, carats |
| C | Calibrate with a known weight, or a stack of coins |
| L | Hold or free the pointer |
| H | Show or hide the receipt |
| I | What this trackpad can measure |
| F | Full screen |
| Esc | Free the pointer |

You can name each line of the receipt, export it as CSV, or tear it off. Everything stays on your Mac, in `~/Library/Application Support/Tare`.

It is a fun instrument, not a certified scale. Don't use it for medicine or trade.

## Work on it

```bash
swift test
```

```bash
swift run Tare --demo force
```

`--demo alone` simulates fruit put down without a finger, and `--demo none` a trackpad with no force sensor. The tests replay a recording of a real apple on a MacBook Pro.

## Credits

The weighing method, the simulator and the apple recording are adapted from [grampad](https://github.com/Ravi-paribrajak/grampad) by Ravi Paribrajak, under the MIT licence ([full text](LICENSE-grampad.txt)). The idea comes from [TrackWeight](https://github.com/KrishKrosh/TrackWeight) by KrishKrosh, and the touch layout from [OpenMultitouchSupport](https://github.com/Kyome22/OpenMultitouchSupport).

## Licence

MIT. Copyright © 2026 Maelan Dinam.
