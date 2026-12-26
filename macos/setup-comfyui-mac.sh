#!/bin/bash
# Explicit, local-only setup. Model/runtime downloads occur only when invoked.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon macOS required.' >&2; exit 1; }
python="${PYTHON:-python3.13}"
command -v "$python" >/dev/null || { echo 'Install Python 3.13 from python.org or Homebrew first.' >&2; exit 1; }
"$python" -c 'import sys; assert sys.version_info[:2]==(3,13)'
root="$HOME/Library/Application Support/Hikmetgâh/ComfyUI"
[[ ! -e "$root" ]] || { echo "Existing ComfyUI data retained: $root"; exit 1; }
parent=$(dirname "$root"); mkdir -p "$parent"; stage=$(mktemp -d "$parent/.comfy-setup.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
checkout(){ git init -q "$2"; git -C "$2" remote add origin "$1"; git -C "$2" fetch --depth 1 origin "$3"; git -C "$2" checkout --detach "$3"; test "$(git -C "$2" rev-parse HEAD)" = "$3"; }
checkout https://github.com/Comfy-Org/ComfyUI.git "$stage/engine" 42fcf290e59d10fc02f0ffeda9a2be8232402b88
checkout https://github.com/city96/ComfyUI-GGUF.git "$stage/engine/custom_nodes/ComfyUI-GGUF" 6ea2651e7df66d7585f6ffee804b20e92fb38b8a
"$python" -m venv "$stage/venv"
"$stage/venv/bin/python" -m pip install 'torch==2.16.0' 'torchvision==0.29.2' 'gguf==0.19.0' 'protobuf==7.37.1'
"$stage/venv/bin/python" -m pip install -r "$stage/engine/requirements.txt" -r "$stage/engine/custom_nodes/ComfyUI-GGUF/requirements.txt"
"$stage/venv/bin/python" -m pip check
"$stage/venv/bin/python" -c 'import torch; assert torch.backends.mps.is_available(), "MPS unavailable"'
fetch(){ local url=$1 dest=$2 hash=$3 bytes=$4; mkdir -p "$(dirname "$dest")"; curl -fL --retry 2 --connect-timeout 20 "$url" -o "$dest.part"; test "$(stat -f %z "$dest.part")" = "$bytes"; printf '%s  %s\n' "$hash" "$dest.part" | shasum -a 256 -c -; mv "$dest.part" "$dest"; }
echo 'Model download: approximately 5.49 GB plus Python environment.'
fetch https://huggingface.co/unsloth/FLUX.2-klein-4B-GGUF/resolve/main/flux-2-klein-4b-Q4_K_M.gguf "$stage/engine/models/diffusion_models/flux-2-klein-4b-Q4_K_M.gguf" 0b25d143c8469b342bc5af3bce92b783bf6b0636d285f7b2f75e38af63af9a15 2604311104
fetch https://huggingface.co/unsloth/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf "$stage/engine/models/text_encoders/Qwen3-4B-Q4_K_M.gguf" f6f851777709861056efcdad3af01da38b31223a3ba26e61a4f8bf3a2195813a 2497281312
fetch https://huggingface.co/Comfy-Org/Flux-2-Klein-4B/resolve/main/split_files/vae/flux2-vae.safetensors "$stage/engine/models/vae/flux2-vae.safetensors" 868fe7b343cc8f3a19dbcfcafbc3d5f888802be3f89bd81b65b3621a066ce8f3 336211292
fetch https://huggingface.co/zfrsgtcu/flux-wild-africa/resolve/main/African_Documentary_V2_000006480.safetensors "$stage/engine/models/loras/African_Documentary_V2_000006480.safetensors" b419bca9f7632da6cd042b3d0c615c88254160e6a80afc1a4224b85bc48cbb3e 46223832
[[ ! -e "$root" ]]; mv "$stage" "$root"; trap - EXIT
printf 'ComfyUI ready: %s\n' "$root"
