# Third-party information — release 1.3.9 preview

Hikmetgâh's own source is MIT (see LICENSE). The project owner confirmed the QuietSignals background is self-created / AI-generated. The current public source and Linux source installer distribute no third-party binaries or AI weights. The Mac archive includes independently built text/audio runtimes and their upstream license notices; unused legacy image/video runtimes and Real-ESRGAN binaries/weights are excluded.

- Mac included llama.cpp b13547 (MIT), with exact upstream license and vendor notices, and whisper.cpp 1.9.6-dev / reported ggml commit 5eaee0cc9024eb9e9a99469199920c8b7f5cb9ec (MIT); see [MAC notices](macos/ThirdPartyNotices/NOTICE.md). macOS frameworks are provided by the operating system.
- Linux system-provided Qt 6.8+ and FFmpeg are not distributed. The native source installer links the application against the user's distribution packages; see [Linux notices](THIRD-PARTY-NOTICES.md).
- ComfyUI (GPL-3.0) is installed separately and accessed through a local process/API; ComfyUI-GGUF (Apache-2.0) is an optional upstream extension. No runtime source, binaries or weights from either are shipped in release archives. See https://github.com/Comfy-Org/ComfyUI and https://github.com/city96/ComfyUI-GGUF.
- The adapted workflow examples are MIT licensed by Comfy Org; [upstream MIT notice](macos/Workflows/LICENSE-ComfyOrg) and attribution included.
- Real-ESRGAN is fetched directly from the official v0.2.5.0 release by an optional, checksum-verified setup script. Its independently distributed runtime and models retain their upstream terms. No copied binaries or weights are included.
- AI model licenses are independent of Hikmetgâh. Users obtain exact model weights from their original upstream repositories and must follow their model cards/terms.

The previous private AppImage is not distributed due to outstanding matching Qt/FFmpeg third-party notice/corresponding-source obligations. The public Linux release is native source only. The Mac package is ad hoc signed, not notarized. A clean-room rebuild without the independently built Mac runtime seed and additional Linux target-device tests remain future work.
