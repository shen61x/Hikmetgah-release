#!/usr/bin/env bash
set -euo pipefail
# No network or real installed engines: mimic the already validated build output.
root="$(cd -- "$(dirname -- "$0")/../.." && pwd -P)"
work=$(mktemp -d);trap 'rm -rf -- "$work"' EXIT
export XDG_DATA_HOME="$work/xdg"
prefix="$XDG_DATA_HOME/hikmetgah-native"
mkdir -p "$prefix" "$work/source/linux/packaging"
touch "$prefix/.hikmetgah-native"
cp "$root/install-engines.sh" "$work/source/"
cat > "$work/source/linux/packaging/build-llama-runtime.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
[[ "${FAIL_BUILD:-}" != 1 ]] || exit 4
cd "$(dirname "$0")/.."
d=build/llama-runtime; mkdir -p "$d"
printf '#!/bin/sh\necho fixture\n' > "$d/llama-server-offline"
chmod +x "$d/llama-server-offline"
touch "$d/libggml-cpu-x64.so"
if [[ "$1" == vulkan ]]; then touch "$d/libggml-vulkan.so";fi
FIXTURE
installer="$work/source/install-engines.sh"
bash "$installer" llama
target="$prefix/lib/hikmetgah/llama/bin"
[[ ! -e "$target/libggml-vulkan.so" ]]
echo 'original' > "$target/cpu-marker"
if FAIL_BUILD=1 bash "$installer" llama-vulkan; then exit 1;fi
[[ -f "$target/cpu-marker" && ! -e "$target/libggml-vulkan.so" ]]
bash "$installer" llama-vulkan
[[ -f "$target/libggml-vulkan.so" && -f "$target/libggml-cpu-x64.so" && ! -e "$target/cpu-marker" ]]
backups=("$(dirname "$target")"/bin.cpu-backup.*)
[[ ${#backups[@]} == 1 && -f "${backups[0]}/cpu-marker" ]]
if bash "$installer" llama-vulkan; then exit 1;fi
if bash "$installer" llama; then exit 1;fi
[[ -f "$target/libggml-vulkan.so" && -f "${backups[0]}/cpu-marker" ]]
echo 'PASS: CPU remains on failed validation; validated Vulkan swaps; backup retained; repeat refused.'
