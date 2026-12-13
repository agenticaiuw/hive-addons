# Hive Add-ons & Marketplace Registry

Community registry for [Hive](https://github.com/agenticaiuw/hive) add-ons and interactive interfaces, served at:

`https://agenticaiuw.github.io/hive-addons/index.json`

## Included Entries

| Slug | Kind | Description |
| :--- | :--- | :--- |
| `mac-screen-recorder-audio` | Add-on | Native macOS ScreenCaptureKit + system-audio screen recorder (`hive-record` Swift CLI + Hive HTML control panel). |
| `parakeet-voice` | Add-on | Local NVIDIA Parakeet TDT 0.6B v3 INT8 voice dictation via `sherpa-onnx`. |
| `media-trim-studio` | Interface | Interactive tweakable video & audio trim, split, crop, transition, and look timeline powered by `ffmpeg`. |

## Format

- `index.json` lists catalog entries with `slug`, `title`, `description`, `kind`, `category`, `tags`, `oss_engines`, `votes`, `author`, `repo_url`, `tweakable`, `url`, and `sha256` (SHA-256 hex digest of the installed HTML payload).
- Add-on bundles (`addons/*.hive-addon.json`) follow `hive-addon-v1`.
- Standalone interfaces (`interfaces/*.html`) render directly inside Hive's Design Kit & `window.hive` SDK.
