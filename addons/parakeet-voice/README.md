# NVIDIA Parakeet TDT 0.6B v3 (`parakeet-voice`)

Local, private, offline speech-to-text add-on for Hive using **NVIDIA Parakeet TDT 0.6B v3 INT8** via `sherpa-onnx` (~640 MB on disk, 25 languages, fast CPU inference).

## Install

- **From Hive Marketplace**: click **Install** on `parakeet-voice` (or ask your Hive agent to install `parakeet-voice`).
- **Desktop CLI**:

```sh
hive addon install parakeet-voice
hive addon status parakeet-voice
```

- **Shared Hive Server**: open `/app/parakeet-voice` and click **Turn on Server Voice** (`POST /api/voice/install`).
