![Hikmetgâh — local AI](hikmetgah-banner.svg)

# Hikmetgâh (Place of Wisdom)

Native local AI for Apple Silicon macOS and Linux x86-64. [Deutsch](README.de.md)

Chat, coding, audio transcription and chat-integrated image generation/editing. Inference runs locally. Internet is needed for model discovery and the initial optional runtime and model downloads.

## Install

**Linux 1.3.11 Preview (27 Dec 2026):** [Download verified native-source ZIP](https://github.com/shen61x/Hikmetgah-release/archive/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770.zip) · [Test report and source](https://github.com/shen61x/Hikmetgah-release/tree/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770). Responsive tiling, collapsible sidebar, automatic llama.cpp detection and on-demand engine installation. 21/21 tests on Omarchy passed; existing models and chats stay intact.

### Linux (native source installer)

Download and extract the [Linux 1.3.11 preview source installation package](https://github.com/shen61x/Hikmetgah-release/archive/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770.zip). With your distribution's Qt 6.8+ development dependencies installed, run once in the extracted folder:

```bash
bash install-linux.sh
```

Hikmetgâh then appears in your application launcher with its icon. If build dependencies are missing, the script prints the appropriate package suggestions (`bash install-linux.sh --deps`). No sudo, system package installations, model downloads or network connections are performed automatically by the installer. Read [full Linux instructions](README-NATIVE.md) for the optional local model engines and ComfyUI.

### macOS (Apple Silicon)

Download and extract the [Mac ZIP](https://github.com/shen61x/Hikmetgah-release/releases/tag/v1.3.9-preview) and move Hikmetgâh.app to Applications. This preview is ad hoc signed, not notarized. The two optional scripts install local ComfyUI/FLUX and Real-ESRGAN directly from pinned upstream sources rather than bundling them. [Mac setup instructions](macos/README-MAC-INSTALL.md).

## Status: macOS 1.3.9 preview / Linux 1.3.11 preview

- Linux: **Image models** in Chat, explicit FLUX setup, separate persistent text/image/audio download folders, and a clearer model selector including Qwen3.5 architecture recognition. [Linux test report](TESTSTATUS-1.3.10-linux.md).

- Separate Chat, Coding and Audio; local language models, document text extraction and model management.
- Image generation/editing with one or two references, style transfer, copy/save and optional 4× upscale. Mac has its Qwen prompt writer and Wild Africa LoRA; Linux uses explicit workflows and image intent recognition. No OpenClaw integration.
- Mac candidate 1.3.9 started on M4; external upscaler tested. Linux native installer and 19/19 tests passed in Debian 13/Qt 6.8.2, but the native installation and real GPU rendering still need tests on Omarchy/CachyOS. An earlier private AppImage started on the owner's ThinkPad T490 with Omarchy; it is not publicly distributed.
- No model weights, user chats or personal configuration in the public packages. Model/runtime support and speed vary by hardware. Older Linux distributions may not provide Qt 6.8.

## Source and licenses

[macOS source](macos/) · [Linux source](linux/) · [MIT License](LICENSE) · [Third-party notices](THIRD_PARTY.md) · [Linux dependency details](THIRD-PARTY-NOTICES.md)

Hikmetgâh's own code is MIT. External models and separately distributed components have their own licensing terms. The source preview does not redistribute Qt, FFmpeg or an AppImage runtime. The Mac binary includes the pinned text/audio runtimes and notices; other engines and weights are obtained directly upstream through explicit setup scripts. No full parity or commercial-grade support is claimed.
