#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${HIKMETGAH_BUNDLE_AUDIO:-1}" == 1 ]]; then bash packaging/build-audio-runtime.sh; fi
if [[ "${HIKMETGAH_BUNDLE_LLAMA:-1}" == 1 ]]; then bash packaging/build-llama-runtime.sh; fi
if [[ "${HIKMETGAH_BUNDLE_REALESRGAN:-1}" == 1 ]]; then bash packaging/build-upscale-runtime.sh; fi
if [[ "${HIKMETGAH_BUNDLE_WAN:-1}" == 1 ]]; then bash packaging/build-wan-runtime.sh; fi
dest="$PWD/build/release"
mkdir -p "$dest"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
cd "$work"
get() {
    curl -fsSL --retry 2 --max-time 120 "$2" -o "$1"
    printf '%s  %s\n' "$3" "$1" | sha256sum --strict -c -
}
get linuxdeploy-x86_64.AppImage https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage 36afdc02a991409fc418c110ecc23b1d0e89b792b437551d64a165c585efb0a1
get linuxdeploy-plugin-qt-x86_64.AppImage https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-x86_64.AppImage cfc1055b2b9dbc08412b579f20990b7b41a17b61beaa5847dc9477c96c9e9617
get appimagetool-x86_64.AppImage https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03
get runtime-x86_64 https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64 617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46
chmod +x ./*.AppImage
export APPIMAGE_EXTRACT_AND_RUN=1
export PATH="$work:$PATH"
export QMAKE="$(command -v qmake6)"
export QML_SOURCES_PATHS="$dest/../../app"
export EXTRA_QT_PLUGINS="multimedia"
export EXTRA_PLATFORM_PLUGINS="libqoffscreen.so;libqwayland-egl.so;libqwayland-generic.so"
extra=()
if [[ "${HIKMETGAH_BUNDLE_SD:-0}" == 1 ]]; then
    source_dir="$dest/../stable-diffusion-source"
    sd="$dest/../stable-diffusion-portable/bin/sd-cli"
    test -x "$sd"
    "$sd" --help > "$work/sd-help.txt" 2>&1 || true
    grep -q -- '--diffusion-model' "$work/sd-help.txt"
    grep -q -- '--llm' "$work/sd-help.txt"
    extra+=(--executable "$sd")
    notices=AppDir/usr/share/doc/hikmetgah/sd-cli
    install -d "$notices"
    install -m644 "$source_dir/LICENSE" "$notices/stable-diffusion.cpp-LICENSE"
    install -m644 "$source_dir/ggml/LICENSE" "$notices/ggml-LICENSE"
    install -m644 "$source_dir/thirdparty/libwebm/LICENSE.TXT" "$notices/libwebm-LICENSE"
    install -m644 "$source_dir/thirdparty/libwebm/PATENTS.TXT" "$notices/libwebm-PATENTS"
    install -m644 "$source_dir/thirdparty/libwebp/COPYING" "$notices/libwebp-COPYING"
    install -m644 "$source_dir/thirdparty/libwebp/PATENTS" "$notices/libwebp-PATENTS"
fi
# Package the minimal GStreamer playback plugin set alongside Qt Multimedia.
gst_plugins=(libgstcoreelements.so libgstplayback.so libgsttypefindfunctions.so libgstisomp4.so libgstlibav.so libgstaudioconvert.so libgstaudioresample.so libgstvideoconvertscale.so libgstvideoconvert.so libgstvideoscale.so libgstvolume.so libgstautodetect.so libgstpulseaudio.so libgstalsa.so libgstaudioparsers.so libgstvideoparsersbad.so)
gst_source=/usr/lib/x86_64-linux-gnu/gstreamer-1.0
gst_extra=()
for plugin in "${gst_plugins[@]}"; do
    if [[ -f "$gst_source/$plugin" ]]; then gst_extra+=(--library "$gst_source/$plugin"); fi
done
./linuxdeploy-x86_64.AppImage --appdir AppDir --plugin qt \
    --executable "$dest/../app/hikmetgah" "${extra[@]}" "${gst_extra[@]}" \
    --desktop-file "$dest/../../packaging/hikmetgah.desktop" \
    --icon-file "$dest/../../packaging/hikmetgah.svg"
if [[ "${HIKMETGAH_BUNDLE_AUDIO:-1}" == 1 ]]; then
    audio="$dest/../whisper-runtime"
    # Isolate Whisper's ggml libraries from the existing image/chat runtimes.
    install -d AppDir/usr/lib/hikmetgah/whisper/bin AppDir/usr/share/doc/hikmetgah/whisper
    cp -a "$audio"/whisper-cli "$audio"/libwhisper.so* "$audio"/libggml*.so* AppDir/usr/lib/hikmetgah/whisper/bin/
    install -m644 "$audio/LICENSE" AppDir/usr/share/doc/hikmetgah/whisper/LICENSE
fi
if [[ "${HIKMETGAH_BUNDLE_LLAMA:-1}" == 1 ]]; then
    llama="$dest/../llama-runtime"
    target=AppDir/usr/lib/hikmetgah/llama/bin
    install -d "$target" AppDir/usr/share/doc/hikmetgah/llama.cpp
    cp -a "$llama"/llama-server "$llama"/llama-server-offline "$llama"/libllama-server-impl.so \
        "$llama"/libllama.so* "$llama"/libllama-common.so* "$llama"/libmtmd.so* \
        "$llama"/libggml.so* "$llama"/libggml-base.so* "$llama"/libggml-cpu-*.so "$target/"
    install -m644 "$llama/LICENSE" AppDir/usr/share/doc/hikmetgah/llama.cpp/LICENSE
fi
if [[ "${HIKMETGAH_BUNDLE_REALESRGAN:-1}" == 1 ]]; then
    target=AppDir/usr/lib/hikmetgah/realesrgan
    install -d "$target"
    cp -a "$dest/../realesrgan-runtime/"{realesrgan-ncnn-vulkan,models,README_ubuntu.md,*LICENSE,*PATENTS,PROVENANCE.txt} "$target/"
fi
install -d AppDir/usr/lib/hikmetgah/gstreamer
for plugin in "${gst_plugins[@]}"; do
    if [[ -f AppDir/usr/lib/$plugin ]]; then
        cp AppDir/usr/lib/"$plugin" "AppDir/usr/lib/hikmetgah/gstreamer/$plugin"
        patchelf --set-rpath '$ORIGIN/../..' "AppDir/usr/lib/hikmetgah/gstreamer/$plugin"
    fi
done
# Restrict GStreamer to the packaged plugin directory (no host ABI mismatch).
# Main sets these variables before QGuiApplication initialization.
if [[ "${HIKMETGAH_BUNDLE_WAN:-1}" == 1 ]]; then
    target=AppDir/usr/lib/hikmetgah/wan
    install -d "$target"
    cp -a "$dest/../wan-runtime/"{sd-cli,lib*.so*,*.txt} "$target/"
fi
./appimagetool-x86_64.AppImage --runtime-file "$work/runtime-x86_64" AppDir "$dest/Hikmetgah-linux-preview-x86_64.AppImage"
cd "$dest"
sha256sum Hikmetgah-linux-preview-x86_64.AppImage > Hikmetgah-linux-preview-x86_64.AppImage.sha256
