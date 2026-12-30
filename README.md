# EdgeSwipe

Hold **Command** and slide one finger up or down the side of your trackpad to change brightness or volume.

| Hold either Command and swipe | Changes |
| --- | --- |
| Left edge | Brightness |
| Right edge | Volume |

You get the normal macOS volume and brightness overlay, and the pointer stays still while you swipe. A thumb resting at the bottom of the trackpad is ignored, and Command shortcuts work as usual.

## Install with Homebrew

```bash
brew install NoahArram/tap/edge-swipe
```

```bash
brew services start edge-swipe
```

This builds from source, so you need the Command Line Tools. Then allow it under Accessibility (see below). After a `brew upgrade` you may need to remove it from that list and allow it again. To remove it, run `brew services stop edge-swipe` and then `brew uninstall edge-swipe`.

Use Homebrew or the script below, not both, or the tool runs twice.

## Install from source

Tested on macOS 27.0.1 on Apple silicon; other versions are untested. Needs the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/NoahArram/edge-swipe.git
```

```bash
./edge-swipe/install.sh
```

The script builds from source, runs the tests (where there are any), installs, and starts it at login.

## Permission

**System Settings → Privacy & Security → Accessibility → EdgeSwipe.** It starts working as soon as you allow it.

The installer signs with your `Apple Development` certificate if you have one (or set `IDENTITY`). Without one it signs ad-hoc, and macOS may ask you to grant the permission again after a rebuild.


## Settings

```bash
defaults write uk.noaharram.EdgeSwipe edge -float 0.12
```

```bash
defaults write uk.noaharram.EdgeSwipe step -float 0.06
```

`edge` is how much of the trackpad width counts as a side, and `step` is how far you slide for one level. Changes apply on the next swipe. For troubleshooting, set `debug -bool true`, restart it, and read `~/Library/Logs/EdgeSwipe.log`.

## How it works, and limits

- At rest it only watches modifier keys. It reads the trackpad only while Command is held.
- Finger positions come from Apple's **private** `MultitouchSupport` framework, so a macOS update could break it.

## Uninstall

```bash
./edge-swipe/uninstall.sh
```

## Files

- `Gesture.swift`: the swipe rules, with tests in `test.swift`
- `main.swift`: event taps, trackpad and media keys

## License

[MIT](LICENSE)
