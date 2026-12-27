#!/usr/bin/env bash
# Build the application from the supplied source and use the distribution's Qt.
# No package manager, network access, sudo, model download or system changes.
set -euo pipefail
root="$(cd -- "$(dirname -- "$0")" && pwd -P)"
local_data="${XDG_DATA_HOME:-$HOME/.local/share}"
local_bin="${XDG_BIN_HOME:-$HOME/.local/bin}"
prefix="$local_data/hikmetgah-native"
entry="$local_data/applications/hikmetgah.desktop"
icon="$local_data/icons/hicolor/scalable/apps/hikmetgah-native.svg"
shim="$local_bin/hikmetgah"
marker='# Hikmetgah native launcher'
usage(){
cat <<'HELP'
Hikmetgâh Native Installer (Linux x86_64)
  bash install-linux.sh               Build and install in your user directory
  bash install-linux.sh --update      Update an existing native binary only
  bash install-linux.sh --test        Build, test and install
  bash install-linux.sh --deps        Print dependency suggestions (nothing installed)
  bash install-linux.sh --uninstall   Remove only native app and its launcher; keep your data
HELP
}
deps(){
 cat <<'HELP'
Required: C++17 compiler, CMake >= 3.22, Ninja, Qt 6.8 or newer (Core, GUI,
Quick, QML, Network, Concurrent, Multimedia, Test, SVG plugin, QML modules).
Install these via your distribution first; no commands are run automatically.
Debian 13 (desktop), suggested:
 sudo apt install build-essential cmake ninja-build qt6-base-dev qt6-declarative-dev qt6-multimedia-dev qt6-svg-dev qt6-svg-plugins qt6-wayland qml6-module-qtquick qml6-module-qtquick-controls qml6-module-qtquick-layouts qml6-module-qtquick-dialogs qml6-module-qtquick-window qml6-module-qtqml-workerscript qml6-module-qt-labs-folderlistmodel qml6-module-qtmultimedia qml6-module-qtquick-templates ffmpeg
Arch-family (Omarchy/CachyOS), suggested, not tested here:
 sudo pacman -S --needed base-devel cmake ninja qt6-base qt6-declarative qt6-multimedia qt6-multimedia-ffmpeg qt6-svg qt6-wayland ffmpeg
Some systems require the Qt Multimedia backend or additional QML/image
plugins as a separate distribution package. Use your distribution documentation.
Optional host tools: poppler (pdftotext), tesseract OCR, ffmpeg, Python/GTK/WebKit
for restricted HTML/SVG previews; separately installed local inference engines.
HELP
}
mode="${1:-}"
[[ $# -le 1 ]] || { usage; exit 2; }
case "$mode" in
 --help|-h) usage; exit;;
 --deps) deps; exit;;
 --uninstall)
    [[ -f "$prefix/.hikmetgah-native" && ! -L "$prefix" ]] || { echo 'No native installation found.';exit 1; }
    if [[ -f "$shim" && ! -L "$shim" ]] && grep -Fxq "$marker" "$shim"; then
        rm -f -- "$shim"
        if [[ -f "$entry" && ! -L "$entry" ]] && grep -Fxq 'Icon=hikmetgah-native' "$entry"; then rm -f -- "$entry"; fi
    fi
    rm -f -- "$icon" "$prefix/bin/hikmetgah" "$prefix/.hikmetgah-native"
    rmdir -- "$prefix/bin" "$prefix" 2>/dev/null || true
    echo 'Native app removed. Models, chats, settings and optional runtimes were retained.'
    exit;;
 ""|--test|--update);;
 *) usage;exit 2;;
