# Third-party dependency information (native source distribution)

The distributed archive contains Hikmetgâh source code, original artwork,
installation/build scripts and documentation. No Qt, FFmpeg, AppImage
runtime, shared-library binaries, inference runtime binaries or neural
model weights are included. The licenses of external dependencies remain
those of their respective rights holders. This is intentionally not an
AppImage redistribution or a claim that the earlier private AppImage satisfies
redistribution requirements.

## Build and system-provided dependencies

- Qt 6 (Core, GUI, Quick, QML, Network, Concurrent, Multimedia, Test), used
  under its applicable upstream open-source licenses. See
  https://doc.qt.io/qt-6/licensing.html and
  https://www.qt.io/development/open-source-lgpl-obligations .
  The installer builds from the included source using the user's own
  Qt development packages and dynamically links against them. It does not
  copy or restrict replacement of system Qt libraries. Users may build
  against their own compatible Qt SDK by selecting its CMake package.
- FFmpeg: optional system executable and Qt Multimedia's system media
  backend. Licenses depend on the distribution's configured build, including
  LGPL or GPL as applicable. See https://ffmpeg.org/legal.html .
  The installer does not package or distribute FFmpeg binaries.
- CMake, Ninja, C++ compiler, system QML plugins, optional PDF/OCR and
  GTK/WebKit tools: installed separately through their distribution packages.
  Original source and copyright terms are provided by those distributors.
  Debian sources: https://sources.debian.org/ .
  Arch package sources: https://gitlab.archlinux.org/archlinux/packaging/packages .

## Optional independently downloaded engines

The user may opt in to an upstream download with install-engines.sh.
The scripts contain pinned archive URLs and SHA-256 values; they copy the
upstream license notices into each local runtime. They do not distribute
the upstream archive through this release.

- llama.cpp b13547, MIT upstream, official CPU archive:
  https://github.com/ggml-org/llama.cpp/releases/tag/b13547
  SHA-256 def176c2c32f622a9a1eab3b02a07f73d213533294aa42ef840aefb1eaa41c56.
- whisper.cpp b5907, MIT upstream:
  https://github.com/ggml-org/whisper.cpp/releases/tag/b5907
  SHA-256 a6199027fe5b4239c84171d2bca4c0ff44ec86a515494d5a39b237b212d429bd.
- Real-ESRGAN v0.2.5.0 official Ubuntu portable package:
  https://github.com/xinntao/Real-ESRGAN/releases/tag/v0.2.5.0 .
  Local verification pin e5aa6eb131234b87c0c51f82b89390f5e3e642b7b70f2b9bbe95b6a285a40c96.
  No upstream release checksum was published in the previous verification.
  The original MIT, BSD-3-Clause and adjacent component notices for ncnn,
  libwebp and stb are fetched and verified separately by the script.
- Optional independent ComfyUI setup uses pinned source revisions from
  https://github.com/comfyanonymous/ComfyUI and
  https://github.com/city96/ComfyUI-GGUF . These projects have their own
  license files retained in their respective local checkout; additional
  dependencies and models retain their separate terms. The setup script
  verifies each model archive's recorded SHA-256 and size. Neither the
  projects nor their dependencies/weights are bundled here.

The original application can be rebuilt from this archive (see README-NATIVE).
No restriction on auditing or replacing external dependencies is imposed by
this installer. If a separate binary AppImage is distributed later, its exact
binary dependencies, corresponding source, notices and relinking obligations
must be audited for that separate artifact.
