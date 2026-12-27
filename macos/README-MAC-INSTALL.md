# Hikmetgâh 1.3.11 for macOS (Apple Silicon preview)

The app is ad hoc signed, not notarized. The currently published binary is 1.3.9; this 1.3.11 source preview is buildable with `macos/build.sh` using the verified existing app as seed. The package is for Apple Silicon; macOS 14+ is targeted by the source, actual app tests were on the current M4 Mac. No model weights, user chats or user settings are included. The two optional setup scripts only download their respective components on explicit invocation and never overwrite an existing runtime.

1. Extract the ZIP and move Hikmetgâh.app to Applications.
2. Launch from Applications. Local text model discovery and Audio use the app's included llama.cpp and whisper.cpp runtime components. Model weights are downloaded separately.
3. For image creation/editing with FLUX and ComfyUI, install Python 3.13 (Python.org/Homebrew) and the standard developer tools as needed, then from the extracted release folder:

```bash
bash setup-comfyui-mac.sh
```

This installs ComfyUI, ComfyUI-GGUF, Python dependencies and approximately 5.49 GB of model weights under the user's Application Support directory. Downloaded model licenses are independent.

4. For optional 4× upscale:

```bash
bash setup-upscale-mac.sh
```

This downloads the exact verified original official Real-ESRGAN package directly from its upstream publisher (52 MB) and extracts only the required runtime/model files into the user's Application Support directory. It does not redistribute those files in this archive.

The package excludes unused legacy video and old native image binaries, and no OpenClaw integration is available. Third-party notices and exact upstream provenance for the included text/audio runtimes are in the app bundle, Contents/Resources/ThirdPartyNotices.

Validation: 1.3.9 rebuilt, signature checked; optional isolated setup-upscale script and actual 64→256 pixel upscale passed. Four ComfyUI download endpoints and their SHA256 values match the existing tested model files. The full ComfyUI setup script has not been rerun from an empty environment. The separate public 1.3.9 app launched on the M4; Chat, Coding, Audio and ComfyUI were visible, along with all eight workflow choices. That earlier test did not replace the installed 1.3.8 app; the subsequent 1.3.11 local build was installed on the M4 after passing startup tests.

### New in 1.3.11

Compact navigation and responsive tiling; the sidebar automatically closes at widths below 870 points and can be reopened. In Models → On this Mac, choose a download directory for new text models; existing managed models remain at their prior locations. The image-model button displays local ComfyUI/FLUX availability and links to setup; it does not download files automatically. Managed text models can use the bundled Metal runtime or an explicitly chosen existing llama-server. The existing configured Qwen default retains its original launch configuration.

The running model now displays CPU, GPU · Metal, GPU + CPU with the exact layer count (partial offload), or Unknown next to the model name. GPU status requires actual layer-offload evidence rather than device enumeration; explicit CPU launch flags are recognized. Startup diagnostics are bounded in memory, then discarded; no persistent chat logs are introduced.
