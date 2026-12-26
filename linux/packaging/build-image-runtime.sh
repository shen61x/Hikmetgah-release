#!/usr/bin/env bash
# Run in the Ubuntu 22.04 build container, after fetching the pinned source on the host.
set -euo pipefail
cd "$(dirname "$0")/.."
pin=da36a8e152bca4e6fcf10a9c11af5445082b1067
echo "Expected stable-diffusion.cpp source revision: $pin"
test -f build/stable-diffusion-source/CMakeLists.txt
test "$(cat build/stable-diffusion-source/.git/HEAD)" = "$pin"
cmake -S build/stable-diffusion-source -B build/stable-diffusion-portable -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DSD_BUILD_SHARED_LIBS=OFF -DSD_BUILD_EXAMPLES=ON \
  -DSD_VULKAN=OFF -DGGML_NATIVE=OFF -DGGML_BUILD_TESTS=OFF
cmake --build build/stable-diffusion-portable --target sd-cli --parallel "${HIKMETGAH_BUILD_JOBS:-2}"
