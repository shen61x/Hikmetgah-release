#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest="$PWD/build/wan-runtime"
[[ -x "$dest/sd-cli" && -f "$dest/libggml-vulkan.so" && -f "$dest/stable-diffusion.cpp.txt" ]] && exit 0
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fLSs --retry 2 --max-time 120 'https://github.com/leejet/stable-diffusion.cpp/releases/download/master-1288-addada6/sd-master-addada6-bin-Linux-Ubuntu-24.04-x86_64-vulkan.zip' -o "$work/archive.zip"
printf '%s  %s\n' c2eec01e4a797e1c1d07d6cf14f020d012c68f7ecfa1211835f2eb4050bae503 "$work/archive.zip" | sha256sum --strict -c -
mkdir -p "$dest"
python3 - "$work/archive.zip" "$dest" <<'PY'
import sys,zipfile,pathlib
with zipfile.ZipFile(sys.argv[1]) as z:
    for name in z.namelist():
        if '/' not in name and (name=='sd-cli' or name.startswith('lib') and '.so' in name or name.endswith('.txt')):
            p=pathlib.Path(sys.argv[2])/name
            p.write_bytes(z.read(name))
            if name=='sd-cli' or '.so' in name:p.chmod(0o755)
PY
