# personal-whisper

A macOS menu bar app (no Dock icon). Press Control+Option to start, talk, press it again to stop: Whisper large-v3-turbo transcribes on this Mac (no network) and the text is pasted at the cursor.

## Build and install

```sh
./build.sh            # builds build/Build/Products/Release/personal-whisper.app
./build.sh --install  # also quits the running copy, replaces ~/Applications/personal-whisper.app and opens it
```

Run the tests (they use fakes and never load the model):

```sh
xcodebuild test -project PersonalWhisper.xcodeproj -scheme PersonalWhisper -derivedDataPath build-test
```

### One-time signing cert

Without it, builds are signed ad hoc and macOS forgets the Microphone and Accessibility grants on every rebuild. `build.sh` uses the cert automatically once it exists.

1. Keychain Access → Keychain Access menu → Certificate Assistant → Create a Certificate…
2. Name `personal-whisper Signing`, Identity Type *Self-Signed Root*, Certificate Type *Code Signing*. Create.
3. Rebuild, then grant Microphone and Accessibility once more. Later rebuilds keep them.

## Using it

Press **Control+Option** (only those two keys) to start recording, talk (you can let go of the keys), then press **Control+Option** again to stop. The text is then pasted. A press only counts after a short hold (0.15 s) with no other key, so quick window-manager chords like ⌃⌥→ never start or stop anything.

- Pressing **any other key** while still holding ⌃⌥ cancels the dictation; nothing is pasted. Typing while recording with the keys released does not cancel.
- Presses while the text is being transcribed are ignored.
- Starting and stopping right away, and silent recordings, paste nothing.
- You can switch to the target app after starting. If you switch apps after the stop press, before the text is ready, it is left on the clipboard instead of pasted.
- Your old clipboard comes back about 1 s after a paste.
- Recordings stop on their own after 5 minutes. A 3-minute dictation takes about 9 s to transcribe.

Menu bar icon: 🎙 ready, 🔴 recording, ⏳ loading or transcribing, ⚠️ error. The menu shows a status line, **Recent**, **Open History File**, **Start at Login**, **Open Log** and **Quit**.

### History (backup of your dictations)

Every transcript is saved before it is pasted, so nothing is lost if the paste goes wrong (for example you clicked another app).

- Menu → **Recent** lists the last 10, newest first (time plus the start of the text). Click one to copy the full text to the clipboard, then paste it with Cmd+V.
- Menu → **Open History File** opens `~/Library/Application Support/personal-whisper/history.json` (plain JSON, text and time only; audio is never saved).

The first launch after install compiles the model for the Neural Engine, which can take minutes (status: "Loading model…"). Later launches are fast.

## One-time model + tokenizer download

The app never downloads at runtime (`download: false`). Run this once (owner approval required).

### Hugging Face Hub limits (anonymous)

Source: https://huggingface.co/docs/hub/rate-limits (tiers dated September 2025, read 2026-11-29).

- Anonymous users, per IP, per 5-minute fixed window: **500** Hub API requests, **3,000** resolver (`/resolve/` file download) requests, **100** page requests. HF notes anonymous limits "are subject to change over time depending on platform health".
- Exceeding a limit returns HTTP **429 Too Many Requests**, with `RateLimit` / `RateLimit-Policy` headers giving the seconds until reset.
- There is also a separate egress (bytes) allowance per plan (https://huggingface.co/docs/hub/download-analytics); no number is published for anonymous users.
- This download is about 1 API call (file listing) plus one resolver request per file (a few dozen files, about 1.6 GB), well inside the limits. If you get a 429, wait 5 minutes and rerun; `hf download` skips files already present.

### Commands

The model goes in `~/Library/Application Support/personal-whisper/Models/openai_whisper-large-v3-v20240930_turbo/` (it directly contains `AudioEncoder.mlmodelc`, `TextDecoder.mlmodelc`, `MelSpectrogram.mlmodelc`).

The tokenizer goes in `~/Library/Application Support/personal-whisper/Tokenizer/models/openai/whisper-large-v3/`. This is the first path WhisperKit 1.1.1's `ModelUtilities.loadTokenizer` checks for `tokenizer.json`: `<tokenizerFolder>/models/<repo id>`, with `tokenizerFolder` = `Settings.tokenizerFolder` (`…/personal-whisper/Tokenizer`) and repo id `openai/whisper-large-v3` (large-v3-turbo is detected as `largev3`). `tokenizer_config.json` must sit next to it, or the local load fails and WhisperKit falls back to the Hub.

```sh
uvx --from 'huggingface_hub==1.2.0' --with 'click==8.2.1' hf download argmaxinc/whisperkit-coreml \
  --include 'openai_whisper-large-v3-v20240930_turbo/*' \
  --local-dir "$HOME/Library/Application Support/personal-whisper/Models"

uvx --from 'huggingface_hub==1.2.0' --with 'click==8.2.1' hf download openai/whisper-large-v3 \
  tokenizer.json tokenizer_config.json \
  --local-dir "$HOME/Library/Application Support/personal-whisper/Tokenizer/models/openai/whisper-large-v3"
```

Check it (exits 0 when the model and tokenizer load and transcribe offline):

```sh
build/Build/Products/Release/personal-whisper.app/Contents/MacOS/personal-whisper --self-test
```

## Permissions (one-time, System Settings → Privacy & Security)

| Permission | Why | Granted to |
|---|---|---|
| Microphone | Recording | personal-whisper (prompted at launch) |
| Accessibility | Global hotkey and posting Cmd+V | personal-whisper |

Input Monitoring is not needed. Once Accessibility is granted, the app picks it up within a few seconds; no relaunch needed.

## Start at Login

Menu → **Start at Login** toggles it (checkmark = on). A self-signed app may need approval: if the status line says "Approve personal-whisper in System Settings → Login Items", turn it on there.

## Troubleshooting

Logs: `~/Library/Logs/personal-whisper/personal-whisper.log` (menu → **Open Log**).

- **Nothing pastes:** check Accessibility. If the toggle is on but nothing works after a rebuild, remove personal-whisper from the list and add it again, or run:
  ```sh
  tccutil reset Accessibility com.personalwhisper.app
  tccutil reset Microphone com.personalwhisper.app
  ```
  then relaunch and grant again.
- **Silent audio / nothing transcribed:** check Microphone.
- **⚠️ in the menu bar:** check the log (menu → Open Log). The app needs a relaunch after an error.
- **"Model missing, see README":** run the one-time download above, then relaunch.
