# Linux 1.3.11 Preview — Test status

27 December 2026. Native build on Omarchy / Arch Linux x86_64, Qt 6.12.1, GCC 16.2.1.

- 21/21 CTest regression tests passed (17.49 seconds), including 450/621/1000-pixel tiling, manual sidebar toggling, compact workspace controls, existing llama.cpp path detection, persisted selection and runtime UI button visibility.
- Existing system llama-server version detected. Official pinned CPU runtime b13547 downloaded into a separate temporary XDG data directory, SHA-256 verified, installed and `--version` executed successfully; installed size 47 MiB. No model or chat data changed.
- The in-app installer uses the same pinned upstream script; no automatic download, no sudo, no network listener exposure. Existing engine selection and file locations preserved.
- Actual inference using the new CPU runtime and on the recipient’s T490, other Linux distributions, and actual GPU inference are not yet verified.
- macOS remains 1.3.9. This is a Linux-only source preview.
