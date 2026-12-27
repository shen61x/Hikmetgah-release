#!/usr/bin/env bash
# Explicit opt-in; downloads official pinned releases independently to user-owned directory.
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")" && pwd -P)"
prefix="${XDG_DATA_HOME:-$HOME/.local/share}/hikmetgah-native"
[[ "$(id -u)" != 0 && -f "$prefix/.hikmetgah-native" && ! -L "$prefix" ]] || { echo 'Install native app first as normal user.';exit 1; }
engine="${1:-}"
variant=cpu
case "$engine" in
 llama) src=llama-runtime;dest=llama/bin;script=build-llama-runtime.sh;;
 llama-vulkan) src=llama-runtime;dest=llama/bin;script=build-llama-runtime.sh;variant=vulkan;;
 whisper) src=whisper-runtime;dest=whisper/bin;script=build-audio-runtime.sh;;
 upscale) src=realesrgan-runtime;dest=realesrgan;script=build-upscale-runtime.sh;;
 *) echo 'Usage: bash install-engines.sh llama | llama-vulkan | whisper | upscale'; echo 'Each selection downloads pinned official binaries, not model files except the Real-ESRGAN weights.';exit 2;;
esac
base="$prefix/lib/hikmetgah"
parent="$base/$(dirname -- "$dest")"
target="$base/$dest"
# Installation only into the explicit user-local native prefix, no symlink directories.
for dir in "$prefix/lib" "$base" "$parent"; do
    [[ ! -L "$dir" ]] || { echo "Unsafe directory: $dir";exit 1; }
    mkdir -p -- "$dir"
done
[[ ! -L "$target" ]] || { echo "Unsafe target: $target";exit 1; }
# The kernel releases this lock when the installer dies, even after SIGKILL.
lock="$prefix/.engine-install.flock"
command -v flock >/dev/null || { echo 'Missing: flock (package util-linux)';exit 1; }
[[ ! -L "$lock" ]] || { echo "Unsafe lock file: $lock";exit 1; }
exec 9>"$lock"
flock -n 9 || { echo 'Another engine installation is active.';exit 1; }
# With the lock held, remaining work directories belong to a killed installer.
for stale in "$prefix"/.engine.??????; do
    [[ ! -d "$stale" || -L "$stale" ]] || rm -rf -- "$stale"
done
work=""; backup=""
cleanup() {
    local rc=$?
    # Restore a moved CPU runtime if the validated replacement did not reach its target.
    if [[ -n "$backup" && -d "$backup" && ! -e "$target" && ! -L "$target" ]]; then
        mv -T -- "$backup" "$target" || echo "Recovery required: $backup" >&2
    fi
    [[ -z "$work" ]] || rm -rf -- "$work"
    return "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if [[ -e "$target" ]]; then
    [[ "$engine" == llama-vulkan && -d "$target" && -x "$target/llama-server-offline" &&
       -f "$target/libggml-cpu-x64.so" && ! -e "$target/libggml-vulkan.so" ]] || {
        echo "Engine already exists or is not the recognized CPU runtime: $target";exit 1;
    }
fi
work="$(mktemp -d "$prefix/.engine.XXXXXX")"
mkdir -p "$work/linux/packaging"
cp -- "$root/linux/packaging/$script" "$work/linux/packaging/"
if [[ "$script" == build-llama-runtime.sh ]]; then
    bash "$work/linux/packaging/$script" "$variant"
else
    bash "$work/linux/packaging/$script"
fi
candidate="$work/linux/build/$src"
[[ -d "$candidate" && ! -L "$candidate" ]]
if [[ "$engine" == llama-vulkan ]]; then
    [[ -x "$candidate/llama-server-offline" && -f "$candidate/libggml-vulkan.so" && -f "$candidate/libggml-cpu-x64.so" ]]
    "$candidate/llama-server-offline" --version
fi
if [[ -e "$target" ]]; then
    # Leave the old CPU runtime intact alongside the replacement. Never overwrite backups.
    backup="$(mktemp -d "$parent/bin.cpu-backup.XXXXXX")"
    mv -T -- "$target" "$backup"
fi
mv -T -- "$candidate" "$target"
[[ -z "$backup" ]] || echo "Previous CPU engine retained: $backup"
echo "Installed local engine: $engine"
