#!/bin/bash
# Offline synthetic fixtures only. Does not access the current app or network.
set -euo pipefail
package=${1:-}
if [[ -n "$package" && "$package" != /* ]]; then package="$PWD/$package"; fi
cd "$(dirname "$0")"
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
python3 - "$work" <<'PY'
import pathlib,sys,zipfile,stat
p=pathlib.Path(sys.argv[1]); root='Hikmetgâh.app/'
def archive(name, entries):
 with zipfile.ZipFile(p/name,'w',compression=zipfile.ZIP_DEFLATED) as z:
  for n,data,mode in entries:
   t=zipfile.ZipInfo(n); t.create_system=3; t.external_attr=mode<<16; z.writestr(t,data)
archive('good.zip',[(root+'Contents/Info.plist','fixture',stat.S_IFREG|0o644),(root+'Contents/Frameworks/Test.framework/Versions/A/Resources/sample','fixture',stat.S_IFREG|0o644),(root+'Contents/Frameworks/Test.framework/Versions/Current','A',stat.S_IFLNK|0o777),(root+'Contents/Frameworks/Test.framework/Resources','Versions/Current/Resources',stat.S_IFLNK|0o777)])
archive('traversal.zip',[(root+'../outside','x',stat.S_IFREG|0o644)])
archive('duplicate.zip',[(root+'Contents/One','x',stat.S_IFREG|0o644),(root+'contents/ONE','x',stat.S_IFREG|0o644)])
archive('outside-link.zip',[(root+'Contents/link','../../outside',stat.S_IFLNK|0o777)])
archive('through-link.zip',[(root+'Contents/link','Resources',stat.S_IFLNK|0o777),(root+'Contents/link/child','x',stat.S_IFREG|0o644)])
PY
xcrun swiftc -swift-version 5 -Onone AppUpdater.swift L10n.swift AppUpdaterSmoke.swift -o "$work/AppUpdaterSmoke"
"$work/AppUpdaterSmoke" "$work/good.zip" "$work/traversal.zip" "$work/duplicate.zip" "$work/through-link.zip" "$work/outside-link.zip" ${package:+"$package"}
