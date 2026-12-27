# macOS 1.3.11 preview validation

Apple Silicon M4, 16 GB. Source built using a verified existing app seed; bundled llama.cpp build 13547 reports Darwin arm64. Signed app validates with codesign --verify --strict --deep.

- Native SwiftUI test build launched, full-window and actual macOS left-half tiling verified. Sidebar auto-collapsed in half-width and manually reopened/closed. Composer action icons and compact Chat/Coding/Audio navigation visible.
- Image-model status panel correctly identified existing ComfyUI and FLUX.2 Klein assets; no image model download or generation rerun.
- Engine dialog detected bundled llama.cpp; default configured Qwen server started from the app. A local arithmetic completion returned 12. Server stopped from the app.
- Model panel showed download path, existing Qwen topology, RAM fit and storage controls. Isolated Hub smoke tests passed: safe paths and split files, scoped deletion and symlink protection, persistent chosen directory with prior location discovery, RAM classification, recommendations/filtering.
- Storage selection applies to new managed text models. Existing audio and ComfyUI stores remain unchanged; image setup is still optional via the existing setup scripts. A fresh ComfyUI install and new GPU inference on another Mac have not been retested.
- No user chats, credentials, weights or settings are part of the source distribution.

## Local startup fixes, not published

- Optimized 1.3.11 app built and deep signature verified; installed locally with the prior app retained as rollback. Existing chats and models left untouched.
- Existing Hub, Streaming, RAM and Architecture smoke suites passed; new policy and DE/EN/TR checks passed.
- Reproducible `bash macos/test-model-startup.sh` integration test passed on 16 GiB M4: another real llama-server remained alive, CPU fallback reason was recorded, GPU retry preserved safety while the other fixture ran, and GPU retry succeeded after our own fixture exited. Simulated GPU startup error triggered the separate CPU reason; another retry succeeded. A local completion succeeded and Metal logged 6/6 layers offloaded. Mode cleared when the owned server stopped. The tiny temporary reference fixture was removed.
- No production large-model benchmark and no Mac GPU-failure on real hardware simulated as an actual hardware defect. The simulated failure deliberately exits only the test wrapper. Legacy unrelated video and agent smoke tests were not run.

## macOS CPU / Metal status follow-up

- Optimized build and deep-signature verification passed. Policy/Hub smoke tests include actual offload evidence, CPU flags, unknown status, and discarded post-ready bytes.
- Real isolated integration test passed: competing-server CPU fallback, GPU retry without stopping another process, real M4 Metal offload (6/6 layers) and local completion, controlled GPU failure fallback, successful retry and clearing the status on stop.
- Native installed UI inspected after restarting the previously used managed model: the accessibility state displayed **GPU · Metal**. The previously saved conversation remained available; no private chat or model was copied into the repository.
- The default configured model uses the same startup capture path; a new full-size default-model benchmark was not performed. External servers remain explicitly unverified.

Header follow-up: optimized build and all Hub smoke checks passed. Native UI inspected beside the default Qwen4 · 35B-A3B model label: **Unbekannt** before starting, **GPU · Metal** after the real configured default server became ready. Tested installed executable SHA-256 `499d6d05ab030cf729cc10336e0c8bed5e9dec75fdf10d856b0e3e44fd5dd60f`. No GPU claim on external/unverified models; earlier CPU fallback tests remain valid.
