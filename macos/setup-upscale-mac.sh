#!/bin/bash
# Optional local installation of exact original official Real-ESRGAN release.
set -euo pipefail
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { echo 'Apple Silicon macOS required.' >&2; exit 1; }
root="${HIKMETGAH_UPSCALE_RUNTIME:-$HOME/Library/Application Support/Hikmetgâh/PrintRuntime}"
[[ "$root" = /* && ! -e "$root" ]] || { echo "Already exists or invalid target: $root"; exit 1; }
parent=$(dirname "$root"); mkdir -p "$parent"; stage=$(mktemp -d "$parent/.upscale-setup.XXXXXX"); trap 'rm -rf -- "$stage"' EXIT
url=https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-macos.zip
curl -fL --retry 2 --connect-timeout 20 "$url" -o "$stage/upstream.zip"
printf '%s  %s\n' e0ad05580abfeb25f8d8fb55aaf7bedf552c375b5b4d9bd3c8d59764d2cc333a "$stage/upstream.zip" | shasum -a 256 -c -
mkdir "$stage/runtime"
unzip -q "$stage/upstream.zip" 'realesrgan-ncnn-vulkan' 'models/realesrgan-x4plus.bin' 'models/realesrgan-x4plus.param' 'models/realesrgan-x4plus-anime.bin' 'models/realesrgan-x4plus-anime.param' -d "$stage/runtime"
chmod 755 "$stage/runtime/realesrgan-ncnn-vulkan"
cat > "$stage/runtime/UPSTREAM.txt" <<'NOTICE'
Original official Real-ESRGAN v0.2.5.0 macOS package (20220424).
https://github.com/xinntao/Real-ESRGAN/releases/tag/v0.2.5.0
https://github.com/xinntao/Real-ESRGAN/blob/v0.2.5.0/LICENSE
https://github.com/xinntao/Real-ESRGAN-ncnn-vulkan/blob/master/LICENSE
Downloaded directly by the user; no model weights or binary are included in Hikmetgâh's public package.
NOTICE
[[ ! -e "$root" ]]; mv "$stage/runtime" "$root"
printf 'Upscale runtime ready: %s\n' "$root"
