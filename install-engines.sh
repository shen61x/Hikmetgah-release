#!/usr/bin/env bash
# Explicit opt-in; downloads official pinned releases independently to user-owned directory.
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")" && pwd -P)"
prefix="${XDG_DATA_HOME:-$HOME/.local/share}/hikmetgah-native"
[[ "$(id -u)" != 0 && -f "$prefix/.hikmetgah-native" && ! -L "$prefix" ]] || { echo 'Install native app first as normal user.';exit 1; }
engine="${1:-}"
case "$engine" in
 llama) src=llama-runtime;dest=llama/bin;script=build-llama-runtime.sh;;
 whisper) src=whisper-runtime;dest=whisper/bin;script=build-audio-runtime.sh;;
 upscale) src=realesrgan-runtime;dest=realesrgan;script=build-upscale-runtime.sh;;
 *) echo 'Usage: bash install-engines.sh llama | whisper | upscale'; echo 'Each selection downloads pinned official binaries, not model files except the Real-ESRGAN weights.';exit 2;;
esac
base="$prefix/lib/hikmetgah"
mkdir -p "$base"
[[ ! -L "$base" && ! -e "$base/$dest" ]] || { echo "Engine already exists or unsafe: $base/$dest";exit 1; }
work="$(mktemp -d "$prefix/.engine.XXXXXX")";trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/linux/packaging"
cp -- "$root/linux/packaging/$script" "$work/linux/packaging/"
bash "$work/linux/packaging/$script"
[[ -d "$work/linux/build/$src" ]]
mkdir -p -- "$(dirname -- "$base/$dest")"
mv -- "$work/linux/build/$src" "$base/$dest"
echo "Installed local engine: $engine"
