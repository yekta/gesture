## What is this?

Gesture is a Mac app for trackpad gestures: the user picks what the fingers do and what happens
then. It reads the trackpad's touches with macOS's private MultitouchSupport framework, turns them
into gestures itself, and does their actions. It is an open-source and much simpler alternative to
BetterTouchTool's trackpad gestures, under the MIT license.

| Part | Where | What it does |
| --- | --- | --- |
| Core (`Sources/GestureCore`) | Inside the app and the command | The gestures, the actions, the config file and the recognizer. No AppKit, so it is tested on its own |
| App (`Sources/GestureApp`) | The user's Mac | The trackpad, the actions, the menu bar item and the window |
| Command (`Sources/GestureCLI`) | Inside the app, linked into the shell's path | Everything the app does, from the command line |
| Multitouch (`Sources/CMultitouch`) | Inside the app | The private functions, in C, looked up when the app runs |

The binaries are GestureApp and GestureCLI in the package, since `Gesture` and `gesture` are one
file on a Mac's disk. `scripts/build-app.sh` gives them their names.

## Repo Structure:

### Sources/GestureCore

- `Gesture.swift`: every gesture and its name, like `3-finger-swipe-left`. The names are in users'
  config files, so they don't change. `Gesture(parsing:)` takes them written loosely.
- `Action.swift`, `KeyCombo.swift`: what a gesture can do, each a kind and a value, like
  `shortcut` and `cmd+t`.
- `Config.swift`, `ConfigStore.swift`: the gestures and settings, in
  `~/Library/Application Support/Gesture/config.json`. A `Rule` is a gesture with its actions; it
  is known by its gesture, app and held keys. The app and the command both write the file, under a
  lock, and the app watches it. `GESTURE_HOME` moves the folder, for trying things out.
- `Recognizer.swift`: frames of touches in, gestures out, in millimeters, so that every trackpad
  feels the same. It looks only for the gestures in use: a tap waits for a second one only when
  there is a double tap. A hand holding the Mac by its sides isn't fingers. It also says when apps
  must not scroll, from the first fingers that may be a gesture.
- `ScrollGate.swift`: which scroll events reach the apps then, so that they always get whole scrolls.
- `SimulatedTouches.swift`: the touches of a hand doing each gesture, for the tests and for
  `gesture perform`.
- `BetterTouchTool.swift`: reads BetterTouchTool's gestures from a copy of its database, or from an
  exported preset, by its numbers for triggers and actions.
- `AccessGuide.swift`: how the access is given on this macOS, in System Settings' own words. macOS 27
  replaced the switch under Accessibility with a list that apps are added to.
- `SystemGestures.swift`: the gestures macOS has turned on, to say which are also the user's.
- `Control.swift`: how the command talks to the app: lines of JSON over a socket in the folder.

### Sources/GestureApp

- `TrackpadEngine.swift`: the touches of every trackpad, on the framework's thread, and an event
  tap for the trackpad's clicks and scrolling on a thread of its own, which keeps those that are
  gestures from the apps.
- `ActionRunner.swift`, `WindowMover.swift`: do the actions. Windows move through Accessibility.
- `AppModel.swift`: the state all views and the command show. What can change outside of the app,
  like Accessibility access, is looked at every second.
- `Permissions.swift`: Accessibility, which is all it needs.
- `CommandLineTool.swift`: links the command into `/opt/homebrew/bin` or `/usr/local/bin`, only
  when the app is in Applications.
- `ControlHandler.swift`: answers the command.
- `Updater.swift`: checks the latest GitHub release at launch and every six hours. Installing it
  checks that it is signed by the team (44R7KF7645), swaps the app and restarts it.
- `Views/`: the window. `TrackpadPicture.swift` draws any gesture, moving under the pointer and in the
  editor. `WelcomeView.swift` is the first steps, with the access the app needs.

### Resources, assets and scripts

- `Resources/AppIcon.icon`: the app icon, made for Icon Composer. `assets/favicon.svg` is the same
  icon as a flat SVG.
- `scripts/build-app.sh`: builds `build/Gesture.app`, universal, signed with the Developer ID
  certificate named by `SIGN_IDENTITY`, or ad hoc without it.
- `scripts/release-version.sh`: the version of a commit: `VERSION` and the number of commits.
- `scripts/install.sh`: installs the latest release into /Applications from Terminal.

## General Rules:

- Keep it simple. Do not overcomplicate things. Someone who has never seen the app understands
  every screen at first sight: plain words, a picture for each gesture, no settings nobody asked
  for.
- Everything the app does, the command does too. A change to one comes with the other, and with
  `Help.swift`, which is also what an AI reads to use it.
- The recognizer and what gestures feel like belong in `GestureCore`, where they are tested. A new
  gesture gets its touches in `SimulatedTouches.swift`; the tests then check that it is seen as
  itself among all others.
- Nothing slow runs on the touches' thread or in the event tap, which macOS turns off when late.
- The app looks like the current macOS: stock AppKit and SwiftUI controls in the system's colours.
- Do not leave paragraphs of comments on top of the code. Prefer clear names; keep the comments
  that are needed concise. Comments move with the code.
- Use guard statement patterns in any code you write.
- Do not write useless tests; tests cover input/output behaviour.
- Reinvent the wheel but do not reinvent the car. A simple problem gets no new library.
- Do not insert yourself into our code, commits or PRs in any way.
- Never commit or push unless asked to.
- After you make code changes, run the checks below and fix what they raise.

## Development

Needs a Mac with Xcode 26 or later (for the icon).

    scripts/build-app.sh --open      # builds and opens build/Gesture.app
    swift test                       # the core's tests

The app needs Accessibility access, which macOS 27 calls System & App Protection Override. A local build is signed ad hoc, so each one is a new app to
macOS: remove the old entry under System Settings → Privacy & Security and add the new one. Releases are signed with the Developer ID, so their access stays through updates. Set
`GESTURE_HOME` to a folder of your own to keep a local build off your real gestures.

`build.yml` tests and builds pull requests. On `main`, `release.yml` tests, builds and publishes
the app as a GitHub release. With the repository's signing secrets (`APPLE_CERTIFICATE` and
`APPLE_CERTIFICATE_PASSWORD`, the Developer ID Application certificate as a base64 .p12 and its
password; `APPLE_API_KEY`, `APPLE_API_KEY_ID` and `APPLE_API_ISSUER_ID`, an App Store Connect API
key) it signs and notarizes the app; without them it signs it ad hoc. They come from
`~/apple-signing` on the dev machine, whose README.md says which file is which secret.

## Commit Messages

Commit messages start with the part of the system they touched, followed by a short imperative
sentence describing the change:

    core: Wait for a second tap only with a double tap
    app | cli: Open files and links

The parts are `core`, `app` and `cli`. Use `ci` for the workflows and scripts and `docs` for
README.md and AGENTS.md.

The title should be concise. The description explains the work in more detail (only if
required) while still being concise. Use simple language, do not try to sound smart.
