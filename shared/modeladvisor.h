/* Hikmetgah model advisor: one estimator and one benchmark table for macOS and Linux.
 *
 * Included by Swift (-import-objc-header) and by the Qt app. Plain C99/C++17, no
 * allocation, no I/O, no network, no telemetry. Method and sources: docs/MODEL-ADVISOR.md
 *
 * Rules this file must keep:
 *  - HIK_BASIS_MEASURED only for the same model, quantization, backend, chip, GPU core count and
 *    memory size, all stated by the source. HIK_BASIS_SAME_HARDWARE: same chip and core count.
 *  - Every benchmark row is copied from the linked primary source.
 *  - Without a usable reference there is no number, only an optional coarse category.
 */
#ifndef HIK_MODEL_ADVISOR_H
#define HIK_MODEL_ADVISOR_H
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

enum { HIK_APPLE = 1, HIK_LINUX = 2 };
enum { HIK_TOPO_UNKNOWN = 0, HIK_TOPO_DENSE = 1, HIK_TOPO_MOE = 2 };
enum { HIK_ENGINE_UNKNOWN = 0, HIK_ENGINE_GPU = 1, HIK_ENGINE_CPU_ONLY = 2 };
enum { HIK_LEVEL_UNKNOWN = 0, HIK_LEVEL_FLUENT = 1, HIK_LEVEL_USABLE = 2, HIK_LEVEL_SLOW = 3, HIK_LEVEL_NOFIT = 4 };
enum { HIK_MODE_UNKNOWN = 0, HIK_MODE_CPU = 1, HIK_MODE_GPU = 2, HIK_MODE_HYBRID = 3, HIK_MODE_IGPU = 4 };
enum { HIK_BASIS_NONE = 0, HIK_BASIS_MEASURED = 1, HIK_BASIS_SAME_HARDWARE = 2, HIK_BASIS_SIMILAR_HARDWARE = 3 };
enum { HIK_CONF_NONE = 0, HIK_CONF_LOW = 1, HIK_CONF_MEDIUM = 2, HIK_CONF_HIGH = 3 };
enum { HIK_KIND_NONE = 0, HIK_KIND_APPLE = 1, HIK_KIND_DGPU = 2, HIK_KIND_IGPU = 3, HIK_KIND_CPU = 4 };
/* Assumptions and limits; the UIs translate each bit. */
enum {
    HIK_NOTE_ASSUMED_Q4 = 1,        /* no file chosen yet: size computed for Q4_K_M */
    HIK_NOTE_ASSUMED_DENSE = 2,     /* no topology metadata */
    HIK_NOTE_PARAMS_FROM_SIZE = 4,  /* parameter count derived from file size and quantization */
    HIK_NOTE_INCONSISTENT = 8,      /* name and file size contradict each other */
    HIK_NOTE_MOE_ACTIVE_UNKNOWN = 16,
    HIK_NOTE_TIGHT = 32,
    HIK_NOTE_ENGINE_UNCONFIRMED = 64,
    HIK_NOTE_HARDWARE_UNKNOWN = 128,
    HIK_NOTE_RAM_SPEED_UNKNOWN = 256,
    HIK_NOTE_CONTEXT_SLOWDOWN = 512,
    HIK_NOTE_METAL_LIMIT = 1024,
    HIK_NOTE_INVALID = 2048,
    HIK_NOTE_MEMORY_DIFFERS = 4096  /* same chip, but measured with other or unstated RAM */
};

typedef struct {
    const char *hw;        /* key into hik_hardware */
    const char *device;    /* as stated by the source */
    const char *memory;    /* "" when the source does not state it */
    const char *model;
    const char *model_key; /* normalized, for exact matching only */
    const char *quant;
    double gib, params, active; /* active == params for dense */
    const char *backend;
    int mode;
    double tps;            /* text generation (tg128), never prompt processing */
    const char *build;
    const char *date;
    int date_is_retrieval; /* 1: no own measurement date; state of the source page instead */
    const char *url;
} hik_bench;

typedef struct {
    const char *key, *match, *name;
    int kind;
    int cores;        /* Apple GPU cores; 0 = any */
    double vram;      /* GiB, 0 = shared memory */
    double bandwidth; /* GB/s, vendor specification; 0 = depends on installed RAM */
    const char *ref;  /* other hardware used when no own benchmark exists */
} hik_hardware;

typedef struct {
    int platform, engine;
    double ram, vram, metal_limit;
    int cores;
    int gpu, cpu; /* indices into hik_hardware, -1 = unknown */
    int has_gpu;  /* some GPU was detected, even if not in the table */
} hik_device;

typedef struct {
    int level, coarse, mode, basis, confidence, notes;
    double tps_low, tps_high, tps_measured;
    double weights, kv, need, available; /* GiB */
    double gpu_share;                    /* fraction of weights on the GPU */
    double params, active;               /* billions, 0 = unknown */
    int topology;
    int comparisons[3], comparison_count;
} hik_advice;

#define HIK_L2 "Llama 2 7B", "llama27b", "Q4_0", 3.56, 6.74, 6.74
#define HIK_OSS "gpt-oss-20b", "gptoss20b", "MXFP4", 11.27, 20.91, 3.6
#define HIK_GH "https://github.com/ggml-org/llama.cpp/discussions/"
#define HIK_READ "2026-12-27"
#define HIK_VK(hw, dev, tps, build) {hw, dev, "", HIK_L2, "Vulkan", HIK_MODE_GPU, tps, build, HIK_READ, 1, HIK_GH "10879"}
#define HIK_VI(hw, dev, tps, build) {hw, dev, "", HIK_L2, "Vulkan", HIK_MODE_IGPU, tps, build, HIK_READ, 1, HIK_GH "10879"}
#define HIK_CU(hw, dev, tps, build) {hw, dev, "", HIK_L2, "CUDA", HIK_MODE_GPU, tps, build, HIK_READ, 1, HIK_GH "15013"}
#define HIK_MT(hw, dev, tps, build) {hw, dev, "", HIK_L2, "Metal", HIK_MODE_GPU, tps, build, HIK_READ, 1, HIK_GH "4167"}
#define HIK_OSSG(hw, dev, mem, backend, tps, build) {hw, dev, mem, HIK_OSS, backend, HIK_MODE_GPU, tps, build, HIK_READ, 1, HIK_GH "15396"}
#define HIK_LEGACY "https://www.mgroeber.de/benchmarking-llamacpp-on-legacy-hardware-2.html"
#define HIK_PTL_LOCAL "https://github.com/shen61x/Hikmetgah-release/blob/main/docs/benchmarks/thinkpad-t14g7-pantherlake.md"

