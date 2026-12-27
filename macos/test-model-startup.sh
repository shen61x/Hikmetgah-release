#!/bin/bash
# Optional isolated integration test; requires Apple Silicon and an existing verified seed app.
set -euo pipefail
cd "$(dirname "$0")"
app=${1:-}; [[ "$app" = /* && -x "$app/Contents/Resources/llama-runtime/llama-server" ]] || { echo 'Usage: bash test-model-startup.sh /absolute/path/to/verified/Hikmetgâh.app'; exit 2; }
codesign --verify --strict --deep "$app"
# Refuse to interfere with any running model server.
if pgrep -x llama-server >/dev/null; then echo 'Close existing llama-server processes yourself before running this test.'; exit 1; fi
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
real="$app/Contents/Resources/llama-runtime/llama-server"
modelid=F7A51F9D-A1D5-4486-B97E-90059CA9CF2F
mkdir "$work/$modelid"
curl -fsSL --max-time 60 'https://huggingface.co/ggml-org/models/resolve/main/tinyllamas/stories260K.gguf' -o "$work/$modelid/stories260K.gguf"
printf '%s  %s\n' 270cba1bd5109f42d03350f60406024560464db173c0e387d91f0426d3bd256d "$work/$modelid/stories260K.gguf" | shasum -a 256 -c -
cp "$app/Contents/MacOS/ServerLifetime" "$work/ServerLifetime"
# Write a local fixture wrapper, not a production runtime. Only the marker triggers a simulated GPU-start failure.
python3 - "$work/llama-server" "$real" "$work/engine.log" "$work/fail-gpu-start" <<'PY'
import pathlib,shlex,sys
path,engine,log,marker=sys.argv[1:]
q=shlex.quote
pathlib.Path(path).write_text('#!/bin/sh\ncase " $* " in *" -ngl 99 "*) if [ -f '+q(marker)+' ]; then rm -- '+q(marker)+'; exit 17; fi;; esac\nexec '+q(engine)+' "$@" --log-file '+q(log)+' -lv 4\n')
PY
chmod 700 "$work/llama-server"
sed 's/^@main struct QwenLokalApp:/struct QwenLokalApp:/' QwenLokal.swift > "$work/QwenLokal-Test.swift"
files=(L10n.swift Core.swift LlamaRuntime.swift HuggingFace.swift Recommendations.swift ModelAdvisor.swift ModelPanel.swift Design.swift PictureCatalog.swift PictureReference.swift PicturePrint.swift PictureSuperResolution.swift FluxRuntime.swift ImageClipboard.swift ImageStudio.swift AudioStudio.swift VideoClip.swift VideoGIF.swift VideoGeneration.swift VideoStudio.swift DocumentWorkflow.swift PersonalContext.swift DownloadsInventory.swift PersonalFiles.swift PersonalTasks.swift ComfyStudio.swift ChatImageBridge.swift AppUpdater.swift)
xcrun swiftc -swift-version 5 -Onone -import-objc-header ../shared/modeladvisor.h "${files[@]}" "$work/QwenLokal-Test.swift" HubEngineIntegrationSmoke.swift -o "$work/HubEngineSmoke"
port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1]);s.close()')
HIKMETGAH_LLAMA_SERVER="$work/llama-server" HIKMETGAH_TEST_GPU_FAILURE=1 "$work/HubEngineSmoke" "$work" "$real" "$port"
# This tiny fixture genuinely offloads every layer to Metal; don't report this if the log does not prove it.
if [[ -f "$work/engine.log" ]]; then grep -E 'offloaded [0-9]+/[0-9]+ layers to GPU|MTL0 \(Apple M' "$work/engine.log" | tail -10; fi
