#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -m)" = arm64 ]] || { echo 'Apple Silicon required.' >&2; exit 1; }
seed="${1:-}"
[[ "$seed" = /* && -d "$seed/Contents/MacOS" && -f "$seed/Contents/Info.plist" ]] || { echo 'Usage: bash build.sh /absolute/path/to/verified/Hikmetgâh.app' >&2; exit 1; }
app="$PWD/.build/Hikmetgâh.app"
[[ ! -e "$app" ]] || { echo 'Build output already exists; choose a fresh checkout.' >&2; exit 1; }
codesign --verify --strict --deep "$seed"
mkdir -p .build; /usr/bin/ditto "$seed" "$app"
rm -rf -- "$app/Contents/Resources/print-ai" "$app/Contents/Resources/video-engine"
rm -f -- "$app/Contents/MacOS/HikmetgahImageEngine"
cp Info.plist "$app/Contents/Info.plist"
cp ../LICENSE "$app/Contents/Resources/LICENSE"
mkdir -p "$app/Contents/Resources/ThirdPartyNotices"; cp ThirdPartyNotices/* "$app/Contents/Resources/ThirdPartyNotices/"
xcrun swiftc -swift-version 5 -O -import-objc-header ../shared/modeladvisor.h L10n.swift Core.swift LlamaRuntime.swift HuggingFace.swift Recommendations.swift ModelAdvisor.swift ModelPanel.swift Design.swift PictureCatalog.swift PictureReference.swift PicturePrint.swift PictureSuperResolution.swift FluxRuntime.swift ImageClipboard.swift ImageStudio.swift AudioStudio.swift VideoClip.swift VideoGIF.swift VideoGeneration.swift VideoStudio.swift DocumentWorkflow.swift PersonalContext.swift DownloadsInventory.swift PersonalFiles.swift PersonalTasks.swift ComfyStudio.swift ChatImageBridge.swift AppUpdater.swift QwenLokal.swift -o "$app/Contents/MacOS/QwenLokal"
codesign --force --sign - "$app"; codesign --verify --strict --deep "$app"
echo "Built: $app"
