#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -m)" = arm64 ]] || { echo 'Apple Silicon required.' >&2; exit 1; }
seed="${1:-}"
[[ "$seed" = /* && -d "$seed/Contents/MacOS" && -f "$seed/Contents/Info.plist" ]] || { echo 'Usage: bash build.sh /absolute/path/to/verified/Hikmetgâh.app' >&2; exit 1; }
app="$PWD/.build/Hikmetgâh.app"
[[ ! -e "$app" ]] || { echo 'Build directory already exists; choose a fresh checkout or move the old output.' >&2; exit 1; }
codesign --verify --strict --deep "$seed"
mkdir -p .build
/usr/bin/ditto "$seed" "$app"
cp Info.plist "$app/Contents/Info.plist"
xcrun swiftc -swift-version 5 -O L10n.swift Core.swift LlamaRuntime.swift HuggingFace.swift Recommendations.swift ModelPanel.swift Design.swift PictureCatalog.swift PictureReference.swift PicturePrint.swift PictureSuperResolution.swift FluxRuntime.swift ImageClipboard.swift ImageStudio.swift AudioStudio.swift VideoClip.swift VideoGIF.swift VideoGeneration.swift VideoStudio.swift DocumentWorkflow.swift PersonalContext.swift DownloadsInventory.swift PersonalFiles.swift PersonalTasks.swift ComfyStudio.swift ChatImageBridge.swift QwenLokal.swift -o "$app/Contents/MacOS/QwenLokal"
codesign --force --sign - "$app"
codesign --verify --strict --deep "$app"
echo "Built: $app"
