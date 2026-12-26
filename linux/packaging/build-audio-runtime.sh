#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$PWD/build/whisper-runtime"
if [[ -x "$dest/whisper-cli" && -f "$dest/LICENSE" && -e "$dest/libwhisper.so.1" ]]; then exit 0; fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fsSL --retry 2 --max-time 120 https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-ubuntu-x64.tar.gz -o "$work/whisper.tar.gz"
printf '%s  %s\n' a6199027fe5b4239c84171d2bca4c0ff44ec86a515494d5a39b237b212d429bd "$work/whisper.tar.gz" | sha256sum --strict -c -
tar -xzf "$work/whisper.tar.gz" -C "$work"
source_dir="$work/whisper-bin-ubuntu-x64"
test -x "$source_dir/whisper-cli"
mkdir -p "$dest"
cp -a "$source_dir"/whisper-cli "$source_dir"/libwhisper.so* "$source_dir"/libggml*.so* "$source_dir"/LICENSE "$dest/"
