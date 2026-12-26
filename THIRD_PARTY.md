# Third-party components — pre-release checklist

This inventory is not a license grant or a completed distribution audit. The application source branch contains no third-party binaries or model weights. Each separate model retains its model card and terms; users download weights independently.

| Component | Upstream / provenance | Before a public binary release |
| --- | --- | --- |
| llama.cpp | https://github.com/ggml-org/llama.cpp — deployed build b13547 | Include upstream license and exact build provenance. |
| whisper.cpp | https://github.com/ggml-org/whisper.cpp | Verify precise framework/runtime revision and include required notices. |
| Qt 6.8 (Linux) | https://www.qt.io/licensing/ — Debian Qt dynamic libraries | Verify the actual included libraries, license variants, notices, source information and user relinking rights; do not assume all modules have identical terms. |
| ComfyUI | https://github.com/Comfy-Org/ComfyUI — pinned revision 42fcf290e59d10fc02f0ffeda9a2be8232402b88 | Separate local installation; verify applicable license and notices, use upstream distribution. |
| ComfyUI-GGUF | https://github.com/city96/ComfyUI-GGUF — pinned revision 6ea2651e7df66d7585f6ffee804b20e92fb38b8a | Separate local installation; verify license and notices. |
| FLUX.2 Klein 4B, Qwen3 text encoder, VAE | https://huggingface.co/Comfy-Org/Flux-2-Klein-4B and model-card sources documented in setup | Do not bundle weights; check each exact revision and license. Other variants may be non-commercial. |
| Real-ESRGAN | https://github.com/xinntao/Real-ESRGAN and https://github.com/xinntao/Real-ESRGAN-ncnn-vulkan | Verify exact binary and model notices, including ncnn dependencies. |
| stable-diffusion.cpp | https://github.com/leejet/stable-diffusion.cpp — legacy runtime carried in preview package | Include required notices for exact code and linked libraries or omit unused runtime from public package. |
| Apple ml-stable-diffusion | https://github.com/apple/ml-stable-diffusion — legacy Mac runtime | Include upstream license/acknowledgements if distributed or remove unused runtime. |
| Third-party artwork and workflows | Verify repository artwork provenance and copied/adapted workflow template rights | Retain attribution and exclude private examples; audit historical commits. |

## Public release gates

- Project owner selected MIT for Hikmetgâh's own code on 2026-12-26. See [LICENSE](LICENSE). Third-party works and models remain subject to their own terms.
- Historical source pattern scan found no obvious credential strings, but old commit authorship metadata includes a private email address. Prepare a clean public history without exposing it; preserve the private history until the owner approves a migration.
- Verify exact runtime dependency licenses and notice files for both binary packages. Do not publish model weights or personal data.
- Perform real Linux device install/start and local-model tests; separately verify GPU image generation or clearly mark it experimental.
- Document reproducible macOS and Linux packaging, public download checksums and OS/architecture compatibility; notarization is not yet available for Mac.
- Prepare private review first; obtain owner's approval before making the repository public.
