#!/usr/bin/env bash
# Explicit one-time local setup; no sudo. GPU Torch is selected separately.
set -euo pipefail
mode="${1:-}"
[[ "$mode" == --cpu || "$mode" == --gpu ]] || {
    echo 'Usage: setup-comfyui.sh --cpu | --gpu'
    echo 'GPU: set TORCH_INDEX to the official PyTorch wheel index appropriate for your NVIDIA/AMD driver first.'
    exit 2
}
root="${HIKMETGAH_COMFYUI_ROOT:-${HIKMETGAH_LINUX_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/Hikmetgah/Hikmetgâh}/ComfyUI}"
[[ "$root" = /* && ! -e "$root" ]] || { echo "Target exists or is invalid: $root";exit 1; }
parent=$(dirname -- "$root");mkdir -p "$parent"
stage=$(mktemp -d "$parent/.comfy-setup.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 143' TERM INT
export GIT_TERMINAL_PROMPT=0 PIP_NO_INPUT=1 PIP_NO_CACHE_DIR=1
mkdir -p "$stage/tmp"
export TMPDIR="$stage/tmp"
pin=42fcf290e59d10fc02f0ffeda9a2be8232402b88
gguf=6ea2651e7df66d7585f6ffee804b20e92fb38b8a
checkout(){
 git init -q "$2";git -C "$2" remote add origin "$1"
 git -C "$2" fetch --depth 1 origin "$3";git -C "$2" checkout --detach "$3"
 test "$(git -C "$2" rev-parse HEAD)" = "$3"
}
checkout https://github.com/comfyanonymous/ComfyUI.git "$stage/engine" "$pin"
checkout https://github.com/city96/ComfyUI-GGUF.git "$stage/engine/custom_nodes/ComfyUI-GGUF" "$gguf"
python3 -m venv "$stage/venv"
if [[ "$mode" == --cpu ]]; then index=https://download.pytorch.org/whl/cpu
else
 index="${TORCH_INDEX:-}"
 [[ "$index" =~ ^https://download\.pytorch\.org/whl/(cu[0-9]+|rocm[0-9.]+)$ ]] || { echo 'Set an official TORCH_INDEX from pytorch.org/get-started/locally/.';exit 1; }
fi
"$stage/venv/bin/python" -m pip install --index-url "$index" 'torch==2.16.0' 'torchvision==0.29.2'
"$stage/venv/bin/python" -m pip install -r "$stage/engine/requirements.txt" -r "$stage/engine/custom_nodes/ComfyUI-GGUF/requirements.txt"
"$stage/venv/bin/python" -m pip check
fetch(){
 local repo=$1 revision=$2 file=$3 destination=$4 sha=$5 bytes=$6
 mkdir -p "$(dirname -- "$destination")"
 echo "Downloading $file ($bytes bytes)"
 curl -fL --proto "=https" --proto-redir "=https" --progress-bar --retry 2 --connect-timeout 20 "https://huggingface.co/$repo/resolve/$revision/$file" -o "$destination.part"
 test "$(stat -c%s "$destination.part")" = "$bytes"
 printf '%s  %s\n' "$sha" "$destination.part" | sha256sum --strict -c -
 mv "$destination.part" "$destination"
}
echo 'Model download: 5.29 GB, plus separate PyTorch environment.'
fetch leejet/FLUX.2-klein-4B-GGUF 3b1f5a9dc3abb32238b053aeb3d823c30afdacbd flux-2-klein-4b-Q4_0.gguf "$stage/engine/models/diffusion_models/flux-2-klein-4b-Q4_0.gguf" d1023499ef3f2f82ff7c50e6778495195c1b6cc34835741778868428111f9ff4 2460378560
fetch unsloth/Qwen3-4B-GGUF 22c9fc8a8c7700b76a1789366280a6a5a1ad1120 Qwen3-4B-Q4_K_M.gguf "$stage/engine/models/text_encoders/Qwen3-4B-Q4_K_M.gguf" f6f851777709861056efcdad3af01da38b31223a3ba26e61a4f8bf3a2195813a 2497281312
fetch Comfy-Org/Flux-2-Klein-4B 5b3abca5c0dc1ecd4eaf3340868d09063fc1c965 split_files/vae/flux2-vae.safetensors "$stage/engine/models/vae/flux2-vae.safetensors" 868fe7b343cc8f3a19dbcfcafbc3d5f888802be3f89bd81b65b3621a066ce8f3 336211292
# Move entire new staging tree only after exact file checks. Python venv executables
# are invoked via python -m; activate/pip entrypoint paths can be regenerated if needed.
[[ ! -e "$root" ]]
rmdir "$stage/tmp" 2>/dev/null || true
if [[ "$mode" == --cpu ]]; then printf '%s\n' cpu > "$stage/backend.txt"; fi
mv -T -- "$stage" "$root"
trap - EXIT
echo "Ready: $root. Restart Hikmetgâh or choose Check engine."
