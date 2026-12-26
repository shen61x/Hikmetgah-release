#!/usr/bin/env bash
# Reproducible modern-Linux repack path using verified installed baseline workers.
# Usage: repack-modern-linux.sh BASELINE_APPIMAGE QT_SDK BUILT_BINARY OUTPUT_DIR
set -euo pipefail
baseline="$(realpath "$1")";sdk="$(realpath "$2")";binary="$(realpath "$3")";release="$(realpath -m "$4")"
src="$(cd "$(dirname "$0")/.." && pwd -P)"
printf '%s  %s\n' 14bc8765523d44cba1a182bf96db9520c0c74e34185a90d2a3d0317721cb7fa1 "$baseline" | sha256sum --strict -c -
mkdir -p "$release"
work="$(mktemp -d)";trap 'rm -rf -- "$work"' EXIT
cd "$work"
cp "$baseline" original.AppImage;chmod 755 original.AppImage
./original.AppImage --appimage-extract >/dev/null
base="$work/squashfs-root";out="$work/AppDir"
mkdir -p "$out/usr"/{bin,lib,plugins,qml,share}
cp -a "$base/usr/lib/hikmetgah" "$out/usr/lib/"
cp -a "$base/usr/bin/sd-cli" "$out/usr/bin/"
cp -a "$base/usr/share/"* "$out/usr/share/"
cp -a "$base/usr/bin/qt.conf" "$out/usr/bin/"
cp -a "$sdk/usr/lib/x86_64-linux-gnu/qt6/plugins/." "$out/usr/plugins/"
cp -a "$sdk/usr/lib/x86_64-linux-gnu/qt6/qml/." "$out/usr/qml/"
cp "$binary" "$out/usr/bin/hikmetgah"
export LD_LIBRARY_PATH="$sdk/usr/lib/x86_64-linux-gnu"
"$sdk/usr/bin/patchelf" --set-rpath '$ORIGIN/../lib' "$out/usr/bin/hikmetgah"
python3 - "$out" <<'PY'
import os,subprocess,pathlib,re,shutil,sys
out=pathlib.Path(sys.argv[1])
excluded=re.compile(r'^(libc\.so|libm\.so|libpthread\.so|libdl\.so|librt\.so|libresolv\.so|libutil\.so|libanl\.so|ld-linux|linux-vdso|libGL\.so|libEGL\.so|libGLX\.so|libOpenGL\.so|libGLdispatch\.so|libvulkan\.so|libdrm\.so|libgbm\.so)')
files=[out/'usr/bin/hikmetgah']+[p for tree in ('plugins','qml') for p in (out/'usr'/tree).rglob('*.so') if p.is_file()]
missing=set()
for f in files:
 p=subprocess.run(['ldd',str(f)],capture_output=True,text=True)
 for line in p.stdout.splitlines():
  m=re.match(r'\s*(\S+) => (\S+)',line)
  if not m:continue
  name,path=m.groups()
  if excluded.match(name):continue
  if path=='not':missing.add(name);continue
  source=pathlib.Path(path);dest=out/'usr/lib'/name
  if source.is_file() and not dest.exists():shutil.copy2(source.resolve(),dest)
if missing:raise SystemExit('Missing libraries: '+str(sorted(missing)))
PY
mkdir -p "$out/usr/share/hikmetgah"
install -m 755 "$src/packaging/setup-comfyui.sh" "$out/usr/share/hikmetgah/"
cat > "$out/AppRun" <<'APP'
#!/usr/bin/env bash
set -e
export APPDIR="${APPDIR:-$(cd "$(dirname "$0")" && pwd -P)}"
export LD_LIBRARY_PATH="$APPDIR/usr/lib"
export QT_PLUGIN_PATH="$APPDIR/usr/plugins"
export QML2_IMPORT_PATH="$APPDIR/usr/qml"
export QML_IMPORT_PATH="$APPDIR/usr/qml"
exec "$APPDIR/usr/bin/hikmetgah" "$@"
APP
chmod +x "$out/AppRun"
ln -sf usr/share/applications/hikmetgah.desktop "$out/hikmetgah.desktop"
ln -sf usr/share/icons/hicolor/scalable/apps/hikmetgah.svg "$out/hikmetgah.svg"
offset=$(./original.AppImage --appimage-offset)
[[ "$offset" =~ ^[0-9]+$ ]]
head -c "$offset" original.AppImage > Runtime.bin
"$sdk/usr/bin/mksquashfs" "$out" rootfs.squashfs -noappend -all-root -no-xattrs -comp zstd -processors 4
cat Runtime.bin rootfs.squashfs > "$release/Hikmetgah-Linux-x86_64.AppImage"
chmod 755 "$release/Hikmetgah-Linux-x86_64.AppImage"
cd "$release"
sha256sum Hikmetgah-Linux-x86_64.AppImage > Hikmetgah-Linux-x86_64.AppImage.sha256
install -m 755 "$src/packaging/install-linux.sh" "$src/packaging/setup-comfyui.sh" .
cp "$src/packaging/hikmetgah.svg" .
cp "$src/README.md" README-Linux.md
