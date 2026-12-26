# macOS development candidate (1.3.8)

The native SwiftUI app targets Apple Silicon, macOS 14+ (build uses the current Xcode/Swift SDK). The exact installed build was made from these Swift sources plus an existing verified application seed containing the already-built runtime components. The project is not yet a reproducible clean-room release from source; this is a developer update workflow, not an instruction for end users to obtain a seed from an unknown source.

For developers with a verified compatible local seed:

```bash
bash build.sh /absolute/path/to/verified/Hikmetgâh.app
```

The command writes a separate `.build/Hikmetgâh.app` without changing the existing app. It compiles the current Swift implementation and signs the result ad hoc. The seed contains the already-built audio worker, ServerLifetime helper, app icon, image and model runtimes. Their independent build and licensing requirements need to be documented before public binary distribution. Do not mix an unverified seed with this source.

The FLUX.2 Klein 4B Q4 workflow uses a separate local ComfyUI working directory, pinned ComfyUI and ComfyUI-GGUF, with model weights downloaded separately. The JSON workflow examples are in `Workflows/`. Chat, Coding, Audio and ComfyUI remain visible. Legacy hidden implementation files are preserved for data compatibility; users do not need the removed OpenClaw integration.

The verified Mac release is 1.3.8/build 78. Older model engines are not required for the currently visible ComfyUI image workflows. No weights or user configuration included.