static const hik_bench hik_benches[] = {
    /* Apple Silicon, Metal */
    HIK_MT("m1", "Apple M1 (7 GPU cores)", 14.19, "8e672ef"),
    HIK_MT("m1", "Apple M1 (8 GPU cores)", 14.15, "8e672ef"),
    HIK_MT("m1pro", "Apple M1 Pro (14 GPU cores)", 35.52, "8e672ef"),
    HIK_MT("m1pro", "Apple M1 Pro (16 GPU cores)", 36.41, "8e672ef"),
    HIK_MT("m1max", "Apple M1 Max (24 GPU cores)", 54.61, "8e672ef"),
    HIK_MT("m1max", "Apple M1 Max (32 GPU cores)", 61.19, "8e672ef"),
    HIK_MT("m1ultra", "Apple M1 Ultra (48 GPU cores)", 74.93, "8e672ef"),
    HIK_MT("m2", "Apple M2 (8 GPU cores)", 21.70, "8e672ef"),
    {"m2", "Mac mini, Apple M2 (10 GPU cores)", "24 GB", HIK_L2, "Metal", HIK_MODE_GPU, 21.91, "8e672ef", "2023-11-22", 0, HIK_GH "4167#discussioncomment-7644774"},
    HIK_MT("m2pro", "Apple M2 Pro (16 GPU cores)", 37.87, "8e672ef"),
    HIK_MT("m2max", "Apple M2 Max (30 GPU cores)", 60.99, "8e672ef"),
    HIK_MT("m2ultra", "Apple M2 Ultra (60 GPU cores)", 88.64, "8e672ef"),
    HIK_MT("m3pro", "Apple M3 Pro (18 GPU cores)", 30.74, "8e672ef"),
    HIK_MT("m3max30", "Apple M3 Max (30 GPU cores)", 56.58, "8e672ef"),
    {"m3max40", "MacBook Pro 16, Apple M3 Max (40 GPU cores)", "", HIK_L2, "Metal", HIK_MODE_GPU, 66.31, "55978ce", "2023-11-24", 0, HIK_GH "4167#discussioncomment-7656623"},
    HIK_MT("m3ultra", "Apple M3 Ultra (60 GPU cores)", 88.40, "8e672ef"),
    {"m4", "Mac mini 2024, Apple M4 (10 GPU cores)", "32 GB", HIK_L2, "Metal", HIK_MODE_GPU, 24.11, "8e672ef", "2024-11-10", 0, HIK_GH "4167#discussioncomment-11202046"},
    HIK_MT("m4pro", "Apple M4 Pro (16 GPU cores)", 49.64, "8e672ef"),
    {"m4pro", "Apple M4 Pro (20 GPU cores)", "24 GB", HIK_L2, "Metal", HIK_MODE_GPU, 50.74, "8e672ef", "2024-11-08", 0, HIK_GH "4167#discussioncomment-11185614"},
    HIK_MT("m4max32", "Apple M4 Max (32 GPU cores)", 69.95, "8e672ef"),
    HIK_MT("m4max40", "Apple M4 Max (40 GPU cores)", 83.06, "8e672ef"),
    HIK_MT("m5pro", "Apple M5 Pro (20 GPU cores)", 66.33, "c1d0e7a"),
    HIK_MT("m5max", "Apple M5 Max (40 GPU cores)", 119.92, "c1d0e7a"),
    {"m6", "Mac mini, Apple M6 (12 GPU cores)", "32 GB", HIK_L2, "Metal", HIK_MODE_GPU, 35.74, "0c1e570", "2026-10-01", 0, HIK_GH "4167#discussioncomment-18694932"},
    HIK_MT("m1ultra", "Apple M1 Ultra (64 GPU cores)", 83.73, "8e672ef"),
    HIK_MT("m2pro", "Apple M2 Pro (19 GPU cores)", 38.86, "8e672ef"),
    HIK_MT("m2max", "Apple M2 Max (38 GPU cores)", 65.95, "8e672ef"),
    HIK_MT("m2ultra", "Apple M2 Ultra (76 GPU cores)", 94.27, "8e672ef"),
    HIK_MT("m3", "Apple M3 (10 GPU cores)", 21.34, "8e672ef"),
    HIK_MT("m3pro", "Apple M3 Pro (14 GPU cores)", 30.65, "8e672ef"),
    HIK_MT("m3ultra", "Apple M3 Ultra (80 GPU cores)", 92.14, "8e672ef"),
    HIK_MT("m5", "Apple M5 (10 GPU cores)", 31.88, "c1d0e7a"),
    HIK_MT("m5pro", "Apple M5 Pro (16 GPU cores)", 67.59, "60081bb"),
    HIK_MT("m5ultra", "Apple M5 Ultra (80 GPU cores)", 179.10, "c1d0e7a"),
    /* Mixture of experts, fully on the GPU */
    HIK_OSSG("m1pro", "Apple M1 Pro", "32 GB", "Metal", 45.68, "79c1160"),
    HIK_OSSG("m1max", "Apple M1 Max", "64 GB", "Metal", 75.15, "2e2b22b"),
    HIK_OSSG("m4max32", "Apple M4 Max", "36 GB", "Metal", 92.36, "79c1160"),
    {"m4pro", "Mac mini, Apple M4 Pro", "64 GB", HIK_OSS, "Metal", HIK_MODE_GPU, 63.34, "0fd90db", "2025-08-26", 0, HIK_GH "15396#discussioncomment-14226807"},
    HIK_OSSG("rtx3090", "NVIDIA GeForce RTX 3090", "24 GB VRAM", "CUDA", 161.77, "a094f38"),
    HIK_OSSG("rtx4090", "NVIDIA GeForce RTX 4090", "24 GB VRAM", "CUDA", 221.95, "a094f38"),
    HIK_OSSG("rtx4080s", "NVIDIA GeForce RTX 4080 SUPER", "16 GB VRAM", "CUDA", 186.51, "009b709"),
    HIK_OSSG("rtx5060ti", "NVIDIA GeForce RTX 5060 Ti", "16 GB VRAM", "CUDA", 111.51, "9ef6b0b"),
    HIK_OSSG("rtx5070ti", "NVIDIA GeForce RTX 5070 Ti", "16 GB VRAM", "CUDA", 189.45, "a094f38"),
    HIK_OSSG("rtx5080", "NVIDIA GeForce RTX 5080", "16 GB VRAM", "CUDA", 204.85, "a094f38"),
    HIK_OSSG("rtx5090", "NVIDIA GeForce RTX 5090", "32 GB VRAM", "CUDA", 282.51, "a094f38"),
    /* Mixture of experts, 16 expert layers on the CPU */
    {"rtx4060m", "NVIDIA GeForce RTX 4060 Laptop, Core i7-14700HX", "8 GB VRAM, 64 GB DDR5-5200", HIK_OSS, "CUDA", HIK_MODE_HYBRID, 42.32, "eeee367", "2025-11-10", 0, HIK_GH "15396#discussioncomment-14923651"},
    {"igpu-r5000", "Ryzen 5 5600H (Vega 7)", "64 GB DDR4-3200", HIK_OSS, "Vulkan", HIK_MODE_IGPU, 15.49, "bbac6a2", "2025-10-27", 0, HIK_GH "15396#discussioncomment-14796629"},
    /* Discrete GPUs */
    HIK_VK("rtx5090", "NVIDIA RTX 5090", 263.63, "ca71fb9"),
    HIK_VK("rtx4090", "NVIDIA RTX 4090", 187.97, "4ae88d0"),
    HIK_VK("rtx5080", "NVIDIA RTX 5080", 185.10, "f6b533d"),
    HIK_VK("rtx4080s", "NVIDIA RTX 4080 Super", 147.13, "81086cd"),
    HIK_CU("rtx4080", "NVIDIA RTX 4080", 142.49, "20638e4"),
    HIK_VK("rtx5070ti", "NVIDIA RTX 5070 Ti", 135.63, "d13d0f6"),
    HIK_CU("rtx5070", "NVIDIA RTX 5070", 127.54, ""),
    HIK_VK("rtx4070tis", "NVIDIA RTX 4070 Ti Super", 129.45, "4ae88d0"),
    HIK_VK("rtx4070ti", "NVIDIA RTX 4070 Ti", 110.53, "516a4ca"),
    HIK_VK("rtx4070s", "NVIDIA RTX 4070 Super", 108.74, "c945aaa"),
    HIK_VK("rtx4070", "NVIDIA RTX 4070", 92.29, "9a48399"),
    HIK_VK("rtx5060ti", "NVIDIA RTX 5060 Ti", 93.51, "89f10ba"),
    {"rtx4060ti", "NVIDIA GeForce RTX 4060 Ti", "8 GB VRAM", HIK_L2, "CUDA", HIK_MODE_GPU, 63.86, "89d1029", "2025-08-02", 0, HIK_GH "15013#discussioncomment-13972383"},
    HIK_VK("rtx4060m", "NVIDIA RTX 4060 Mobile", 59.53, "a5c07dc"),
    HIK_VK("rtx4050m", "NVIDIA RTX 4050 Mobile", 41.89, "d79d8f3"),
    HIK_VK("rtx3090", "NVIDIA RTX 3090", 164.05, "d05fe1d"),
    HIK_VK("rtx3080", "NVIDIA RTX 3080", 139.15, "7c7d6ce"),
    HIK_VK("rtx3070", "NVIDIA RTX 3070", 78.71, "1b8fb81"),
    HIK_VK("rtx3070m", "NVIDIA RTX 3070 Mobile", 63.64, "ceff6bb"),
    HIK_VK("rtx3060ti", "NVIDIA RTX 3060 Ti", 86.74, "b42c7fa"),
    HIK_VK("rtx3060", "NVIDIA RTX 3060", 75.94, "92c0b38"),
    HIK_VK("rtx3060m", "NVIDIA RTX 3060 Mobile", 49.03, "dbb3a47"),
    HIK_VK("rtx2080ti", "NVIDIA RTX 2080 Ti", 97.58, ""),
    HIK_VK("rtx2070s", "NVIDIA RTX 2070 Super", 64.64, "b7552cf"),
    HIK_CU("rtx2060s", "NVIDIA RTX 2060 Super", 60.04, "5c0eb5e"),
    HIK_VK("gtx1080ti", "NVIDIA GTX 1080 Ti", 67.75, "ac2557c"),
    HIK_VK("gtx1070", "NVIDIA GTX 1070", 41.48, "eec1e33"),
    HIK_CU("gtx1060", "NVIDIA GTX 1060", 27.79, "5fd160b"),
    HIK_VK("gtx1050ti", "NVIDIA GTX 1050 Ti", 20.96, "2f0c2db"),
    HIK_VK("rx7900xtx", "AMD Radeon RX 7900 XTX", 182.63, "304665f"),
    HIK_VK("rx7900xt", "AMD Radeon RX 7900 XT", 134.04, "6606b17"),
    HIK_VK("rx7800xt", "AMD Radeon RX 7800 XT", 120.86, "e5cd6e3"),
    HIK_VK("rx7600xt", "AMD Radeon RX 7600 XT", 53.02, "01d8eaa"),
    HIK_VK("rx7600", "AMD Radeon RX 7600", 58.03, "91f8c9c"),
    HIK_VK("rx9070xt", "AMD Radeon RX 9070 XT", 138.52, "e5cd6e3"),
    HIK_VK("rx9070", "AMD Radeon RX 9070", 119.71, "21c17b5"),
    HIK_VK("rx9060xt", "AMD Radeon RX 9060 XT", 71.07, "f1cee99"),
    HIK_VK("rx6900xt", "AMD Radeon RX 6900 XT", 108.00, "a972fae"),
    HIK_VK("rx6800xt", "AMD Radeon RX 6800 XT", 100.32, ""),
    HIK_VK("rx6800", "AMD Radeon RX 6800", 101.47, "f1cee99"),
    HIK_VK("rx6700xt", "AMD Radeon RX 6700 XT", 84.21, "b1b770d"),
    HIK_VK("rx6600xt", "AMD Radeon RX 6600 XT", 53.92, "091592d"),
    HIK_VK("rx6600", "AMD Radeon RX 6600", 50.57, "86a9c79"),
    HIK_VK("rx580", "AMD Radeon RX 580", 39.32, "de4c07f"),
    HIK_VK("arcb580", "Intel Arc B580", 70.14, "7f76692"),
    HIK_VK("arcb570", "Intel Arc B570", 49.64, "7f76692"),
    HIK_VK("arca770", "Intel Arc A770", 52.56, "a69d54f"),
    HIK_VK("arca750", "Intel Arc A750", 42.66, "c1b1876"),
    /* Integrated GPUs: speed depends on the installed RAM */
    HIK_VI("igpu-i8", "Intel Core 8000 series (iGPU)", 3.35, "c4df49a"),
    HIK_VI("igpu-i10", "Intel Core 1000 series (iGPU)", 4.25, ""),
    HIK_VI("igpu-i11", "Intel Core 11000 series (iGPU)", 10.39, "abb9f3c"),
    {"igpu-i11", "Core i7-1185G7 (Iris Xe)", "", HIK_L2, "Vulkan", HIK_MODE_IGPU, 5.89, "f3a4b16", "2025-06-01", 0, HIK_GH "10879#discussioncomment-13335413"},
    {"igpu-i12", "Core i7-12700H (Iris Xe, 96 EU)", "", HIK_L2, "Vulkan", HIK_MODE_IGPU, 9.88, "2924a0e", "2026-11-30", 0, HIK_GH "10879#discussioncomment-20033788"},
    HIK_VI("igpu-u1", "Intel Core Ultra 100 series (iGPU)", 8.21, "1d72c84"),
    HIK_VI("igpu-u2", "Intel Core Ultra 200 series (iGPU)", 24.37, "4a89937"),
    HIK_VI("igpu-u3", "Intel Core Ultra 300 series (iGPU)", 24.45, "481c65f"),
    {"igpu-ptl4", "ThinkPad T14 Gen 7, Core Ultra 5 325 (Intel Graphics, 4 Xe cores)", "15.15 GiB OS-visible (16 GB installed; RAM speed unverified)", HIK_L2, "Vulkan", HIK_MODE_IGPU, 17.383066, "f8de65784", "2026-12-28", 0, HIK_PTL_LOCAL},
    HIK_VI("igpu-n", "Intel N150 (iGPU)", 2.93, "4f63cd7"),
    HIK_VI("igpu-r3000", "AMD Ryzen 3000 series (iGPU)", 8.49, "1fe0029"),
    HIK_VI("igpu-r4000", "AMD Ryzen 4000 series (iGPU)", 9.63, "4b385bf"),
    HIK_VI("igpu-r5000", "AMD Ryzen 5000 series (iGPU)", 10.98, "d84635b"),
    {"igpu-r5000", "Ryzen 5 7530U (Vega 7)", "16 GB DDR4-3200", HIK_L2, "Vulkan", HIK_MODE_IGPU, 6.04, "7b9a6d7", "2026-12-09", 0, HIK_GH "10879#discussioncomment-20263309"},
    HIK_VI("igpu-r6000", "AMD Ryzen 6000 series (iGPU)", 21.26, "ee09828"),
    HIK_VI("igpu-r7000", "AMD Ryzen 7000 series (iGPU)", 19.91, "ebce03e"),
    HIK_VI("igpu-r8000", "AMD Ryzen 8000 series (iGPU)", 19.81, "1e9d771"),
    HIK_VI("igpu-ai300", "AMD Ryzen AI 300 series (iGPU)", 22.41, ""),
    HIK_VI("igpu-aimax", "AMD Ryzen AI Max+ 300 series (iGPU)", 51.81, "fb4b273"),
    /* CPU only */
    {"cpu-u325", "ThinkPad T14 Gen 7, Core Ultra 5 325 (8 threads, ngl 0)", "15.15 GiB OS-visible (16 GB installed; RAM speed unverified)", HIK_L2, "CPU (ngl 0)", HIK_MODE_CPU, 7.932794, "f8de65784", "2026-12-28", 0, HIK_PTL_LOCAL},
    {"cpu-i2", "Core i7-2640M (Dell Latitude E6420)", "8 GB", HIK_L2, "CPU", HIK_MODE_CPU, 1.90, "80f19b4", "2026-11-22", 1, HIK_LEGACY},
    {"cpu-i3", "Core i5-3470T (ZOTAC ZBOX ID89)", "8 GB", HIK_L2, "CPU", HIK_MODE_CPU, 2.46, "e3af556", "2026-11-22", 1, HIK_LEGACY},
    {"cpu-i8", "Core i7-8550U (Lenovo Yoga 730)", "16 GB", HIK_L2, "CPU", HIK_MODE_CPU, 6.37, "e3af556", "2026-11-22", 1, HIK_LEGACY},
    {"cpu-i11", "Core i7-1185G7", "", HIK_L2, "CPU (ngl 0)", HIK_MODE_CPU, 9.87, "ba8a1f9", "2025-01-10", 0, HIK_GH "10879#discussioncomment-11799541"},
    {"cpu-i11", "Core i7-1185G7", "", HIK_L2, "CPU (ngl 0)", HIK_MODE_CPU, 5.24, "f3a4b16", "2025-06-01", 0, HIK_GH "10879#discussioncomment-13335413"},
    {"cpu-ryzenai", "Ryzen AI 7 350 (Lenovo Yoga 7, GPU not used)", "32 GB", HIK_L2, "CPU", HIK_MODE_CPU, 10.27, "e3af556", "2026-11-22", 1, HIK_LEGACY},
};

