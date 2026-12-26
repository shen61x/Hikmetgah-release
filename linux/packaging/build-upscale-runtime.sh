#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$PWD/build/realesrgan-runtime"
if [[ -x "$dest/realesrgan-ncnn-vulkan" && -f "$dest/models/realesrgan-x4plus-anime.bin" && -f "$dest/models/realesrgan-x4plus.bin" && -f "$dest/stb_image-LICENSE" && -f "$dest/libwebp-PATENTS" && -f "$dest/ncnn-LICENSE" && -f "$dest/PROVENANCE.txt" ]]; then exit 0; fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fLSs --retry 2 --max-time 120 https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-ubuntu.zip -o "$work/archive.zip"
printf '%s  %s\n' e5aa6eb131234b87c0c51f82b89390f5e3e642b7b70f2b9bbe95b6a285a40c96 "$work/archive.zip" | sha256sum --strict -c -
mkdir -p "$dest/models"
python3 - "$work/archive.zip" "$dest" <<'PY'
import zipfile, pathlib, sys
with zipfile.ZipFile(sys.argv[1]) as z:
    for name in ("realesrgan-ncnn-vulkan","README_ubuntu.md","models/realesrgan-x4plus.bin","models/realesrgan-x4plus.param","models/realesrgan-x4plus-anime.bin","models/realesrgan-x4plus-anime.param"):
        p=pathlib.Path(sys.argv[2])/name
        p.write_bytes(z.read(name))
PY
chmod 755 "$dest/realesrgan-ncnn-vulkan"
curl -fLSs --max-time 30 https://raw.githubusercontent.com/xinntao/Real-ESRGAN/v0.2.5.0/LICENSE -o "$dest/Real-ESRGAN-LICENSE"
curl -fLSs --max-time 30 https://raw.githubusercontent.com/xinntao/Real-ESRGAN-ncnn-vulkan/37026f49824c5cf84062e7c6a5dd71445dcf610f/LICENSE -o "$dest/Real-ESRGAN-ncnn-vulkan-LICENSE"
printf '%s  %s\n' 4a699ec4863d96a91fc265948a0c90033f7e8735d515524dcf3444736406e0c2 "$dest/Real-ESRGAN-LICENSE" | sha256sum --strict -c -
printf '%s  %s\n' 5abb941454de437b0e90d78dcb72e3688f74e14bcd4e24393273cb5cd0e9c937 "$dest/Real-ESRGAN-ncnn-vulkan-LICENSE" | sha256sum --strict -c -
printf '%s\n' 'Official Real-ESRGAN v0.2.5.0, Ubuntu portable release 20220424, pinned SHA256 e5aa6eb131234b87c0c51f82b89390f5e3e642b7b70f2b9bbe95b6a285a40c96; no upstream digest published.' > "$dest/PROVENANCE.txt"

curl -fLSs --max-time 25 https://raw.githubusercontent.com/Tencent/ncnn/6125c9f47cd14b589de0521350668cf9d3d37e3c/LICENSE.txt -o "$dest/ncnn-LICENSE"
curl -fLSs --max-time 25 https://raw.githubusercontent.com/webmproject/libwebp/8ea81561d2fdd382da60f57958741a7c23a18eb6/COPYING -o "$dest/libwebp-LICENSE"
curl -fLSs --max-time 25 https://raw.githubusercontent.com/webmproject/libwebp/8ea81561d2fdd382da60f57958741a7c23a18eb6/PATENTS -o "$dest/libwebp-PATENTS"
printf '%s  %s\n' 6495f972a09ad7f64ccd953e79adba91a93d862edc7135e6d95210bbf4002a01 "$dest/ncnn-LICENSE" | sha256sum --strict -c -
printf '%s  %s\n' 5aec868f669e384a22372a4e8a1a6cd7d44c64cd451f960ca69cc170d1e13acf "$dest/libwebp-LICENSE" | sha256sum --strict -c -
printf '%s  %s\n' cc3273e0694ea5896145e0677699b53471b03ea43021ddc50e7923fbb9f5023c "$dest/libwebp-PATENTS" | sha256sum --strict -c -
for h in stb_image stb_image_write; do
    curl -fLSs --max-time 25 "https://raw.githubusercontent.com/xinntao/Real-ESRGAN-ncnn-vulkan/37026f49824c5cf84062e7c6a5dd71445dcf610f/src/$h.h" -o "$work/$h.h"
    sed -n '/ALTERNATIVE A - MIT License/,$p' "$work/$h.h" > "$dest/$h-LICENSE"
    printf '%s  %s\n' 323eac668c422203f3c54a24e077fd2e999ac6d79ac1872e619830cb3bcb34fe "$dest/$h-LICENSE" | sha256sum --strict -c -
done
