![Hikmetgâh — local AI](hikmetgah-banner.svg)

# Hikmetgâh (Place of Wisdom)

Native local AI for Apple Silicon macOS and Linux x86-64. [Deutsch](README.de.md)

Chat, coding, audio transcription and chat-integrated image generation/editing. Inference runs locally. Internet is needed for model discovery and the initial optional runtime and model downloads.


**Know before you download (source state):** The model overview estimates speed, memory use and CPU/GPU placement for every variant and lists real comparison measurements with sources. [Method, limits and sources (German)](docs/MODEL-ADVISOR.md) · [Test status (German)](TESTSTATUS-model-advisor.md)

**Historical snapshot (older, previously verified):** [1.3.11 preview at `e5c36ba`](https://github.com/shen61x/Hikmetgah-release/tree/e5c36ba9cc78ddc1625790361fa19d71d48f8815) includes Vulkan, Metal startup improvements and the live CPU/GPU badge. The pinned ZIP under “Install” is this older state and does not contain the later merged changes; no new binary release was created.

**Current merged source (latest):** [main ZIP](https://github.com/shen61x/Hikmetgah-release/archive/refs/heads/main.zip). Linux now displays exact full/partial GPU layer counts (6/6, 3/6, or CPU at 0/6) and reports GPU activity with unknown layer count if only activity is proven. The Mac shows CPU, GPU · Metal, GPU + CPU with layer counts for partial offload, or Unknown immediately next to the model name, including the built-in Qwen4. The follow-up passed 2/2 focused Linux tests and the Mac header was verified on the M4; the full Linux suite was not rerun for this follow-up. See [Linux follow-up](TESTSTATUS-1.3.11-thinkpad.md) and [Mac tests](TESTSTATUS-1.3.11-mac.md).

## Install

### Linux (native source installer)

Download and extract either the [current merged source (main ZIP)](https://github.com/shen61x/Hikmetgah-release/archive/refs/heads/main.zip) or the older [historical snapshot `e5c36ba` (pinned ZIP)](https://github.com/shen61x/Hikmetgah-release/archive/e5c36ba9cc78ddc1625790361fa19d71d48f8815.zip). With your distribution's Qt 6.8+ development dependencies installed, run once in the extracted folder:

```bash
bash install-linux.sh
```

Hikmetgâh then appears in your application launcher with its icon. If build dependencies are missing, the script prints the appropriate package suggestions (`bash install-linux.sh --deps`). No sudo, system package installations, model downloads or network connections are performed automatically by the installer. Read [full Linux instructions](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/README-NATIVE.md) for the optional local model engines and ComfyUI.

### macOS (Apple Silicon)

Download and extract the [existing Mac 1.3.9 ZIP](https://github.com/shen61x/Hikmetgah-release/releases/tag/v1.3.9-preview) and move Hikmetgâh.app to Applications. This preview is ad hoc signed, not notarized. The two optional scripts install local ComfyUI/FLUX and Real-ESRGAN directly from pinned upstream sources rather than bundling them. [Mac setup instructions](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/macos/README-MAC-INSTALL.md). The updated 1.3.11 source is included here; build it with `macos/build.sh` using a verified existing app as seed. No new Mac binary release has been created.

## Linux 1.3.11 preview

- Responsive tiling layout; compact Chat/Coding/Audio tabs and collapsible sidebar.
- Detect existing llama.cpp engines, select one manually, or explicitly install the verified CPU runtime without sudo from the model menu. Existing models and chats stay intact.
- Optional official pinned Vulkan engine: `bash install-engines.sh llama-vulkan` (compatible Vulkan driver required). Existing managed CPU engines are validated and retained as a backup before the switch; Vulkan also includes CPU backends. Close Hikmetgâh first. The ordinary `llama` option stays CPU-only.
- Visible CPU/GPU (Vulkan) status beneath the model selector uses observed server-process evidence. A loaded GPU backend alone is not proof; unknown or external status is labelled as unverified.
- Startup RAM flags are enabled only when the selected runtime supports them. Private startup diagnostics are available through **Open log** on errors; chat-time output is discarded.
- [Linux 1.3.11 test report](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-linux.md).

## Status: macOS 1.3.11 source preview / Linux 1.3.11 source preview

- Linux: **Image models** in Chat, explicit FLUX setup, separate persistent text/image/audio download folders, and a clearer model selector including Qwen3.5 architecture recognition. [Linux test report](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.10-linux.md).

- Separate Chat, Coding and Audio; local language models, document text extraction and model management.
- Image generation/editing with one or two references, style transfer, copy/save and optional 4× upscale. Mac has its Qwen prompt writer and Wild Africa LoRA; Linux uses explicit workflows and image intent recognition. No OpenClaw integration.
- Mac candidate 1.3.9 started on M4; external upscaler tested. Linux native installer and 19/19 tests passed in Debian 13/Qt 6.8.2. The later 1.3.11 native installer and 21/21 CTest regression tests passed on the owner’s Omarchy ThinkPad (Qt 6.12.1); clean installation on a second Arch-family device and CachyOS still need validation. The local model-startup changes passed 22/22 CTest tests using `bash install-linux.sh --test` under Debian 13/Qt 6.8.2, including the verified Vulkan switch and private startup logging. The same 22/22 tests also passed on Omarchy on the Intel Panther Lake ThinkPad. Vulkan inference with a small verified test model offloaded all 6/6 layers to the Intel GPU. The M4 Mac build passed real Metal inference (6/6 layers) and CPU/GPU retry tests. See [ThinkPad test report](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-thinkpad.md) and [Mac test report](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-mac.md). Full-size model performance and other GPUs remain unverified. An earlier private AppImage started on the owner's ThinkPad T490 with Omarchy; it is not publicly distributed.
- No model weights, user chats or personal configuration in the public packages. Model/runtime support and speed vary by hardware. Older Linux distributions may not provide Qt 6.8.

## Source and licenses

[macOS source](https://github.com/shen61x/Hikmetgah-release/tree/e5c36ba9cc78ddc1625790361fa19d71d48f8815/macos) · [Linux source](https://github.com/shen61x/Hikmetgah-release/tree/e5c36ba9cc78ddc1625790361fa19d71d48f8815/linux) · [MIT License](LICENSE) · [Third-party notices](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/THIRD_PARTY.md) · [Linux dependency details](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/THIRD-PARTY-NOTICES.md)

Hikmetgâh's own code is MIT. External models and separately distributed components have their own licensing terms. The source preview does not redistribute Qt, FFmpeg or an AppImage runtime. The Mac binary includes the pinned text/audio runtimes and notices; other engines and weights are obtained directly upstream through explicit setup scripts. No full parity or commercial-grade support is claimed.

## Updates

Starting with 1.3.12, the app offers an optional automatic GitHub release check at startup (enabled by default). Installation requires confirmation. Linux native updates require the existing build dependencies and Python 3; verified source is built locally before replacing the app. macOS updater source is included; its on-device build and installation tests remain pending. Models, chats and settings are retained.