/* Bandwidth: vendor specification (memory data rate x bus width / 8). */
static const hik_hardware hik_hw[] = {
    {"m1", "m1", "Apple M1", HIK_KIND_APPLE, 0, 0, 68, ""},
    {"m1pro", "m1 pro", "Apple M1 Pro", HIK_KIND_APPLE, 0, 0, 200, ""},
    {"m1max", "m1 max", "Apple M1 Max", HIK_KIND_APPLE, 0, 0, 400, ""},
    {"m1ultra", "m1 ultra", "Apple M1 Ultra", HIK_KIND_APPLE, 0, 0, 800, ""},
    {"m2", "m2", "Apple M2", HIK_KIND_APPLE, 0, 0, 100, ""},
    {"m2pro", "m2 pro", "Apple M2 Pro", HIK_KIND_APPLE, 0, 0, 200, ""},
    {"m2max", "m2 max", "Apple M2 Max", HIK_KIND_APPLE, 0, 0, 400, ""},
    {"m2ultra", "m2 ultra", "Apple M2 Ultra", HIK_KIND_APPLE, 0, 0, 800, ""},
    {"m3", "m3", "Apple M3", HIK_KIND_APPLE, 0, 0, 100, ""},
    {"m3pro", "m3 pro", "Apple M3 Pro", HIK_KIND_APPLE, 0, 0, 150, ""},
    {"m3max30", "m3 max", "Apple M3 Max", HIK_KIND_APPLE, 30, 0, 300, ""},
    {"m3max40", "m3 max", "Apple M3 Max", HIK_KIND_APPLE, 40, 0, 400, ""},
    {"m3ultra", "m3 ultra", "Apple M3 Ultra", HIK_KIND_APPLE, 0, 0, 800, ""},
    {"m4", "m4", "Apple M4", HIK_KIND_APPLE, 0, 0, 120, ""},
    {"m4pro", "m4 pro", "Apple M4 Pro", HIK_KIND_APPLE, 0, 0, 273, ""},
    {"m4max32", "m4 max", "Apple M4 Max", HIK_KIND_APPLE, 32, 0, 410, ""},
    {"m4max40", "m4 max", "Apple M4 Max", HIK_KIND_APPLE, 40, 0, 546, ""},
    {"m5", "m5", "Apple M5", HIK_KIND_APPLE, 0, 0, 153, ""},
    {"m5pro", "m5 pro", "Apple M5 Pro", HIK_KIND_APPLE, 0, 0, 307, ""},
    {"m5max", "m5 max", "Apple M5 Max", HIK_KIND_APPLE, 40, 0, 614, ""},
    {"m5ultra", "m5 ultra", "Apple M5 Ultra", HIK_KIND_APPLE, 0, 0, 1228, ""},
    {"m6", "m6", "Apple M6", HIK_KIND_APPLE, 12, 0, 170, ""},
    {"rtx5090", "rtx 5090", "GeForce RTX 5090", HIK_KIND_DGPU, 0, 32, 1792, ""},
    {"rtx5080", "rtx 5080", "GeForce RTX 5080", HIK_KIND_DGPU, 0, 16, 960, ""},
    {"rtx5070ti", "rtx 5070 ti", "GeForce RTX 5070 Ti", HIK_KIND_DGPU, 0, 16, 896, ""},
    {"rtx5070", "rtx 5070", "GeForce RTX 5070", HIK_KIND_DGPU, 0, 12, 672, ""},
    {"rtx5060ti", "rtx 5060 ti", "GeForce RTX 5060 Ti", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"rtx5060", "rtx 5060", "GeForce RTX 5060", HIK_KIND_DGPU, 0, 8, 448, "rtx5060ti"},
    {"rtx4090", "rtx 4090", "GeForce RTX 4090", HIK_KIND_DGPU, 0, 24, 1008, ""},
    {"rtx4080s", "rtx 4080 super", "GeForce RTX 4080 SUPER", HIK_KIND_DGPU, 0, 16, 736, ""},
    {"rtx4080", "rtx 4080", "GeForce RTX 4080", HIK_KIND_DGPU, 0, 16, 717, ""},
    {"rtx4070tis", "rtx 4070 ti super", "GeForce RTX 4070 Ti SUPER", HIK_KIND_DGPU, 0, 16, 672, ""},
    {"rtx4070ti", "rtx 4070 ti", "GeForce RTX 4070 Ti", HIK_KIND_DGPU, 0, 12, 504, ""},
    {"rtx4070s", "rtx 4070 super", "GeForce RTX 4070 SUPER", HIK_KIND_DGPU, 0, 12, 504, ""},
    {"rtx4070", "rtx 4070", "GeForce RTX 4070", HIK_KIND_DGPU, 0, 12, 504, ""},
    {"rtx4070m", "rtx 4070 mobile", "GeForce RTX 4070 Laptop", HIK_KIND_DGPU, 0, 8, 256, "rtx4060m"},
    {"rtx4060ti", "rtx 4060 ti", "GeForce RTX 4060 Ti", HIK_KIND_DGPU, 0, 8, 288, ""},
    {"rtx4060", "rtx 4060", "GeForce RTX 4060", HIK_KIND_DGPU, 0, 8, 272, "rtx4060m"},
    {"rtx4060m", "rtx 4060 mobile", "GeForce RTX 4060 Laptop", HIK_KIND_DGPU, 0, 8, 256, ""},
    {"rtx4050m", "rtx 4050 mobile", "GeForce RTX 4050 Laptop", HIK_KIND_DGPU, 0, 6, 192, ""},
    {"rtx3090", "rtx 3090", "GeForce RTX 3090", HIK_KIND_DGPU, 0, 24, 936, ""},
    {"rtx3080", "rtx 3080", "GeForce RTX 3080", HIK_KIND_DGPU, 0, 10, 760, ""},
    {"rtx3070", "rtx 3070", "GeForce RTX 3070", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"rtx3070m", "rtx 3070 mobile", "GeForce RTX 3070 Laptop", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"rtx3060ti", "rtx 3060 ti", "GeForce RTX 3060 Ti", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"rtx3060", "rtx 3060", "GeForce RTX 3060", HIK_KIND_DGPU, 0, 12, 360, ""},
    {"rtx3060m", "rtx 3060 mobile", "GeForce RTX 3060 Laptop", HIK_KIND_DGPU, 0, 6, 336, ""},
    {"rtx2080ti", "rtx 2080 ti", "GeForce RTX 2080 Ti", HIK_KIND_DGPU, 0, 11, 616, ""},
    {"rtx2070s", "rtx 2070 super", "GeForce RTX 2070 SUPER", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"rtx2060s", "rtx 2060 super", "GeForce RTX 2060 SUPER", HIK_KIND_DGPU, 0, 8, 448, ""},
    {"gtx1080ti", "gtx 1080 ti", "GeForce GTX 1080 Ti", HIK_KIND_DGPU, 0, 11, 484, ""},
    {"gtx1070", "gtx 1070", "GeForce GTX 1070", HIK_KIND_DGPU, 0, 8, 256, ""},
    {"gtx1060", "gtx 1060", "GeForce GTX 1060", HIK_KIND_DGPU, 0, 6, 192, ""},
    {"gtx1050ti", "gtx 1050 ti", "GeForce GTX 1050 Ti", HIK_KIND_DGPU, 0, 4, 112, ""},
    {"rx7900xtx", "7900 xtx", "Radeon RX 7900 XTX", HIK_KIND_DGPU, 0, 24, 960, ""},
    {"rx7900xt", "7900 xt", "Radeon RX 7900 XT", HIK_KIND_DGPU, 0, 20, 800, ""},
    {"rx7800xt", "7800 xt", "Radeon RX 7800 XT", HIK_KIND_DGPU, 0, 16, 624, ""},
    {"rx7600xt", "7600 xt", "Radeon RX 7600 XT", HIK_KIND_DGPU, 0, 16, 288, ""},
    {"rx7600", "rx 7600", "Radeon RX 7600", HIK_KIND_DGPU, 0, 8, 288, ""},
    {"rx9070", "rx 9070", "Radeon RX 9070", HIK_KIND_DGPU, 0, 16, 640, ""},
    {"rx9070xt", "9070 xt", "Radeon RX 9070 XT", HIK_KIND_DGPU, 0, 16, 640, ""},
    {"rx9060xt", "9060 xt", "Radeon RX 9060 XT", HIK_KIND_DGPU, 0, 8, 320, ""},
    {"rx6900xt", "6900 xt", "Radeon RX 6900 XT", HIK_KIND_DGPU, 0, 16, 512, ""},
    {"rx6800xt", "6800 xt", "Radeon RX 6800 XT", HIK_KIND_DGPU, 0, 16, 512, ""},
    {"rx6800", "rx 6800", "Radeon RX 6800", HIK_KIND_DGPU, 0, 16, 512, ""},
    {"rx6700xt", "6700 xt", "Radeon RX 6700 XT", HIK_KIND_DGPU, 0, 12, 384, ""},
    {"rx6600xt", "6600 xt", "Radeon RX 6600 XT", HIK_KIND_DGPU, 0, 8, 256, ""},
    {"rx6600", "rx 6600", "Radeon RX 6600", HIK_KIND_DGPU, 0, 8, 224, ""},
    {"rx580", "rx 580", "Radeon RX 580", HIK_KIND_DGPU, 0, 4, 256, ""},
    {"arcb580", "b580", "Arc B580", HIK_KIND_DGPU, 0, 12, 456, ""},
    {"arcb570", "b570", "Arc B570", HIK_KIND_DGPU, 0, 10, 380, ""},
    {"arca770", "a770", "Arc A770", HIK_KIND_DGPU, 0, 8, 512, ""},
    {"arca750", "a750", "Arc A750", HIK_KIND_DGPU, 0, 8, 512, ""},
    {"igpu-i8", "", "Intel UHD (Core 6000-9000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-i10", "", "Intel UHD/Iris Plus (Core 10th gen)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-i11", "", "Intel Iris Xe (Core 11th gen)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-i12", "", "Intel Iris Xe (Core 12th-14th gen mobile)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-u1", "", "Intel Arc (Core Ultra 100)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-u2", "", "Intel Arc (Core Ultra 200)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-u3", "", "Intel Arc (Core Ultra 300)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-ptl4", "", "Intel Graphics Panther Lake (4 Xe cores, Ultra 5 325/335)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-n", "", "Intel UHD (N series)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r3000", "", "Radeon (Ryzen 3000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r4000", "", "Radeon (Ryzen 4000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r5000", "", "Radeon (Ryzen 5000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r6000", "", "Radeon 600M (Ryzen 6000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r7000", "", "Radeon 700M (Ryzen 7000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-r8000", "", "Radeon 700M (Ryzen 8000)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-ai300", "", "Radeon 800M (Ryzen AI 300)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"igpu-aimax", "", "Radeon 8000S (Ryzen AI Max)", HIK_KIND_IGPU, 0, 0, 0, ""},
    {"cpu-i2", "", "Intel Core 2nd gen", HIK_KIND_CPU, 0, 0, 0, ""},
    {"cpu-i3", "", "Intel Core 3rd gen", HIK_KIND_CPU, 0, 0, 0, ""},
    {"cpu-i8", "", "Intel Core 8th gen", HIK_KIND_CPU, 0, 0, 0, ""},
    {"cpu-i11", "", "Intel Core 11th gen", HIK_KIND_CPU, 0, 0, 0, ""},
    {"cpu-u325", "", "Intel Core Ultra 5 325/335 (4 P + 4 LP-E cores)", HIK_KIND_CPU, 0, 0, 0, ""},
    {"cpu-ryzenai", "", "Ryzen AI 300", HIK_KIND_CPU, 0, 0, 0, ""},
    /* No own CPU benchmark: borrowed from the nearest older or slower measured class. */
    {"cpu-i4", "", "Intel Core 4th-7th gen", HIK_KIND_CPU, 0, 0, 0, "cpu-i3"},
    {"cpu-i9", "", "Intel Core 9th-10th gen", HIK_KIND_CPU, 0, 0, 0, "cpu-i8"},
    {"cpu-i12", "", "Intel Core 12th gen or newer", HIK_KIND_CPU, 0, 0, 0, "cpu-i11"},
    {"cpu-ryzen", "", "Ryzen", HIK_KIND_CPU, 0, 0, 0, "cpu-i8"},
};

static inline int hik_bench_count(void) { return (int)(sizeof hik_benches / sizeof *hik_benches); }
static inline int hik_hw_count(void) { return (int)(sizeof hik_hw / sizeof *hik_hw); }
static inline const hik_bench *hik_bench_at(int i) { return i >= 0 && i < hik_bench_count() ? &hik_benches[i] : NULL; }
static inline const hik_hardware *hik_hw_at(int i) { return i >= 0 && i < hik_hw_count() ? &hik_hw[i] : NULL; }
static inline int hik_hw_find(const char *key) {
    for (int i = 0; i < hik_hw_count(); ++i) if (!strcmp(hik_hw[i].key, key)) return i;
    return -1;
}

/* ---- small text helpers ---- */
static inline int hik_digit(char c) { return c >= '0' && c <= '9'; }
static inline char hik_low(char c) { return c >= 'A' && c <= 'Z' ? (char)(c + 32) : c; }
static inline int hik_alnum(char c) { c = hik_low(c); return hik_digit(c) || (c >= 'a' && c <= 'z'); }
/* " word word " with single spaces; keep: extra characters treated as part of a word */
static inline void hik_words(const char *in, char *out, size_t size, const char *keep) {
    size_t n = 0;
    out[n++] = ' ';
    for (; in && *in && n + 2 < size; ++in) {
        if (hik_alnum(*in) || strchr(keep, *in)) out[n++] = hik_low(*in);
        else if (out[n - 1] != ' ') out[n++] = ' ';
    }
    if (out[n - 1] != ' ') out[n++] = ' ';
    out[n] = 0;
}
static inline void hik_squash(const char *in, char *out, size_t size) {
    size_t n = 0;
    for (; in && *in && n + 1 < size; ++in) if (hik_alnum(*in)) out[n++] = hik_low(*in);
    out[n] = 0;
}
static inline double hik_number(const char **p) {
    double v = 0, f = 0.1;
    while (hik_digit(**p)) v = v * 10 + (*(*p)++ - '0');
    if (**p == '.' && hik_digit((*p)[1])) for (++*p; hik_digit(**p); ++*p, f /= 10) v += (**p - '0') * f;
    return v;
}
static inline int hik_has(const char *words, const char *word) {
    const size_t n = strlen(word);
    for (const char *p = words; (p = strstr(p, word)); ++p) if (p[-1] == ' ' && p[n] == ' ') return 1;
    return 0;
}

/* ---- quantization ---- */
typedef struct { const char *name; double bits; } hik_quant;
/* Effective bits per weight including embeddings, approximate. */
static const hik_quant hik_quants[] = {
    {"q4_k_m", 4.9}, {"q4_k_s", 4.7}, {"q4_k_xl", 5.0}, {"q4_k_l", 5.0}, {"q4_0", 4.55}, {"q4_1", 5.0},
    {"q5_k_m", 5.7}, {"q5_k_s", 5.6}, {"q5_k_xl", 5.8}, {"q5_0", 5.6}, {"q6_k", 6.6}, {"q8_0", 8.5},
    {"q3_k_m", 4.0}, {"q3_k_s", 3.6}, {"q3_k_l", 4.3}, {"q3_k_xl", 4.2}, {"q2_k", 3.1},
    {"iq4_xs", 4.4}, {"iq4_nl", 4.6}, {"iq3_m", 3.8}, {"iq3_xs", 3.4}, {"iq3_xxs", 3.2}, {"iq2_m", 2.8}, {"iq2_xxs", 2.3},
    {"iq1_m", 2.2}, {"iq1_s", 2.0}, {"mxfp4", 4.65}, {"bf16", 16.0}, {"f16", 16.0}, {"f32", 32.0},
};
static inline int hik_find_quant(const char *file) {
    char w[1024];
    hik_words(file, w, sizeof w, "_");
    for (int i = 0; i < (int)(sizeof hik_quants / sizeof *hik_quants); ++i) if (hik_has(w, hik_quants[i].name)) return i;
    return -1;
}

/* ---- parameters from the name: "8B", "30B-A3B", "8x7B" ---- */
static inline int hik_parse_params(const char *name, double *total, double *active) {
    char w[1024];
    hik_words(name, w, sizeof w, ".");
    for (const char *p = w; *p; ++p) {
        if (p == w || p[-1] != ' ' || !hik_digit(*p)) continue;
        const char *q = p;
        double v = hik_number(&q);
        if (*q == 'x' && hik_digit(q[1])) {
            ++q;
            const double each = hik_number(&q);
            /* Shared layers make the sum smaller than N x M; two experts are active in published NxM models. */
            if (*q == 'b' && !hik_alnum(q[1]) && each > 0 && v >= 2) { *total = v * each * 0.84; *active = 2 * each * 0.92; return 1; }
            continue;
        }
        if (*q != 'b' || hik_alnum(q[1]) || v <= 0 || v > 5000) continue;
        *total = v;
        if (q[1] == ' ' && q[2] == 'a' && hik_digit(q[3])) {
            const char *a = q + 3;
            const double x = hik_number(&a);
            if (*a == 'b' && !hik_alnum(a[1]) && x > 0 && x < v) *active = x;
        }
        return 1;
    }
    return 0;
}

/* ---- device ---- */
static inline int hik_match_gpu(const char *text, double vram) {
    static const char *const suffix[] = {"ti", "super", "xt", "xtx", "gre", "d", "m"};
    char w[512], words[512];
    hik_words(text, words, sizeof words, "");
    const int mobile = hik_has(words, "laptop") || hik_has(words, "mobile") || strstr(words, " max q ") != NULL;
    int best = -1;
    double bestBandwidth = 0;
    for (int i = 0; i < hik_hw_count(); ++i) {
        const hik_hardware *h = &hik_hw[i];
        if (h->kind != HIK_KIND_DGPU) continue;
        char pattern[64];
        hik_words(h->match, pattern, sizeof pattern, "");
        char *m = strstr(pattern, "mobile ");
        if ((m != NULL) != mobile) continue;
        if (m) *m = 0;
        strcpy(w, words);
        int ok = 0;
        for (const char *p = w; (p = strstr(p, pattern)); ++p) {
            const char *next = p + strlen(pattern);
            ok = 1;
            for (size_t k = 0; k < sizeof suffix / sizeof *suffix; ++k) {
                const size_t n = strlen(suffix[k]);
                if (!strncmp(next, suffix[k], n) && next[n] == ' ') ok = 0;
            }
            if (ok) break;
        }
        /* Names such as "RX 7900 XT/7900 XTX" cover several cards: reported VRAM decides, else the slowest. */
        if (!ok || (vram > 0 && vram < h->vram * 0.85)) continue;
        if (vram > 0 && best >= 0 && fabs(vram - h->vram) > fabs(vram - hik_hw[best].vram) + 0.5) continue;
        if (best < 0 || h->bandwidth < bestBandwidth || (vram > 0 && fabs(vram - h->vram) + 0.5 < fabs(vram - hik_hw[best].vram))) {
            best = i; bestBandwidth = h->bandwidth;
        }
    }
    return best;
}
static inline int hik_match_apple(const char *cpu, int cores) {
    char w[256];
    hik_words(cpu, w, sizeof w, "");
    if (!hik_has(w, "apple")) return -1;
    const int variant = hik_has(w, "pro") || hik_has(w, "max") || hik_has(w, "ultra");
    int best = -1;
    for (int i = 0; i < hik_hw_count(); ++i) {
        const hik_hardware *h = &hik_hw[i];
        if (h->kind != HIK_KIND_APPLE) continue;
        char pattern[64];
        hik_words(h->match, pattern, sizeof pattern, "");
        if (!strstr(w, pattern) || (variant && !strchr(h->match, ' '))) continue;
        if (best < 0) best = i;               /* rows with equal names are ordered slowest first */
        else if (cores > 0 && h->cores == cores) best = i;
    }
    return best;
}
/* CPU class and the integrated GPU that belongs to it. */
static inline void hik_match_cpu(const char *cpu, int *cpuIndex, int *igpuIndex) {
    char w[512];
    const char *c = NULL, *g = NULL;
    *cpuIndex = *igpuIndex = -1;
    hik_words(cpu, w, sizeof w, "");
    if (hik_has(w, "ryzen")) {
        const int ai = hik_has(w, "ai");
        c = "cpu-ryzen";
        if (ai && hik_has(w, "max")) { c = "cpu-ryzenai"; g = "igpu-aimax"; }
        else if (ai) {
            for (const char *p = w; *p; ++p)
                if (p[0] == ' ' && p[1] == '3' && hik_digit(p[2]) && hik_digit(p[3]) && p[4] == ' ') { c = "cpu-ryzenai"; g = "igpu-ai300"; }
        } else for (const char *p = w; *p; ++p) {
            if (*p != ' ' || !hik_digit(p[1]) || !hik_digit(p[2]) || !hik_digit(p[3]) || !hik_digit(p[4])) continue;
            const char s = p[5];
            if (s != 'u' && s != 'h') break;  /* desktop chips: different or no iGPU */
            const char gen = p[1], arch = p[3];
            /* 7000-series laptop names mix architectures; the third digit names it. */
            if (gen == '3') g = "igpu-r3000";
            else if (gen == '4') g = "igpu-r4000";
            else if (gen == '5' || (gen == '7' && arch == '3' && p[4] == '0')) g = "igpu-r5000";
            else if (gen == '6' || (gen == '7' && arch == '3')) g = "igpu-r6000";
            else if (gen == '7' && arch == '4') g = "igpu-r7000";
            else if (gen == '8' && arch == '4') g = "igpu-r8000";
            break;
        }
    } else if (hik_has(w, "ultra")) {
        c = "cpu-i12";
        for (const char *p = w; *p; ++p) {
            if (*p != ' ' || !hik_digit(p[1]) || !hik_digit(p[2]) || !hik_digit(p[3]) || hik_digit(p[4])) continue;
            const int mobile = p[4] == 'h' || p[4] == 'v' || p[4] == 'u' || p[4] == 'p';
            if (p[1] == '1' && mobile) g = "igpu-u1";
            if (p[1] == '2' && (p[4] == 'v' || (p[4] == 'h' && p[5] == ' '))) g = "igpu-u2";
            if (p[1] == '3' && (p[4] == 'h' || p[4] == 'x')) g = "igpu-u3";
            /* Intel ARK: 325 and 335 have the same four-Xe-core Intel Graphics
             * (device 0xB090) and 4 P + 4 LP-E CPU topology. The suffixless
             * 322 has only two Xe cores; do not identify it as the faster part.
             * Source: Intel SKU 245720, 245727 and 245716 specifications. */
            if (p[4] == ' ' && (!strncmp(p + 1, "325", 3) || !strncmp(p + 1, "335", 3))) {
                c = "cpu-u325"; g = "igpu-ptl4";
            }
            break;
        }
    } else {
        for (const char *p = w; *p; ++p) {
            if (p[0] == ' ' && p[1] == 'n' && (!strncmp(p + 2, "150 ", 4) || !strncmp(p + 2, "100 ", 4))) { g = "igpu-n"; break; }
            if (p[0] != ' ' || p[1] != 'i' || !strchr("3579", p[2]) || p[2] == 0 || p[3] != ' ' || !hik_digit(p[4])) continue;
            const char *q = p + 4;
            int number = 0, digits = 0;
            while (hik_digit(*q) && digits < 5) { number = number * 10 + (*q++ - '0'); ++digits; }
            if (digits < 4) { if (digits == 3) c = "cpu-i2"; break; }
            const int gen = digits == 5 ? number / 1000 : (number / 1000 == 1 ? number / 100 : number / 1000);
            const int mobile = *q == 'u' || *q == 'y' || *q == 'h' || *q == 'p' || *q == 'g' || *q == 'm';
            c = gen <= 2 ? "cpu-i2" : gen == 3 ? "cpu-i3" : gen <= 7 ? "cpu-i4" : gen == 8 ? "cpu-i8" :
                gen <= 10 ? "cpu-i9" : gen == 11 ? "cpu-i11" : "cpu-i12";
            if (gen >= 6 && gen <= 9) g = "igpu-i8";
            else if (gen == 10) g = "igpu-i10";
            else if (gen == 11 && mobile) g = "igpu-i11";
            else if (gen >= 12 && mobile) g = "igpu-i12";
            break;
        }
    }
    if (c) *cpuIndex = hik_hw_find(c);
    if (g) *igpuIndex = hik_hw_find(g);
}

/* gpu: discrete GPU name or "" ; vram 0 = not reported. integrated: 1 if only an integrated GPU exists. */
static inline hik_device hik_device_resolve(int platform, const char *cpu, const char *gpu, int integrated,
                                            double ram, double vram, double metal_limit, int cores, int engine) {
    hik_device d;
    memset(&d, 0, sizeof d);
    d.platform = platform; d.engine = engine; d.cores = cores;
    d.ram = isfinite(ram) && ram > 0 ? ram : 0;
    d.vram = isfinite(vram) && vram > 0 ? vram : 0;
    d.metal_limit = isfinite(metal_limit) && metal_limit > 0 ? metal_limit : 0;
    d.gpu = d.cpu = -1;
    if (platform == HIK_APPLE) { d.gpu = hik_match_apple(cpu, cores); d.has_gpu = 1; return d; }
    int igpu = -1;
    hik_match_cpu(cpu, &d.cpu, &igpu);
    if (integrated) { d.gpu = igpu; d.has_gpu = 1; d.vram = 0; }
    else if (gpu && *gpu) {
        d.gpu = hik_match_gpu(gpu, d.vram);
        d.has_gpu = 1;
        if (d.gpu >= 0 && d.vram <= 0) d.vram = hik_hw[d.gpu].vram;
    }
    return d;
}

/* ---- memory ---- */
static inline double hik_ram_budget(double ram) {
    const double reserve = fmax(ram < 8 ? 2.0 : 3.5, ram * 0.22);
    return ram > reserve ? ram - reserve : 0;
}
/* KV cache at 16 bit. Layer data is not known before the download; the curve sits at or
 * above common models with grouped-query attention (8B: 125 KiB/token, 32B: 256 KiB/token). */
static inline double hik_kv_gib(double params, int context) {
    return params > 0 ? 60.0 * pow(params, 0.45) * context / 1048576.0 : 0;
}

/* ---- speed ---- */
#define HIK_REF_GIB 3.56
typedef struct { double low, mid, high; int own, first, exact; } hik_reference;
/* GPU cores and memory exactly as stated by the source, 0 = not stated. */
static inline int hik_bench_cores(const hik_bench *b) {
    const char *p = strstr(b->device, " GPU cores");
    int v = 0, unit = 1;
    while (p && p > b->device && hik_digit(p[-1])) { v += (*--p - '0') * unit; unit *= 10; }
    return v;
}
static inline double hik_bench_memory(const hik_bench *b) { const char *p = b->memory; return hik_number(&p); }
static inline int hik_same_memory(double a, double b) { return a > 0 && b > 0 && fabs(a - b) <= 0.05 * b; }
/* Llama 2 7B Q4_0 generation speed of a device; spread of all entries, or scaled from a neighbour. */
/* With a known core count, entries for exactly that count win over the rest of the chip family. */
static inline hik_reference hik_speed_reference(int hw, int cores) {
    hik_reference r;
    memset(&r, 0, sizeof r);
    r.first = -1;
    if (hw < 0) return r;
    const hik_hardware *h = &hik_hw[hw];
    const char *key = h->key;
    double scale = 1;
    r.own = 1;
    if (*h->ref) {
        const int n = hik_hw_find(h->ref);
        if (n < 0) return r;
        r.own = 0; key = h->ref;
        if (h->bandwidth > 0 && hik_hw[n].bandwidth > 0) scale = h->bandwidth / hik_hw[n].bandwidth;
    }
    for (int i = 0; cores > 0 && i < hik_bench_count(); ++i)
        if (!strcmp(hik_benches[i].hw, key) && !strcmp(hik_benches[i].model_key, "llama27b") && hik_bench_cores(&hik_benches[i]) == cores) r.exact = 1;
    for (int i = 0; i < hik_bench_count(); ++i) {
        const hik_bench *b = &hik_benches[i];
        if (strcmp(b->hw, key) || strcmp(b->model_key, "llama27b") || (r.exact && hik_bench_cores(b) != cores)) continue;
        const double v = b->tps * scale;
        if (r.first < 0) { r.first = i; r.low = r.high = v; }
        r.low = fmin(r.low, v); r.high = fmax(r.high, v);
    }
    r.mid = sqrt(r.low * r.high);
    return r;
}
/* Seconds per token. gib: weights read per token plus cached context; bound: -1 slow, 0 middle, 1 fast. */
static inline double hik_seconds(double reference, double gib, int moe, int bound) {
    if (reference <= 0 || gib <= 0) return INFINITY;
    const double ratio = HIK_REF_GIB / gib;
    /* Small models gain less than their size suggests; large ones follow memory bandwidth. */
    const double exponent = ratio > 1 ? (bound < 0 ? 0.6 : bound ? 1.0 : 0.8) :
        /* Fast chips lose less on large weights: 0.9 up to 30 tokens/s falling to 0.6 from 75
         * (published Q8_0 and F16 runs on Apple chips, llama.cpp discussion 4167). */
        bound > 0 ? fmax(0.6, fmin(0.9, 0.9 - (reference - 30) * 0.3 / 45)) : 1.0;
    /* Expert routing overhead, calibrated on gpt-oss-20b versus Llama 2 7B on the same devices. */
    const double factor = moe ? (bound < 0 ? 0.60 : bound ? 0.75 : 0.73) : 1.0;
    return 1.0 / (reference * pow(ratio, exponent) * factor);
}
static inline int hik_level(double low, double high) {
    if (low >= 9.5) return HIK_LEVEL_FLUENT; /* shown as 10 */
    return sqrt(low * high) >= 5 ? HIK_LEVEL_USABLE : HIK_LEVEL_SLOW;
}
static inline void hik_exact_name(const char *file, char *out, size_t size) {
    /* File name without folder, quantization and extension; anything left over blocks an exact match. */
    const char *base = file;
    for (const char *p = file; p && *p; ++p) if (*p == '/') base = p + 1;
    char s[512];
    hik_squash(base, s, sizeof s);
    size_t n = strlen(s);
    if (n > 4 && !strcmp(s + n - 4, "gguf")) s[n -= 4] = 0;
    const int q = hik_find_quant(base);
    if (q >= 0) {
        char k[32];
        hik_squash(hik_quants[q].name, k, sizeof k);
        const size_t m = strlen(k);
        if (n > m && !strcmp(s + n - m, k)) s[n -= m] = 0;
    }
    strncpy(out, s, size - 1);
    out[size - 1] = 0;
}

/* repo: "owner/name"; file: selected GGUF or "" before a variant was chosen (bytes 0).
 * params/active in billions from metadata, 0 = unknown. */
static inline hik_advice hik_advise(const hik_device *d, const char *repo, const char *file, int64_t bytes,
                                    int topology, double params, double active, int context) {
    const double GIB = 1073741824.0;
    hik_advice a;
    memset(&a, 0, sizeof a);
    if (!repo) repo = "";
    if (!file) file = "";
    if (context < 512 || context > 1048576) context = 4096;
    if (!(isfinite(params) && params > 0)) params = 0;
    if (!(isfinite(active) && active > 0)) active = 0;

    /* 1. Model */
    double np = 0, na = 0;
    if (!hik_parse_params(file, &np, &na)) hik_parse_params(repo, &np, &na);
    if (np > 0) params = np; /* the hub total can describe another file of the repository */
    if (active <= 0 && topology != HIK_TOPO_DENSE) active = na;
    char squashed[1024];
    hik_squash(*file ? file : repo, squashed, sizeof squashed);
    /* Published architecture: 21B/3.6B and 117B/5.1B (OpenAI model card). */
    if (strstr(squashed, "gptoss20b")) { params = 20.91; active = 3.6; topology = HIK_TOPO_MOE; }
    else if (strstr(squashed, "gptoss120b")) { params = 116.83; active = 5.1; topology = HIK_TOPO_MOE; }
    if (topology == HIK_TOPO_UNKNOWN) {
        if (active > 0) topology = HIK_TOPO_MOE;
        else { topology = HIK_TOPO_DENSE; a.notes |= HIK_NOTE_ASSUMED_DENSE; }
    }
    const int q = hik_find_quant(file);
    if (bytes <= 0) {
        if (bytes < 0 || *file || params <= 0) { a.notes |= HIK_NOTE_INVALID; return a; }
        bytes = (int64_t)(params * 1e9 * 4.9 / 8);
        a.notes |= HIK_NOTE_ASSUMED_Q4;
    }
    const double bits = q >= 0 ? hik_quants[q].bits : 4.9;
    if (params > 0) {
        const double implied = bytes * 8.0 / (params * 1e9);
        if (implied < 1.0 || implied > 34 || (q >= 0 && (implied > bits * 3 || implied < bits / 3))) {
            a.notes |= HIK_NOTE_INCONSISTENT; params = 0; active = 0;
        }
    }
    if (params <= 0) { params = bytes * 8.0 / bits / 1e9; active = 0; a.notes |= HIK_NOTE_PARAMS_FROM_SIZE; }
    if (topology == HIK_TOPO_DENSE) active = params;
    if (active >= params && topology == HIK_TOPO_MOE) active = 0;
    const int moe = topology == HIK_TOPO_MOE;
    if (moe && active <= 0) a.notes |= HIK_NOTE_MOE_ACTIVE_UNKNOWN;
    a.topology = topology; a.params = params; a.active = active;

    /* 2. Memory: all weights count, also for MoE. */
    a.weights = bytes / GIB;
    a.kv = hik_kv_gib(params, context);
    const double extra = fmax(a.kv + fmax(0.6, a.weights * 0.05), fmax(1.5, a.weights * 0.12));
    a.need = a.weights + extra;
    if (d->ram <= 0) { a.notes |= HIK_NOTE_HARDWARE_UNKNOWN; return a; }
    const double budget = hik_ram_budget(d->ram);
    const int gpuUsable = d->has_gpu && d->engine != HIK_ENGINE_CPU_ONLY;
    if (gpuUsable && d->engine == HIK_ENGINE_UNKNOWN) a.notes |= HIK_NOTE_ENGINE_UNCONFIRMED;
    a.available = budget;
    if (d->platform == HIK_APPLE) {
        const double limit = d->metal_limit > 0 ? fmin(d->metal_limit, d->ram) : d->ram * (d->ram > 36 ? 0.75 : 0.66);
        if (a.need > budget) { a.level = HIK_LEVEL_NOFIT; a.mode = HIK_MODE_UNKNOWN; }
        else if (!gpuUsable || a.weights + a.kv > limit) { a.mode = HIK_MODE_CPU; if (gpuUsable) a.notes |= HIK_NOTE_METAL_LIMIT; }
        else { a.mode = HIK_MODE_GPU; a.gpu_share = 1; }
    } else if (gpuUsable && d->vram > 0) {
        const double usable = fmax(0, d->vram - fmax(0.8, d->vram * 0.08));
        const double onGpu = a.weights + extra;
        if (onGpu <= usable) { a.mode = HIK_MODE_GPU; a.gpu_share = 1; a.available = usable; }
        else {
            a.available = budget + usable;
            a.gpu_share = fmax(0, fmin(1, (usable - extra) / a.weights));
            /* What does not fit into VRAM must fit into RAM. */
            if (a.weights * (1 - a.gpu_share) + (a.gpu_share > 0 ? 0.6 : extra) > budget) { a.level = HIK_LEVEL_NOFIT; a.mode = HIK_MODE_HYBRID; }
            else a.mode = a.gpu_share > 0.02 ? HIK_MODE_HYBRID : HIK_MODE_CPU;
        }
    } else {
        a.mode = gpuUsable ? HIK_MODE_IGPU : HIK_MODE_CPU;
        if (gpuUsable) a.gpu_share = 1;
        if (a.need > budget) a.level = HIK_LEVEL_NOFIT;
    }
    const int nofit = a.level == HIK_LEVEL_NOFIT;
    if (!nofit && a.need > a.available * 0.88 && a.mode != HIK_MODE_GPU) a.notes |= HIK_NOTE_TIGHT;
    if (!nofit && d->platform == HIK_APPLE && a.need > budget * 0.88) a.notes |= HIK_NOTE_TIGHT;

    /* 3. Speed */
    const int hw = a.mode == HIK_MODE_CPU ? d->cpu : d->gpu;
    const hik_reference main = hik_speed_reference(hw, d->cores), cpu = hik_speed_reference(d->cpu, 0);
    const hik_hardware *h = hik_hw_at(hw);
    /* The same name is not enough: core count (Apple) or VRAM (graphics cards) must match as well. */
    const int sameChip = main.own && h && (h->kind == HIK_KIND_APPLE ? main.exact : h->kind == HIK_KIND_DGPU && hik_same_memory(d->vram, h->vram));
    if (!nofit && (a.mode == HIK_MODE_CPU || a.mode == HIK_MODE_IGPU || a.mode == HIK_MODE_HYBRID)) a.notes |= HIK_NOTE_RAM_SPEED_UNKNOWN;
    if (!nofit) {
        const int known = main.mid > 0 && (a.mode != HIK_MODE_HYBRID || cpu.mid > 0);
        if (!known) {
            a.notes |= HIK_NOTE_HARDWARE_UNKNOWN;
            /* Categories only: Apple CPU fallback and CPU-bound parts are slow for anything but small models. */
            const double read = a.weights * (moe && active > 0 ? active / params : 1);
            if (a.mode == HIK_MODE_CPU || a.mode == HIK_MODE_IGPU) a.coarse = read > 2.5 ? HIK_LEVEL_SLOW : HIK_LEVEL_USABLE;
        } else {
            const double read = a.weights * (active > 0 ? active / params : 1);
            const double share = a.gpu_share;
            double t[3];
            for (int k = 0; k < 3; ++k) {
                const int bound = k - 1;
                /* The filled part of the context is read for every token: full, a quarter, empty. */
                const double cached = a.kv * (k == 0 ? 1.0 : k == 1 ? 0.25 : 0.0);
                const double gpuRef = k == 0 ? main.low : k == 1 ? main.mid : main.high;
                const double cpuRef = k == 0 ? cpu.low : k == 1 ? cpu.mid : cpu.high;
                if (a.mode == HIK_MODE_HYBRID)
                    /* Experts are read from RAM without extra routing factor (matches published --n-cpu-moe runs). */
                    t[k] = hik_seconds(gpuRef, read + cached, moe, bound) * share +
                           (1 - share) * read / (cpuRef * HIK_REF_GIB);
                else t[k] = hik_seconds(gpuRef, read + cached, moe, bound);
            }
            /* Safety margin by quality of the reference. */
            double lowF = 0.80, highF = 1.10;
            a.basis = sameChip ? HIK_BASIS_SAME_HARDWARE : HIK_BASIS_SIMILAR_HARDWARE;
            a.confidence = HIK_CONF_MEDIUM;
            if (!sameChip) { lowF = 0.65; highF = 1.15; a.confidence = HIK_CONF_LOW; }
            if (a.mode == HIK_MODE_CPU || a.mode == HIK_MODE_IGPU) {
                /* Processor classes, not one exact chip: never "same hardware". */
                lowF = 0.65; highF = 1.20; a.confidence = HIK_CONF_LOW; a.basis = HIK_BASIS_SIMILAR_HARDWARE;
            }
            if (a.mode == HIK_MODE_HYBRID) { lowF = 0.65; highF = 1.70; a.confidence = HIK_CONF_LOW; a.basis = HIK_BASIS_SIMILAR_HARDWARE; }
            if (a.notes & (HIK_NOTE_ASSUMED_Q4 | HIK_NOTE_INCONSISTENT | HIK_NOTE_ENGINE_UNCONFIRMED | HIK_NOTE_PARAMS_FROM_SIZE)) a.confidence = HIK_CONF_LOW;
            const double low = lowF / t[0], high = highF / t[2];
            if (moe && active <= 0) {
                /* Reading all experts is the worst case: usable as a category, not as a number. */
                a.coarse = hik_level(low, high); a.basis = HIK_BASIS_NONE; a.confidence = HIK_CONF_NONE;
            } else {
                a.tps_low = low; a.tps_high = high;
                a.level = hik_level(low, high);
                if ((a.notes & HIK_NOTE_TIGHT) && a.level == HIK_LEVEL_FLUENT) a.level = HIK_LEVEL_USABLE;
                if (a.kv > read * 0.25) a.notes |= HIK_NOTE_CONTEXT_SLOWDOWN;
            }
        }
    }

    /* 4. Comparable measurements */
    char exact[512];
    hik_exact_name(file, exact, sizeof exact);
    double score[3] = {0, 0, 0};
    int memoryMatches = 0;
    for (int i = 0; i < hik_bench_count(); ++i) {
        const hik_bench *b = &hik_benches[i];
        const int bh = hik_hw_find(b->hw);
        if (!h || bh < 0) continue;
        const int sameHw = bh == hw, sameModel = *file && q >= 0 && !strcmp(exact, b->model_key) &&
            !strcmp(hik_quants[q].name, !strcmp(b->quant, "MXFP4") ? "mxfp4" : "q4_0");
        const hik_reference other = hik_speed_reference(bh, 0);
        if (!sameHw) {
            if (hik_hw[bh].kind != h->kind || main.mid <= 0 || other.mid <= 0) continue;
            const double away = other.mid / main.mid;
            if (away > 1.6 || away < 1 / 1.6) continue;
        }
        const double distance = main.mid > 0 && other.mid > 0 ? fabs(log(other.mid / main.mid)) : 0;
        double s = 10 - 15 * distance + (sameHw ? 60 : 0) + (sameModel ? 50 : 0) + ((b->active < b->params) == moe ? 20 : 0) +
            (!b->date_is_retrieval ? 3 : 0) + (b->mode == a.mode ? 5 : 0);
        const int cores = hik_bench_cores(b);
        const int sameCores = h->kind != HIK_KIND_APPLE || (d->cores > 0 && cores == d->cores);
        /* Integrated graphics and CPU inference use system RAM, not dedicated VRAM. */
        const int sameMemory = hik_same_memory(h->kind == HIK_KIND_DGPU ? d->vram : d->ram, hik_bench_memory(b));
        if (sameHw && sameCores) s += 4 + (sameMemory ? 4 : 0);
        if (sameHw && sameCores && sameMemory) memoryMatches = 1;
        const int backendFits = d->platform == HIK_APPLE ? !strcmp(b->backend, "Metal") : !strcmp(b->backend, "Vulkan");
        if (sameHw && sameModel && sameCores && backendFits && b->mode == a.mode && b->mode == HIK_MODE_GPU &&
            context <= 4096 && !nofit && a.basis != HIK_BASIS_MEASURED) {
            /* Other or unstated memory size: a good anchor, but not a measurement of this configuration. */
            a.basis = sameMemory ? HIK_BASIS_MEASURED : HIK_BASIS_SAME_HARDWARE;
            a.confidence = sameMemory ? HIK_CONF_HIGH : HIK_CONF_MEDIUM;
            a.tps_measured = sameMemory ? b->tps : 0;
            a.tps_low = b->tps * (sameMemory ? 0.85 : 0.80); a.tps_high = b->tps * (sameMemory ? 1.05 : 1.10);
            a.level = hik_level(a.tps_low, a.tps_high);
            if ((a.notes & HIK_NOTE_TIGHT) && a.level == HIK_LEVEL_FLUENT) a.level = HIK_LEVEL_USABLE;
            s += 100;
        }
        for (int k = 0; k < 3; ++k) {
            if (k < a.comparison_count && score[k] >= s) continue;
            for (int m = 2; m > k; --m) { score[m] = score[m - 1]; a.comparisons[m] = a.comparisons[m - 1]; }
            score[k] = s; a.comparisons[k] = i;
            if (a.comparison_count < 3) ++a.comparison_count;
            break;
        }
    }
    if (a.basis == HIK_BASIS_SAME_HARDWARE && d->platform == HIK_APPLE && !memoryMatches) a.notes |= HIK_NOTE_MEMORY_DIFFERS;
    return a;
}
/* Rounded for display, coarser with size: 0.1 below 1, 0.5 below 3, 1 below 30, 5 below 100, then 10. */
static inline double hik_round(double v) {
    const double step = v < 1 ? 0.1 : v < 3 ? 0.5 : v < 30 ? 1 : v < 100 ? 5 : 10;
    return floor(v / step + 0.5) * step;
}
#endif
