#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$PWD/build/llama-runtime"
version=b13547
variant="${1:-cpu}"
case "$variant" in
 cpu) archive="llama-$version-bin-ubuntu-x64.tar.gz";sha=def176c2c32f622a9a1eab3b02a07f73d213533294aa42ef840aefb1eaa41c56 ;;
 vulkan) archive="llama-$version-bin-ubuntu-vulkan-x64.tar.gz";sha=51ba3ee77cbdf977bb4a324a86338677bc3c2cf763b9e4ece8e36c541e62a818 ;;
 *) echo 'Usage: build-llama-runtime.sh [cpu|vulkan]' >&2;exit 2;;
esac
# A fresh validated archive on every packaging build; no local model files.
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fsSL --retry 2 --max-time 120 "https://github.com/ggml-org/llama.cpp/releases/download/$version/$archive" -o "$work/llama.tar.gz"
printf '%s  %s\n' "$sha" "$work/llama.tar.gz" | sha256sum --strict -c -
tar -xzf "$work/llama.tar.gz" -C "$work"
source_dir="$work/llama-$version"
test -x "$source_dir/llama-server"
test -f "$source_dir/LICENSE"
mkdir -p "$dest"
# CPU backends include the upstream x86-64 baseline. Do not ship RPC
# backend/server, other server tools or user-configured weights.
cp -a "$source_dir"/llama-server "$source_dir"/libllama-server-impl.so \
 "$source_dir"/libllama.so* "$source_dir"/libllama-common.so* "$source_dir"/libmtmd.so* \
 "$source_dir"/libggml.so* "$source_dir"/libggml-base.so* "$source_dir"/libggml-cpu-*.so "$source_dir"/LICENSE "$dest/"
test -x "$dest/libggml-cpu-x64.so"
if [[ "$variant" == vulkan ]]; then
    test -f "$source_dir/libggml-vulkan.so"
    cp -a -- "$source_dir/libggml-vulkan.so" "$dest/"
fi
cat > "$dest/llama-server-offline" <<'WRAPPER'
#!/bin/sh
set -eu
here="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
# Use matching private runtime libraries, not those from Whisper/Qt.
export LD_LIBRARY_PATH="$here"
export LLAMA_ARG_OFFLINE=1
exec "$here/llama-server" "$@"
WRAPPER
chmod 755 "$dest/llama-server-offline"
"$dest/llama-server-offline" --version
