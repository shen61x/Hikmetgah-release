![Hikmetgâh — local AI](hikmetgah-banner.svg)

# Hikmetgâh (Place of Wisdom)

Local AI on your own computer. Native Mac and Linux applications for text, coding, audio, and chat-integrated image generation. [Deutsch](README.de.md)

**Release candidate / private preview:** Mac 1.3.8 and Linux x86-64 preview. Both use local inference; model discovery and installing runtimes or downloading weights require internet. There are no bundled model weights in the source repository.

## Install on Linux

Download the Linux release package when available, extract it, and open the extracted folder in a terminal. Run one command:

```bash
bash install-linux.sh
```

This installs the AppImage and desktop launcher for the current user, with an icon and no sudo. Open Hikmetgâh from the app menu afterwards. Re-running the command updates the application; `bash install-linux.sh --uninstall` removes the launcher and application while preserving models, chats and settings. See [Linux installation and setup](linux/README.md). Local ComfyUI image generation has a separate optional setup; the installer does not silently download several gigabytes.

## Install on macOS

The release application is built for Apple Silicon; download the verified Mac package when available, extract it and place `Hikmetgâh.app` in Applications. No terminal is needed for routine app use. The current development build is ad hoc signed, not notarized. See [Mac development and runtime notes](macos/README.md).

## Features and status

- Separate Chat and Coding workspaces, model management, audio transcription and locally processed attachments.
- Chat images: create, edit with references, style transfer, copy/save and upscale. On Mac, Qwen can help formulate image prompts and FLUX runs locally in ComfyUI. Linux currently uses explicit workflow selection and image-intent recognition; the Mac prompt planner and Wild Africa LoRA are not yet fully ported.
- Mac 1.3.8 launched on real M4 hardware; existing chat history and workflow controls preserved. Linux AppImage and installer passed 18 automated tests in Debian 13, including a local ComfyUI API fixture. The owner reports the Linux app starts on a ThinkPad T490 running Omarchy. Actual Linux GPU rendering, CachyOS and broader distribution compatibility remain unverified. No OpenClaw integration is available.
- Model memory fit, speed, and GPU support depend on hardware, quantization and runtime. Old CPUs may be slow. The app does not promise complete Mac/Linux feature parity.

## Development and distribution

- [macOS sources](macos/) and [Linux sources](linux/)
- [Third-party dependency and release checklist](THIRD_PARTY.md)
- No model weights, user chats, credentials, personal configuration or application binaries in this source branch.

The project's own source code is licensed under the [MIT License](LICENSE). Third-party components, artwork and model weights retain their respective terms. The initial source preview has a clean commit history. Binary release packages remain subject to a separate third-party notice and redistribution review.
