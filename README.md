# Dune

A fluffy cat that lives on your Mac's desktop. It walks along the bottom of the screen, jumps on the Dock, naps, grooms, chases a butterfly and stops to look at you.

![Sprite sheet](docs/sprites.png)

## Run it

Needs macOS 13 or later, and Xcode to build.

```bash
Scripts/build-app.sh && open build/Dune.app
```

The cat icon in the menu bar has every action, the size, "Open at Login" and Quit.

- **Click** the cat to pet it, **drag** it to carry it around, **right-click** for the menu.
- Clicks next to the fur go through to whatever is behind.

## Test mode

Choose **Test Mode** in the menu, or start with `open build/Dune.app --args --test`. A panel shows a button for each action and the cat only does what you ask. These shortcuts work from any app while test mode is on:

| Shortcut | Action | Shortcut | Action |
|---|---|---|---|
| ⌃⌥1 | Look at me | ⌃⌥7 | Sleep |
| ⌃⌥2 | Sit | ⌃⌥8 | Groom |
| ⌃⌥3 | Stand | ⌃⌥9 | Stretch |
| ⌃⌥4 | Walk | ⌃⌥0 | Play with the butterfly |
| ⌃⌥5 | Run | ⌃⌥P | Pet |
| ⌃⌥6 | Jump on / off the Dock | ⌃⌥C | Come to the pointer |

If your Dock is hidden, test mode shows a practice Dock to jump on.

From a terminal, `open dune://sleep` triggers any action (`look sit stand walk run jump sleep groom stretch play pet come`), and `open dune://test` toggles test mode.

```bash
swift test                                                       # behaviour and physics
build/Dune.app/Contents/MacOS/Dune --snapshots build/snapshots   # a picture of every action
```

## The Dock

macOS does not tell apps where the Dock is. Dune estimates it from your Dock settings and running apps. For an exact position, choose **Find the Dock Precisely…** and allow Accessibility access. An auto-hidden Dock counts as a place to jump while it is showing.

## How the sprites are made

`SpriteForge` measures the coat colours in the photos and poses a small 3D cat, then turns each pose into 92×72 pixel art: one flat colour per pixel, four tones per area, no stray pixels, a dark outline, and eyes, nose and mouth placed pixel by pixel.

```bash
Scripts/sprites.sh              # rebuild the sheet and icon
Scripts/sprites.sh walk run     # preview some animations in .build/preview.png
Scripts/sprites.sh --photos     # measure the colours again from Photos/1.jpg to 6.jpg
```

Poses are in `Sources/SpriteForge/Animations.swift`, markings in `Render.swift`. The photos are not in the repository; the colours taken from them are in `Resources/palette.json`.

## Builds

GitHub Actions tests and builds a universal app on every push to `main` and every pull request (download `Dune` from the run). Pushing a tag such as `v0.1.0` also creates a release. The app is not notarized, so the first time you open a downloaded copy, allow it in System Settings > Privacy & Security.
