#!/usr/bin/env bash
# User-local launcher installation. Does not install engines/models or use network/sudo.
set -euo pipefail
scriptdir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
local_data="${XDG_DATA_HOME:-$HOME/.local/share}"
local_bin="${XDG_BIN_HOME:-$HOME/.local/bin}"
install_dir="$local_data/hikmetgah-app"
entry="$local_data/applications/hikmetgah.desktop"
icon="$local_data/icons/hicolor/scalable/apps/hikmetgah.svg"
if [[ "${1:-}" == --uninstall ]]; then
    rm -f -- "$entry" "$icon" "$local_bin/hikmetgah" "$install_dir/Hikmetgah.AppImage"
    rmdir -- "$install_dir" 2>/dev/null || true
    command -v update-desktop-database >/dev/null && update-desktop-database "$local_data/applications" >/dev/null 2>&1 || true
    printf '%s\n' 'Hikmetgâh-Anwendung entfernt; Modelle, Einstellungen und Chats bleiben erhalten.'
    exit 0
fi
artifact="${1:-$scriptdir/Hikmetgah-Linux-x86_64.AppImage}"
[[ $# -le 1 && -f "$artifact" && ! -L "$artifact" ]] || { echo "AppImage fehlt: $artifact" >&2; exit 1; }
[[ "$(od -An -tx1 -N4 -- "$artifact" | tr -d ' \n')" == 7f454c46 ]] || { echo 'Keine ELF-AppImage.' >&2;exit 1; }
[[ "$(od -An -tx1 -j8 -N3 -- "$artifact" | tr -d ' \n')" == 414902 ]] || { echo 'Keine Type-2-AppImage.' >&2;exit 1; }
[[ "$(od -An -tx1 -j18 -N2 -- "$artifact" | tr -d ' \n')" == 3e00 && "$(uname -m)" == x86_64 ]] || { echo 'AppImage/Computer muss x86_64 sein.' >&2;exit 1; }
if [[ -f "$artifact.sha256" ]]; then
  (cd -- "$(dirname -- "$artifact")"; sha256sum --strict -c -- "$(basename -- "$artifact").sha256")
fi
for path in "$install_dir" "$local_data/applications" "$local_data/icons/hicolor/scalable/apps" "$local_bin"; do
  mkdir -p -- "$path"; [[ ! -L "$path" ]] || { echo "Unsicherer Zielordner: $path" >&2;exit 1; }
done
for path in "$install_dir/Hikmetgah.AppImage" "$entry" "$icon" "$local_bin/hikmetgah"; do
  [[ ! -L "$path" && ! -d "$path" ]] || { echo "Unsicheres Ziel: $path" >&2;exit 1; }
done
tmp="$(mktemp -d -- "$install_dir/.stage.XXXXXX")"; trap 'rm -rf -- "$tmp"' EXIT
install -m 755 -- "$artifact" "$tmp/Hikmetgah.AppImage"
# Script uses shell quoting instead of embedding arbitrary names in desktop command.
printf '#!/usr/bin/env bash\nset -e\nexport APPIMAGE_EXTRACT_AND_RUN=1\nexec %q "$@"\n' "$install_dir/Hikmetgah.AppImage" > "$tmp/hikmetgah"
chmod 755 "$tmp/hikmetgah"
# .desktop Exec escaping applies independently from shell escaping.
escaped="$(printf '%s' "$local_bin/hikmetgah" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\$/\\$/g' -e 's/\x60/\\\x60/g' -e 's/%/%%/g')"
cat > "$tmp/hikmetgah.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Hikmetgâh
Comment=Lokale KI
Exec="$escaped"
Icon=hikmetgah
Terminal=false
Categories=Utility;Education;
StartupWMClass=hikmetgah
DESKTOP
if [[ -f "$scriptdir/hikmetgah.svg" ]]; then cp -- "$scriptdir/hikmetgah.svg" "$tmp/hikmetgah.svg"; else
cat > "$tmp/hikmetgah.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128"><rect width="128" height="128" rx="24" fill="#121d31"/><path d="M29 30h14v28h42V30h14v68H85V70H43v28H29z" fill="#72ddcf"/></svg>
SVG
fi
mv -f -- "$tmp/Hikmetgah.AppImage" "$install_dir/Hikmetgah.AppImage"
install -m 755 -- "$tmp/hikmetgah" "$local_bin/hikmetgah"
install -m 644 -- "$tmp/hikmetgah.desktop" "$entry"
install -m 644 -- "$tmp/hikmetgah.svg" "$icon"
command -v update-desktop-database >/dev/null && update-desktop-database "$local_data/applications" >/dev/null 2>&1 || true
printf '%s\n' "Hikmetgâh installiert. Starte die App über das Anwendungsmenü."
