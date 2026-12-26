Hikmetgâh — macOS release candidate
Copyright (c) 2026 shen61x; see the project MIT license.

Included independent runtimes:
- llama.cpp b13547, official upstream Mac arm64 release; original archive SHA256 22dac5e9e24c585d62f88e54766576877576492833910887f50c148f70853677. Upstream code and notices: https://github.com/ggml-org/llama.cpp/tree/b13547. The bundled original LICENSE and supplemental exact-revision vendor notices accompany this package.
- whisper.cpp 1.9.6-dev / reported ggml commit 5eaee0cc9024eb9e9a99469199920c8b7f5cb9ec, native Apple framework, MIT: https://github.com/ggml-org/whisper.cpp/tree/5eaee0cc9024eb9e9a99469199920c8b7f5cb9ec
- System macOS frameworks are supplied by macOS, not distributed here.

Separately installed by the user's optional setup scripts, not included in this archive:
- ComfyUI (GPL-3.0, local separate process), ComfyUI-GGUF (Apache-2.0), PyTorch and independently licensed AI model weights.
- Real-ESRGAN-ncnn-vulkan (MIT/BSD and component notices) official v0.2.5.0 download. See upstream license and release. No Real-ESRGAN binaries or weights are distributed in this package.
- Unused legacy stable-diffusion.cpp and Apple Stable Diffusion engine binaries have been omitted.

The QuietSignals artwork was confirmed by the project owner as self-created / AI-generated. Workflow examples are adapted from Comfy Org's MIT-licensed workflow templates; see the separate source notices.
