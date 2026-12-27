# Linux test candidate 1.3.10 (2026-12-27)

Based on public 1.3.9 Preview, commit 731e76e. This is a new Linux-only test
candidate. The public GitHub release and the macOS application are unchanged.

- New **Bildmodelle** button at the top-right of Chat. Missing FLUX image
  setup opens the same dialog without deleting the user's draft or stopping
  a running language engine.
- Explicit local ComfyUI/FLUX.2 Klein 4B Q4 setup from pinned upstream sources;
  models are size/SHA-256 checked, installed from a staging directory only
  after validation. Runtime and weights are not bundled.
- User-selected persistent download locations for text, audio and image
  models, with prior text/audio folders retained and disconnected storage
  checked before new downloads. Existing files are not moved or deleted.
- Wider model menu, model names first, metadata badges below. Qwen3.5
  `qwen35` is Dense; `qwen35moe` is MoE. Unknown architectures stay unconfirmed.
  Verified identifiers against upstream llama.cpp src/llama-arch.cpp.
- Debian 13 / Qt 6.8.2 build: 19/19 CTest cases passed, including live Qt
  clicks, missing-image-model dialog, persistent path settings, retained
  model files, existing image-folder protection and long model names.
- Extra process fixture: the download button started the embedded setup
  script; cancellation stopped its child process and removed its temporary
  setup directory. No real network/model download in this fixture.
- Real FLUX download/CPU inference/GPU inference and the actual T490
  Omarchy installation still require hands-on testing.

Install: extract the package, open a terminal in the extracted folder,
run `bash install-linux.sh` (or `bash install-linux.sh --test`).
The former public release is deliberately unchanged.
