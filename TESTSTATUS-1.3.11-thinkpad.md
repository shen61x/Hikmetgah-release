# ThinkPad / Omarchy – 1.3.11 model startup validation

Date: 2026-12-27. Intel Panther Lake iGPU, Omarchy x86-64, kernel 7.3.10-6-omarchy.

- Native installer `bash install-linux.sh --test` with isolated XDG data and bin paths: **22/22 passed**, 18.55 seconds total CTest time. Actual smoke launch passed.
- Official b13547 Vulkan runtime archive verified with SHA-256 `51ba3ee77cbdf977bb4a324a86338677bc3c2cf763b9e4ece8e36c541e62a818`. Device enumeration: `Vulkan0: Intel(R) Graphics (PTL)`.
- Real temporary reference model (stories260K.gguf, SHA-256 `270cba1bd5109f42d03350f60406024560464db173c0e387d91f0426d3bd256d`), `-ngl 99`, local completion returned four tokens. Logs confirmed `offloaded 6/6 layers to GPU`, `Vulkan0 model buffer size = 0.99 MiB` and `Vulkan0 compute buffer size = 0.41 MiB`.
- Installed the exact tested executable (SHA-256 `c3386ebb52fce540d3e0fe13dcca600ef56520ac673d59b6cd82292e6358abd9`) and verified Vulkan runtime; actual desktop app launched. Previous binary retained. The test model and temporary installer data were removed.
- No production large-model or cross-hardware benchmark; fresh installation on a second Arch-family device and CachyOS remain unverified. GPU device enumeration alone is not evidence of inference; the above offload and completion are.

Additional real installed-app check with the user-started LFM2.5-8B-A1B Q4_K_M: loaded `libggml-vulkan.so`, 5.31 GiB GPU-mapped memory on Intel xe, successful 4-token local completion (~2.5 tokens/s, not a benchmark), Intel compute cycles increased by 4,335,522. The exact model layer count was not emitted at default log verbosity. No chat data was read or saved.

CPU/GPU badge follow-up: deterministic classification regression cases added; full native installer test again passed **22/22**, 18.14 s. The exact new classifier returned `gpu-vulkan` against the real running LFM process. New executable SHA-256 `eecdb562312228404264955583692b63878dd212b0e0ade6a0802c55cc003130` installed; existing LFM session left running, so the new visual badge becomes available after restarting the app. Visual inspection of that restarted window was not yet performed.
