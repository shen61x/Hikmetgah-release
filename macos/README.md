# macOS development (1.3.9 / build 79)

[Installation and runtime setup](README-MAC-INSTALL.md). Apple Silicon native SwiftUI; AVFoundation handles multimedia without Qt/FFmpeg. Mac package is ad hoc signed, not notarized. The portable public candidate does not include unused legacy image/video engines or Real-ESRGAN binaries/model files. Optional setup obtains ComfyUI/FLUX and Real-ESRGAN directly upstream and verifies their pins.

For developers with a verified compatible local seed (for example the published Mac release):

```bash
bash build.sh /absolute/path/to/verified/Hikmetgâh.app
```

This produces a separate signed `.build/Hikmetgâh.app` without altering the installed app. It compiles the current Swift implementation and retains the independently built llama.cpp and whisper.cpp runtime components from the verified seed, includes their exact-source notices, strips legacy unused engines and keeps public package free of model weights. A clean-room build without any seed remains future work; source-only build reproducibility of the independent runtime binaries is not claimed. Source for the lifecycle helper and audio worker is included.

Tests: native public candidate rebuilt, launched and signed on M4; all workflow menu entries visible. Independent official Real-ESRGAN setup tested in an isolated folder and actual 64→256 upscale passed. Four ComfyUI download endpoints and their hashes verified against the installed models, but the full setup script was not rerun from an empty environment. The earlier 1.3.8 app remains functional and unchanged.
