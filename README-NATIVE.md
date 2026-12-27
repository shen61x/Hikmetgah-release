# Hikmetgâh — native Linux source release candidate

This is a distinct source-only distribution. It does not contain the older
private AppImage, Qt, FFmpeg, AppImage runtime, inference engines, or model
binaries. The installer compiles the supplied source on your computer using
your distribution's development packages.

## Install

Extract the entire archive and open a terminal in its root. If development
dependencies are already installed:

```bash
bash install-linux.sh
```

If prerequisites are missing, the script explains what to install. To see the
suggested distribution packages beforehand:

```bash
bash install-linux.sh --deps
```

On Omarchy/CachyOS, the suggested packages include the distribution's Qt Multimedia FFmpeg backend. If the required packages are missing, use the displayed pacman command once before running the installer. Qt 6.8 or newer is required, together with a C++17 compiler, CMake, Ninja, Qt
Multimedia and its QML/platform/image plugins. Debian 13 x86-64 is the reference
test environment. Arch-family (Omarchy/CachyOS) package suggestions are provided,
and the native installer has been tested on Omarchy (Arch-family); CachyOS remains untested. The older
private AppImage test does not certify this new distribution. Older Linux Mint
releases may not provide Qt 6.8 in their standard package repositories.

The installer builds locally in an isolated temporary directory and starts a
short offscreen smoke test before replacing the launcher. No sudo, internet
access, model download or system package installation is performed by it. The
application appears as Hikmetgâh in your desktop application menu; installation
is user-local. Re-running the command updates the native app. Full automated
tests are available with `bash install-linux.sh --test`. To uninstall:

```bash
bash install-linux.sh --uninstall
```

This removes the native app binary and its launcher, but preserves your
models, chats, settings, optional runtime files and any previously installed
AppImage file. The temporary compile output is removed automatically.

## Local inference engines

The app detects compatible existing llama.cpp engines in the native runtime directory, common user-local/system locations, or PATH. In the model menu select **llama.cpp engine**. If the engine is missing, the model switch opens this dialog; select an existing executable or explicitly download/install the verified CPU runtime without sudo. The older AppImage bundled its engine internally, which is not independently available to a native installation. Existing models/chats are not downloaded again. GPU engines can be selected manually. New users who need the CPU engine can also explicitly fetch the official pinned package. The
commands below are optional and have separate downloads; nothing downloads
by launching the native app. Do not select an engine if one is already installed
and working.

```bash
bash install-engines.sh llama
bash install-engines.sh whisper
bash install-engines.sh upscale
```

Each script downloads the appropriate official upstream release directly,
verifies the SHA-256, preserves the upstream license notices, and places the
runtime under the native application's user-local library directory. The
Real-ESRGAN package contains the two upscaling weights; this does not download
any text, transcription or generative image models. Optional engines are
independently distributed by their upstream projects and are not part of this
release. Existing explicit runtime overrides remain supported, such as
HIKMETGAH_LLAMA_SERVER, HIKMETGAH_WHISPER_CLI and HIKMETGAH_REALESRGAN_DIR.
Use your distribution's `ffmpeg` for transcription audio conversion. GPU
acceleration requires compatible hardware and drivers; CPU llama.cpp does not
imply GPU acceleration.

In Chat, select **Image models** next to the language-model selector. The
FLUX.2 Klein 4B Q4 bundle shows its installed state. Choose a destination
folder and CPU or a compatible GPU PyTorch wheel index, then click Download
and set up. This explicitly runs the same pinned ComfyUI setup script
(`linux/packaging/setup-comfyui.sh`) with progress and error output.
The bundle is 5.29 GB plus the engine and Python environment. CPU image
generation can be very slow. Actual local GPU generation has not been validated.
The setup needs Git, Python with venv support, curl and free space (at least
12 GB, GPU wheels may require more). Existing incomplete ComfyUI folders are
not overwritten.

Choose **Model storage** in the language-model menu to configure the destination
for future language and audio downloads. Previous model directories stay
available; no existing files are moved or deleted. The image model dialog
chooses a separate ComfyUI root. External drives must remain connected.

## Scope

Chat, Coding, Audio and chat-integrated create/edit/multi-reference/style,
copy/download/anime/upscale actions remain in the current source. No OpenClaw
integration. The old separate Image/Video pages are not presented in the
sidebar. Local model quality, hardware acceleration and actual GPU generation
are not certified by the automated API fixture. `linux/README.md` is the
earlier development documentation; the instructions above supersede its
AppImage packaging and install sections.

## Licensing

The original Hikmetgâh source is distributed under the MIT license (LICENSE).
The original embedded artwork was confirmed by the owner as self-created / AI-generated. Separate third-party software
is not relicensed; see THIRD-PARTY-NOTICES.md.

## Verification

Debian 13 x86-64, GCC 14.2, Qt 6.8.2 from official distribution packages: all 18 tests passed, including the actual native install and offscreen smoke test. Test dependencies were in an isolated SDK; no host packages were changed.
