# macOS development (1.3.11 / build 81)

[Installation and runtime setup](README-MAC-INSTALL.md). Apple Silicon native SwiftUI; AVFoundation handles multimedia without Qt/FFmpeg. Mac package is ad hoc signed, not notarized. The portable public candidate does not include unused legacy image/video engines or Real-ESRGAN binaries/model files. Optional setup obtains ComfyUI/FLUX and Real-ESRGAN directly upstream and verifies their pins.

For developers with a verified compatible local seed (for example the published Mac release):

```bash
bash build.sh /absolute/path/to/verified/Hikmetgâh.app
```

This produces a separate signed `.build/Hikmetgâh.app` without altering the installed app. It compiles the current Swift implementation and retains the independently built llama.cpp and whisper.cpp runtime components from the verified seed, includes their exact-source notices, strips legacy unused engines and keeps public package free of model weights. A clean-room build without any seed remains future work; source-only build reproducibility of the independent runtime binaries is not claimed. Source for the lifecycle helper and audio worker is included.

Tests: native public candidate rebuilt, launched and signed on M4; all workflow menu entries visible. Independent official Real-ESRGAN setup tested in an isolated folder and actual 64→256 upscale passed. Four ComfyUI download endpoints and their hashes verified against the installed models, but the full setup script was not rerun from an empty environment. See [the 1.3.11 Mac test report](../TESTSTATUS-1.3.11-mac.md) for the new layout, storage and runtime validation.

Local model startup integration test (explicit ~1.2 MB temporary llama.cpp reference model; never uses the personal model library; requires an idle 16 GiB Apple Silicon test device):

```bash
bash test-model-startup.sh /absolute/path/to/verified/Hikmetgâh.app
```
The managed runtime records the chosen GPU/CPU launch mode and the CPU fallback reason; the retry stops only its own server. GPU retry retains CPU mode if another server is still active on a <=16 GiB machine.

## Offline updater fixture test

`bash test-updater.sh` checks platform/version selection, GitHub digest handling and safe ZIP paths using synthetic local archives. It does not contact GitHub, execute downloaded code, or change the current installed app. The App Updates toolbar button and Settings pane offer an opt-out from the default startup checks and explicit installation. Release ZIPs must contain a single `Hikmetgâh.app` root, preserve internal framework symlinks, and use the exact asset name `Hikmetgah-Mac-<version>-AppleSilicon.zip` without ZIP64 or AppleDouble metadata. Use `zip -qry -y` from the directory containing the app. A Release asset's GitHub-reported SHA-256 digest is required.
