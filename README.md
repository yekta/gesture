<img src="assets/favicon.svg" width="64" height="64" alt="">

# Gesture

Trackpad gestures for the Mac. A simple, free and open-source alternative to BetterTouchTool, under the MIT license.

<img src="docs/gestures.png" width="560" alt="The list of gestures, each with a picture of what the fingers do and what it does">

- **You see what it does.** Every gesture is a small moving picture next to the thing it does. One list, no nested menus.
- **77 gestures.** Swipes, taps, double taps, clicks, holds, pinches, spreads and rotations with up to five fingers, swipes in from an edge, slides along one, taps and clicks in the corners, and resting some fingers while another taps.
- **Does what you need.** Presses shortcuts, moves and resizes windows, controls the Mac, clicks, opens apps, files and links, types text, and runs commands, AppleScripts and Shortcuts. One gesture can do several of these in a row.
- **Per app.** The same gesture can do something else in one app, or nothing there.
- **Brings your BetterTouchTool gestures.** It finds them on your Mac and adds them in one click.
- **Everything from the command line.** The `gesture` command comes with the app and does all the app does, so you can ask an AI to set your gestures up.
- **Native.** A menu bar app in stock macOS controls. It reads the trackpad only while fingers are on it.

## Install

Download `Gesture.zip` from the [latest release](https://github.com/yekta/gesture/releases/latest), unzip it and move **Gesture** to Applications. Or paste this in Terminal, which does the same and opens it:

```sh
curl -fsSL https://raw.githubusercontent.com/yekta/gesture/main/scripts/install.sh | sh
```

The first steps walk you through the rest: letting it press shortcuts and move windows, and picking your first gestures. macOS keeps that under **System Settings → Privacy & Security**: a switch under **Accessibility**, or from macOS 27 a list called **System & App Protection Override**, where you add Gesture with **+**. Only emptying the Trash needs one more: macOS asks whether Gesture may control Finder.

The app is signed and notarized, so the access stays through updates. It checks for new versions by itself: **Install and Restart** updates it in place.

## The command line

Opening the app from Applications puts `gesture` in `/opt/homebrew/bin` or `/usr/local/bin`. If neither can be written to, **Install…** in the settings does it with your password.

```sh
gesture help                                                  # all there is
gesture list                                                  # your gestures
gesture set 3-finger-swipe-left --shortcut ctrl+shift+tab
gesture set 4-finger-swipe-up --window maximize
gesture set 3-finger-tap --nothing --app Blender
gesture set 5-finger-tap --open Notes --wait 0.5 --shortcut cmd+n
gesture import bettertouchtool
gesture status                                                # whether it works, and what is missing
```

To have an AI do it, tell it what you want and to start with `gesture help`. Commands that print something take `--json`.

The gestures are in `~/Library/Application Support/Gesture/config.json`. Changes to it work right away too.

## With macOS's own gestures

macOS has gestures of its own, like swiping between spaces with three or four fingers. If one of yours is the same, both happen, so Gesture tells you which to turn off in **System Settings → Trackpad**.

BetterTouchTool would act on the same gestures too. Gesture waits while it runs, and offers to quit it.

## What it doesn't have

Force clicks, drawings, and gestures that follow your fingers, like changing the volume by sliding.

## Building

Needs Xcode 26 or later.

```sh
scripts/build-app.sh --open   # builds build/Gesture.app and opens it
swift test                    # tests how touches become gestures
```

Every push to `main` is built and published as a [GitHub release](https://github.com/yekta/gesture/releases).

## License

MIT.
