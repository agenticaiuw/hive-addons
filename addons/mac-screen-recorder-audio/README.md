# Mac Screen Recorder with System Audio (`mac-screen-recorder-audio`)

Native macOS `ScreenCaptureKit` screen + system audio (+ optional microphone) recorder CLI (`hive-record`) and interactive Hive UI panel — packaged as a Hive Marketplace add-on (replaces old global rule `R38`).

## Why

macOS built-in `screencapture` omits desktop/system audio unless you install virtual audio routing drivers. Apple's `ScreenCaptureKit` captures display/window/app video plus system audio (48 kHz stereo AAC) natively with zero extra drivers.

## Build & Install Locally

Requires macOS 13+ (`--mic` uses ScreenCaptureKit microphone capture on macOS 15+) and Xcode Command Line Tools (`swiftc`).

```sh
./build.sh
# Builds executable at ~/.config/hive/addons/mac-screen-recorder-audio/bin/hive-record
```

Or with Swift Package Manager:

```sh
swift build -c release
```

## CLI Usage

```sh
# Check Screen Recording (and optional mic) permissions
hive-record check --request --json

# List displays, windows, and running apps
hive-record list --json

# Record main display with system audio (default on) for 10 seconds
hive-record record --duration 10 --out ~/Movies/demo.mp4 --json

# Record a specific app or window with system audio + mic in HEVC
hive-record record --app Safari --system-audio --mic --codec hevc --json
```

Stop an untimed recording cleanly with `Ctrl-C` (`SIGINT`), `SIGTERM`, or `q` + Return when `--stdin-stop` is enabled so `AVAssetWriter` finalizes the `.mp4`/`.mov` container.