esac
[[ "$(uname -m)" == x86_64 ]] || { echo 'Linux x86_64 required.'; exit 1; }
[[ "$(id -u)" != 0 ]] || { echo 'Do not run this installer with sudo.'; exit 1; }
[[ "$local_data" = /* && "$local_bin" = /* && "$local_data$local_bin" != *$'\n'* ]] || { echo 'XDG directories must be absolute, single-line paths.';exit 1; }
for cmd in cmake ninja c++ sha256sum; do
 command -v "$cmd" >/dev/null || { echo "Missing: $cmd";deps;exit 1; }
done
[[ -f "$root/linux/CMakeLists.txt" && -f "$root/QuietSignals.jpg" && -f "$root/linux/packaging/hikmetgah.svg" ]] || { echo 'Extract the complete native source archive first.';exit 1; }
if [[ -f "$root/SOURCE-SHA256SUMS" ]]; then (cd "$root";sha256sum --strict -c SOURCE-SHA256SUMS);fi
if [[ "$mode" == --update ]]; then
 [[ -f "$prefix/.hikmetgah-native" && ! -L "$prefix" && ! -L "$prefix/bin" &&
    -f "$prefix/bin/hikmetgah" && ! -L "$prefix/bin/hikmetgah" &&
    -f "$root/SOURCE-SHA256SUMS" ]] || { echo 'Existing native installation required.'; exit 1; }
fi
for path in "$prefix" "$prefix/bin" "$local_data/applications" "$local_data/icons/hicolor/scalable/apps" "$local_bin"; do
 mkdir -p -- "$path"; [[ ! -L "$path" ]] || { echo "Unsafe target: $path";exit 1; }
done
for path in "$prefix/bin/hikmetgah" "$shim" "$entry" "$icon" "$prefix/.hikmetgah-native"; do
 [[ ! -L "$path" && ! -d "$path" ]] || { echo "Unsafe target: $path";exit 1; }
done
if [[ -e "$shim" ]] && ! grep -Fxq "$marker" "$shim"; then
 # Recognize the old app launcher, but never overwrite an unknown command.
 grep -Fq '/hikmetgah-app/Hikmetgah.AppImage' "$shim" && grep -Fq 'APPIMAGE_EXTRACT_AND_RUN=1' "$shim" || { echo "Existing custom launcher: $shim";exit 1; }
fi
if [[ -e "$entry" ]] && ! grep -Eq '^Name=Hikmetgâh$' "$entry"; then echo "Existing custom desktop entry: $entry";exit 1;fi
work="$(mktemp -d "$prefix/.build.XXXXXX")"; trap 'rm -rf -- "$work"' EXIT
# CMAKE_PREFIX_PATH may point to a compatible system-installed Qt SDK.
cmake -S "$root/linux" -B "$work/build" -G Ninja -DCMAKE_BUILD_TYPE=Release || { deps;exit 1; }
if [[ "$mode" == --test ]]; then
 cmake --build "$work/build" --parallel "${HIKMETGAH_BUILD_JOBS:-2}"
 HIKMETGAH_LINUX_DATA_DIR="$work/test-data" ctest --test-dir "$work/build" --output-on-failure --timeout 90
else
 cmake --build "$work/build" --target hikmetgah --parallel "${HIKMETGAH_BUILD_JOBS:-2}"
fi
# Check the actual binary before changing the launcher. No user data is used.
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software HIKMETGAH_LINUX_DATA_DIR="$work/smoke-data" "$work/build/hikmetgah" --smoke
install -m 755 -- "$work/build/hikmetgah" "$work/hikmetgah.bin"
if [[ "$mode" == --update ]]; then
 mv -f -- "$work/hikmetgah.bin" "$prefix/bin/hikmetgah"
 echo 'Hikmetgâh updated. Restart when ready.'
 exit
fi
printf '#!/usr/bin/env bash\n%s\nset -e\nexec %q "$@"\n' "$marker" "$prefix/bin/hikmetgah" > "$work/shim"
chmod 755 "$work/shim"
escaped="$(printf '%s' "$shim" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\$/\\$/g' -e 's/\x60/\\\x60/g' -e 's/%/%%/g')"
cat > "$work/hikmetgah.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hikmetgâh
Comment=Lokale KI
Exec="$escaped"
Icon=hikmetgah-native
Terminal=false
Categories=Utility;Education;
StartupWMClass=hikmetgah
DESKTOP
mv -f -- "$work/hikmetgah.bin" "$prefix/bin/hikmetgah"
install -m 755 -- "$work/shim" "$shim"
install -m 644 -- "$work/hikmetgah.desktop" "$entry"
install -m 644 -- "$root/linux/packaging/hikmetgah.svg" "$icon"
printf '%s\n' 'native build - source distribution' > "$prefix/.hikmetgah-native"
echo 'Hikmetgâh installed. Start the app from the application menu.'
echo 'Local inference engines: see README-NATIVE.md; no models were installed or deleted.'
