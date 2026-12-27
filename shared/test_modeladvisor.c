/* Checks the estimator shared by macOS and Linux. Prints the example table with --table.
 * cc -std=c99 -Wall -Wextra shared/test_modeladvisor.c -lm */
#include "modeladvisor.h"
#include <stdio.h>

static int failures = 0, checks = 0;
#define CHECK(x) do { ++checks; if (!(x)) { ++failures; fprintf(stderr, "Failed at line %d: %s\n", __LINE__, #x); } } while (0)
#define G(x) ((int64_t)((x) * 1073741824.0))
#define QWEN8 "Qwen/Qwen3-8B-GGUF"
#define QWEN30 "unsloth/Qwen3-30B-A3B-GGUF"

static const char *const levels[] = {"unknown", "fluent", "usable", "slow", "does not fit"};
static const char *const modes[] = {"-", "CPU", "GPU", "GPU+CPU", "iGPU"};
static const char *const bases[] = {"none", "measured", "same hardware", "similar hardware"};

static hik_advice dense8(const hik_device *d, int context) {
    return hik_advise(d, QWEN8, "Qwen3-8B-Q4_K_M.gguf", G(4.68), HIK_TOPO_DENSE, 8.19, 0, context);
}
static hik_advice moe30(const hik_device *d, int context) {
    return hik_advise(d, QWEN30, "Qwen3-30B-A3B-Q4_K_M.gguf", G(17.3), HIK_TOPO_MOE, 30.5, 3, context);
}
static void sane(hik_advice a) {
    CHECK(a.level >= 0 && a.level <= 4 && a.comparison_count >= 0 && a.comparison_count <= 3);
    CHECK(isfinite(a.tps_low) && isfinite(a.tps_high) && a.tps_low >= 0 && a.tps_low <= a.tps_high);
    CHECK(a.level != HIK_LEVEL_NOFIT || a.tps_high == 0);
    CHECK((a.basis == HIK_BASIS_NONE) == (a.tps_high == 0));
    CHECK((a.basis == HIK_BASIS_MEASURED) == (a.tps_measured > 0));
    for (int i = 0; i < a.comparison_count; ++i) CHECK(hik_bench_at(a.comparisons[i]) != NULL);
}
static void row(const char *device, const char *model, const hik_advice *a) {
    char speed[64] = "no number";
    if (a->tps_high > 0) snprintf(speed, sizeof speed, "%g-%g tok/s", hik_round(a->tps_low), hik_round(a->tps_high));
    printf("| %s | %s | %s | %s | %s | %.1f / %.1f GiB | %s |\n", device, model, levels[a->level], speed, modes[a->mode], a->need, a->available, bases[a->basis]);
}

int main(int argc, char **argv) {
    const hik_device m4 = hik_device_resolve(HIK_APPLE, "Apple M4", "", 0, 16, 0, 11.8, 10, HIK_ENGINE_GPU);
    const hik_device laptop = hik_device_resolve(HIK_LINUX, "11th Gen Intel(R) Core(TM) i7-1185G7 @ 3.00GHz", "", 1, 15.5, 0, 0, 0, HIK_ENGINE_GPU);
    const hik_device laptopCpu = hik_device_resolve(HIK_LINUX, "11th Gen Intel(R) Core(TM) i7-1185G7 @ 3.00GHz", "", 1, 15.5, 0, 0, 0, HIK_ENGINE_CPU_ONLY);
    const hik_device old = hik_device_resolve(HIK_LINUX, "Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz", "", 1, 15.5, 0, 0, 0, HIK_ENGINE_GPU);
    const hik_device rtx = hik_device_resolve(HIK_LINUX, "13th Gen Intel(R) Core(TM) i5-13400F", "NVIDIA GeForce RTX 4060", 0, 15.5, 8, 0, 0, HIK_ENGINE_GPU);
    const hik_device big = hik_device_resolve(HIK_LINUX, "AMD Ryzen 9 7950X 16-Core Processor", "NVIDIA GeForce RTX 4090", 0, 62, 24, 0, 0, HIK_ENGINE_GPU);
    const hik_device strange = hik_device_resolve(HIK_LINUX, "Mystery CPU", "Mystery GPU 9999", 0, 32, 12, 0, 0, HIK_ENGINE_GPU);
    const struct { const char *name; const hik_device *d; } all[] = {
        {"Mac M4, 16 GB", &m4}, {"Intel laptop i7-1185G7, 16 GB, iGPU", &laptop}, {"Intel laptop i7-1185G7, 16 GB, CPU only", &laptopCpu},
        {"Old laptop i7-8550U, 16 GB, iGPU", &old}, {"RTX 4060 8 GB + 16 GB RAM", &rtx}, {"RTX 4090 24 GB + 64 GB RAM", &big}, {"Unknown hardware", &strange}};
    const int devices = (int)(sizeof all / sizeof *all);

    /* Regression: real Linux CPUID text has no H suffix. Do not mix the
     * four-Xe-core 325/335 with the two-Xe-core 322 or the high-end H parts. */
    {
        int c, g;
        hik_match_cpu("Intel(R) Core(TM) Ultra 5 325", &c, &g);
        CHECK(c == hik_hw_find("cpu-u325") && g == hik_hw_find("igpu-ptl4"));
        hik_match_cpu("Intel Core Ultra 5 335", &c, &g);
        CHECK(c == hik_hw_find("cpu-u325") && g == hik_hw_find("igpu-ptl4"));
        hik_match_cpu("Intel Core Ultra 5 322", &c, &g);
        CHECK(c != hik_hw_find("cpu-u325") && g != hik_hw_find("igpu-ptl4"));
        hik_match_cpu("Intel Core Ultra 7 365H", &c, &g);
        CHECK(g == hik_hw_find("igpu-u3") && g != hik_hw_find("igpu-ptl4"));
        const hik_device ptl = hik_device_resolve(HIK_LINUX, "Intel(R) Core(TM) Ultra 5 325", "", 1, 15.15, 0, 0, 0, HIK_ENGINE_GPU);
        const hik_device ptlCpu = hik_device_resolve(HIK_LINUX, "Intel(R) Core(TM) Ultra 5 325", "", 1, 15.15, 0, 0, 0, HIK_ENGINE_CPU_ONLY);
        hik_advice pa = dense8(&ptl, 4096), pc = dense8(&ptlCpu, 4096);
        CHECK(pa.mode == HIK_MODE_IGPU && pa.tps_low > 0 && pa.basis == HIK_BASIS_SIMILAR_HARDWARE);
        CHECK(pc.mode == HIK_MODE_CPU && pc.tps_low > 0 && pc.basis == HIK_BASIS_SIMILAR_HARDWARE);
        CHECK(pa.comparison_count > 0 && !strcmp(hik_bench_at(pa.comparisons[0])->hw, "igpu-ptl4"));
        CHECK(pc.comparison_count > 0 && !strcmp(hik_bench_at(pc.comparisons[0])->hw, "cpu-u325"));
        CHECK(pa.tps_high > pc.tps_high && pa.tps_measured == 0 && pc.tps_measured == 0);
        const hik_device t490 = hik_device_resolve(HIK_LINUX, "Intel(R) Core(TM) i5-8365U CPU @ 1.60GHz", "", 1, 15.5, 0, 0, 0, HIK_ENGINE_GPU);
        const hik_device t490Cpu = hik_device_resolve(HIK_LINUX, "Intel(R) Core(TM) i5-8365U CPU @ 1.60GHz", "", 1, 15.5, 0, 0, 0, HIK_ENGINE_CPU_ONLY);
        CHECK(t490.cpu == hik_hw_find("cpu-i8") && t490.gpu == hik_hw_find("igpu-i8"));
        hik_advice ta = hik_advise(&t490, "Qwen/Qwen3-4B-GGUF", "Qwen3-4B-Q4_K_M.gguf", G(2.5), HIK_TOPO_DENSE, 4, 0, 4096);
        CHECK(ta.mode == HIK_MODE_IGPU && ta.tps_low > 0 && ta.tps_high >= ta.tps_low && ta.basis == HIK_BASIS_SIMILAR_HARDWARE);
        hik_advice tc = hik_advise(&t490Cpu, "Qwen/Qwen3-4B-GGUF", "Qwen3-4B-Q4_K_M.gguf", G(2.5), HIK_TOPO_DENSE, 4, 0, 4096);
        CHECK(tc.mode == HIK_MODE_CPU && tc.tps_high > ta.tps_high && tc.basis == HIK_BASIS_SIMILAR_HARDWARE);
    }

    if (argc > 1 && !strcmp(argv[1], "--table")) {
        puts("| Device | Model | Verdict | Output | Runs on | Memory / usable | Basis |\n|---|---|---|---|---|---|---|");
        for (int i = 0; i < devices; ++i) {
            const int context = all[i].d->platform == HIK_APPLE ? 16384 : 4096;
            hik_advice a = dense8(all[i].d, context); row(all[i].name, "Qwen3-8B Q4_K_M", &a);
            a = hik_advise(all[i].d, QWEN8, "Qwen3-8B-Q8_0.gguf", G(8.11), HIK_TOPO_DENSE, 8.19, 0, context); row(all[i].name, "Qwen3-8B Q8_0", &a);
            a = hik_advise(all[i].d, "ggml-org/gpt-oss-20b-GGUF", "gpt-oss-20b-mxfp4.gguf", G(11.27), HIK_TOPO_MOE, 0, 0, context); row(all[i].name, "gpt-oss-20b MXFP4 (MoE)", &a);
            a = moe30(all[i].d, context); row(all[i].name, "Qwen3-30B-A3B Q4_K_M (MoE)", &a);
        }
        return 0;
    }

    /* Data: every row needs a known device, a plausible value, a date and a primary source. */
    for (int i = 0; i < hik_bench_count(); ++i) {
        const hik_bench *b = hik_bench_at(i);
        CHECK(hik_hw_find(b->hw) >= 0);
        CHECK(!strncmp(b->url, "https://github.com/ggml-org/llama.cpp/discussions/", 50) || !strncmp(b->url, "https://www.mgroeber.de/", 24) || !strcmp(b->url, HIK_PTL_LOCAL));
        CHECK(b->tps > 0.1 && b->tps < 1000 && b->gib > 0 && b->active <= b->params);
        CHECK(strlen(b->date) == 10 && b->date[4] == '-' && *b->device && *b->backend && *b->quant);
    }
    for (int i = 0; i < hik_hw_count(); ++i) {
        const hik_hardware *h = hik_hw_at(i);
        CHECK(hik_hw_find(h->key) == i);
        CHECK(!*h->ref || (hik_hw_find(h->ref) >= 0 && !*hik_hw_at(hik_hw_find(h->ref))->ref));
    }
    CHECK(hik_bench_at(-1) == NULL && hik_hw_at(100000) == NULL);

    /* Required devices, dense model */
    hik_advice a = dense8(&m4, 4096);
    CHECK(a.level == HIK_LEVEL_FLUENT && a.mode == HIK_MODE_GPU && a.basis == HIK_BASIS_SAME_HARDWARE);
    CHECK(a.tps_low > 8 && a.tps_high < 26);
    CHECK(a.comparison_count > 0 && !strcmp(hik_bench_at(a.comparisons[0])->hw, "m4"));
    a = dense8(&laptop, 4096);
    CHECK(a.mode == HIK_MODE_IGPU && a.basis == HIK_BASIS_SIMILAR_HARDWARE && a.confidence == HIK_CONF_LOW);
    CHECK((a.notes & HIK_NOTE_RAM_SPEED_UNKNOWN) && a.tps_high < 12);
    a = dense8(&laptopCpu, 4096);
    CHECK(a.mode == HIK_MODE_CPU && a.tps_high > 0 && a.gpu_share == 0);
    a = dense8(&old, 4096);
    CHECK(a.level == HIK_LEVEL_SLOW && a.mode == HIK_MODE_IGPU && a.tps_high < 5);
    a = dense8(&rtx, 4096);
    CHECK(a.level == HIK_LEVEL_FLUENT && a.mode == HIK_MODE_GPU && a.basis == HIK_BASIS_SIMILAR_HARDWARE); /* desktop 4060: no primary measurement */
    a = dense8(&big, 4096);
    CHECK(a.level == HIK_LEVEL_FLUENT && a.mode == HIK_MODE_GPU && a.tps_low > 70);

    /* Quantization and context */
    a = hik_advise(&rtx, QWEN8, "Qwen3-8B-Q8_0.gguf", G(8.11), HIK_TOPO_DENSE, 8.19, 0, 4096);
    CHECK(a.mode == HIK_MODE_HYBRID && a.gpu_share > 0.3 && a.gpu_share < 1 && a.tps_high < dense8(&rtx, 4096).tps_low);
    const char *const names[] = {"Q2_K", "Q4_K_M", "Q5_K_M", "Q6_K", "Q8_0"};
    const double sizes[] = {3.06, 4.68, 5.45, 6.26, 8.11};
    double previous = 1e9, need = 0;
    for (int i = 0; i < 5; ++i) {
        char file[64];
        snprintf(file, sizeof file, "Qwen3-8B-%s.gguf", names[i]);
        CHECK(hik_find_quant(file) >= 0);
        a = hik_advise(&big, QWEN8, file, G(sizes[i]), HIK_TOPO_DENSE, 0, 0, 4096);
        CHECK(a.tps_high < previous && a.need > need && !(a.notes & HIK_NOTE_INCONSISTENT) && fabs(a.params - 8) < 0.01);
        previous = a.tps_high; need = a.need;
    }
    double kv = 0, low = 1e9;
    for (int c = 4096; c <= 131072; c *= 2) {
        a = dense8(&big, c);
        CHECK(a.kv > kv && a.tps_low < low);
        kv = a.kv; low = a.tps_low;
    }
    CHECK(fabs(hik_kv_gib(8, 8192) / hik_kv_gib(8, 4096) - 2) < 1e-9);
    CHECK(dense8(&rtx, 65536).mode != HIK_MODE_GPU); /* context alone pushes the model out of VRAM */
    CHECK(dense8(&m4, 131072).level == HIK_LEVEL_NOFIT);

    /* MoE: all weights occupy memory, only active weights set the speed. */
    a = moe30(&big, 4096);
    const hik_advice dense30 = hik_advise(&big, "x/Model-30B", "Model-30B-Q4_K_M.gguf", G(17.3), HIK_TOPO_DENSE, 30.5, 0, 4096);
    CHECK(a.mode == HIK_MODE_GPU && a.active == 3 && a.need == dense30.need && a.tps_low > 2 * dense30.tps_low && a.tps_high > 2 * dense30.tps_high);
    CHECK(moe30(&m4, 4096).level == HIK_LEVEL_NOFIT);
    CHECK(moe30(&m4, 4096).comparison_count > 0 || moe30(&m4, 4096).mode == HIK_MODE_UNKNOWN);
    a = hik_advise(&big, "x/Model-30B-MoE", "Model-30B-MoE-Q4_K_M.gguf", G(17.3), HIK_TOPO_MOE, 30, 0, 4096);
    CHECK(a.level == HIK_LEVEL_UNKNOWN && a.tps_high == 0 && a.coarse > 0 && (a.notes & HIK_NOTE_MOE_ACTIVE_UNKNOWN));
    double total = 0, active = 0;
    CHECK(hik_parse_params("Mixtral-8x7B-Instruct", &total, &active) && total > 44 && total < 50 && active > 12 && active < 14);
    total = active = 0;
    CHECK(hik_parse_params("Qwen3-30B-A3B", &total, &active) && total == 30 && active == 3);
    CHECK(!hik_parse_params("Model-v2-Instruct", &total, &active));

    /* Measured only for the exact configuration: chip, GPU cores, memory, model, quantization, context */
#define MAC(chip, ram, cores) hik_device_resolve(HIK_APPLE, chip, "", 0, ram, 0, 0, cores, HIK_ENGINE_GPU)
#define LLAMA(dev, context) hik_advise(&dev, "x/llama", "llama-2-7b.Q4_0.gguf", G(3.56), HIK_TOPO_DENSE, 0, 0, context)
    const hik_device m4ram32 = MAC("Apple M4", 32, 10), m4few = MAC("Apple M4", 32, 8), m4blind = MAC("Apple M4", 32, 0);
    a = LLAMA(m4ram32, 4096);
    CHECK(a.basis == HIK_BASIS_MEASURED && a.confidence == HIK_CONF_HIGH && a.tps_measured == 24.11);
    CHECK(a.tps_measured == hik_bench_at(a.comparisons[0])->tps && a.tps_low < a.tps_measured && a.tps_high > a.tps_measured);
    CHECK(!(a.notes & HIK_NOTE_MEMORY_DIFFERS) && LLAMA(m4ram32, 32768).basis != HIK_BASIS_MEASURED);
    a = LLAMA(m4, 4096); /* same chip and cores, 16 instead of 32 GB */
    CHECK(a.basis == HIK_BASIS_SAME_HARDWARE && a.tps_measured == 0 && (a.notes & HIK_NOTE_MEMORY_DIFFERS));
    CHECK(LLAMA(m4few, 4096).basis == HIK_BASIS_SIMILAR_HARDWARE && LLAMA(m4blind, 4096).basis == HIK_BASIS_SIMILAR_HARDWARE);
    CHECK(dense8(&m4few, 4096).confidence == HIK_CONF_LOW && dense8(&m4few, 4096).tps_low < dense8(&m4ram32, 4096).tps_low);
    CHECK(hik_advise(&m4ram32, "x/y", "llama-2-7b.Q8_0.gguf", G(6.67), HIK_TOPO_DENSE, 0, 0, 4096).basis == HIK_BASIS_SAME_HARDWARE);
    CHECK(hik_advise(&m4ram32, "x/y", "llama-2-7b-chat.Q4_0.gguf", G(3.56), HIK_TOPO_DENSE, 0, 0, 4096).basis == HIK_BASIS_SAME_HARDWARE);
    /* The source of the M4 Pro gpt-oss run does not state the core count. */
    const hik_device pro64 = MAC("Apple M4 Pro", 64, 20), pro24 = MAC("Apple M4 Pro", 24, 20), pro16 = MAC("Apple M4 Pro", 64, 16);
    CHECK(hik_advise(&pro64, "ggml-org/gpt-oss-20b-GGUF", "gpt-oss-20b-mxfp4.gguf", G(11.27), HIK_TOPO_MOE, 0, 0, 4096).basis == HIK_BASIS_SAME_HARDWARE);
    CHECK(LLAMA(pro24, 4096).tps_measured == 50.74 && LLAMA(pro16, 4096).tps_measured == 0);
    /* Chip names never spill over into another family member. */
    const char *const chips[] = {"Apple M4", "Apple M4 Pro", "Apple M4 Max", "Apple M1", "Apple M1 Ultra", "Apple M2 Max", "Apple M6"};
    const char *const keys[] = {"m4", "m4pro", "m4max32", "m1", "m1ultra", "m2max", "m6"};
    for (int i = 0; i < 7; ++i) CHECK(!strcmp(hik_hw_at(MAC(chips[i], 16, 0).gpu)->key, keys[i]));
    CHECK(MAC("Apple M40", 16, 10).gpu < 0 && MAC("Apple M4 Ultra", 64, 80).gpu < 0 && MAC("Apple M99 Pro", 16, 0).gpu < 0);
    /* Graphics cards: another VRAM size of the same name is not the same hardware. */
    const hik_device ti16 = hik_device_resolve(HIK_LINUX, "", "NVIDIA GeForce RTX 5060 Ti", 0, 32, 16, 0, 0, HIK_ENGINE_GPU);
    CHECK(dense8(&ti16, 4096).basis == HIK_BASIS_SIMILAR_HARDWARE);

    /* Other quantizations published for the same chips (discussion 4167). They are not shown as benchmarks;
     * they set the upper bound for large weights and must stay inside the range derived from Q4_0. */
    static const struct { const char *chip; int cores; double q8, f16; } others[] = {
        {"Apple M1", 7, 7.92, 0},
        {"Apple M1", 8, 7.91, 0},
        {"Apple M1 Pro", 14, 21.95, 12.75},
        {"Apple M1 Pro", 16, 22.34, 12.75},
        {"Apple M1 Max", 24, 37.81, 22.55},
        {"Apple M1 Max", 32, 40.2, 23.03},
        {"Apple M1 Ultra", 48, 55.69, 33.92},
        {"Apple M1 Ultra", 64, 59.87, 37.01},
        {"Apple M2", 8, 12.18, 0},
        {"Apple M2", 10, 12.21, 6.72},
        {"Apple M2 Pro", 16, 22.7, 12.47},
        {"Apple M2 Pro", 19, 23.01, 13.06},
        {"Apple M2 Max", 30, 39.97, 24.16},
        {"Apple M2 Max", 38, 41.83, 24.65},
        {"Apple M2 Ultra", 60, 62.14, 39.86},
        {"Apple M2 Ultra", 76, 66.64, 41.02},
        {"Apple M3", 10, 12.27, 0},
        {"Apple M3 Pro", 14, 17.44, 0},
        {"Apple M3 Pro", 18, 17.53, 9.89},
        {"Apple M3 Max", 30, 34.3, 19.54},
        {"Apple M3 Max", 40, 42.75, 25.09},
        {"Apple M3 Ultra", 60, 63.55, 42.24},
        {"Apple M3 Ultra", 80, 63.93, 39.78},
        {"Apple M4", 10, 13.54, 7.43},
        {"Apple M4 Pro", 16, 30.54, 17.19},
        {"Apple M4 Pro", 20, 30.69, 17.18},
        {"Apple M4 Max", 32, 43.87, 24.29},
        {"Apple M4 Max", 40, 54.05, 31.64},
        {"Apple M5", 10, 18.42, 0},
        {"Apple M5 Pro", 16, 38.94, 21.39},
        {"Apple M5 Pro", 20, 38.92, 21.55},
        {"Apple M5 Max", 40, 72.42, 37.11},
        {"Apple M5 Ultra", 80, 119.01, 73.60},
        {"Apple M6", 12, 21.01, 11.59},
    };
    for (int i = 0; i < (int)(sizeof others / sizeof *others); ++i) {
        const hik_device d = MAC(others[i].chip, 128, others[i].cores);
        const hik_advice q8 = hik_advise(&d, "x/y", "llama-2-7b.Q8_0.gguf", G(6.67), HIK_TOPO_DENSE, 0, 0, 4096);
        const hik_advice f16 = hik_advise(&d, "x/y", "llama-2-7b.F16.gguf", G(12.55), HIK_TOPO_DENSE, 0, 0, 4096);
        const int ok = q8.basis == HIK_BASIS_SAME_HARDWARE && q8.tps_low < others[i].q8 && q8.tps_high > others[i].q8 &&
            (others[i].f16 <= 0 || (f16.tps_low < others[i].f16 && f16.tps_high > others[i].f16));
        CHECK(ok);
        if (!ok) fprintf(stderr, "%s %d: Q8_0 %.1f in %.1f-%.1f, F16 %.1f in %.1f-%.1f\n", others[i].chip, others[i].cores,
                         others[i].q8, q8.tps_low, q8.tps_high, others[i].f16, f16.tps_low, f16.tps_high);
    }

    /* Every estimate stays a clear range, also after rounding, and differs between quantizations. */
    for (int i = 0; i < devices; ++i) {
        const hik_advice q4 = dense8(all[i].d, 4096);
        const hik_advice q8 = hik_advise(all[i].d, QWEN8, "Qwen3-8B-Q8_0.gguf", G(8.11), HIK_TOPO_DENSE, 8.19, 0, 4096);
        if (q4.tps_high <= 0) continue;
        CHECK(hik_round(q4.tps_high) >= 1.3 * hik_round(q4.tps_low) && hik_round(q8.tps_high) >= 1.3 * hik_round(q8.tps_low));
        CHECK(hik_round(q8.tps_low) < hik_round(q4.tps_low) && hik_round(q8.tps_high) < hik_round(q4.tps_high));
    }
    CHECK(fabs(hik_round(2.6) - 2.5) < 1e-9 && hik_round(9.6) == 10 && hik_round(53.8) == 55 && hik_round(157) == 160 && hik_round(0.94) > 0.89);

    /* Published gpt-oss-20b runs must lie inside the range derived from Llama 2 7B on the same device. */
    int compared = 0;
    for (int i = 0; i < hik_bench_count(); ++i) {
        const hik_bench *b = hik_bench_at(i);
        if (strcmp(b->model_key, "gptoss20b") || b->mode != HIK_MODE_GPU) continue;
        const int hw = hik_hw_find(b->hw);
        if (hik_speed_reference(hw, 0).mid <= 0) continue;
        hik_device d;
        memset(&d, 0, sizeof d);
        d.platform = hik_hw_at(hw)->kind == HIK_KIND_APPLE ? HIK_APPLE : HIK_LINUX;
        d.engine = HIK_ENGINE_GPU; d.ram = 64; d.vram = fmax(16, hik_hw_at(hw)->vram); /* every published card had 16 GB or more */ d.gpu = hw; d.cpu = -1; d.has_gpu = 1; d.cores = 0;
        a = hik_advise(&d, "x/y", "gpt-oss-20b-other-mxfp4.gguf", G(11.27), HIK_TOPO_MOE, 0, 0, 4096);
        ++compared;
        CHECK(a.basis != HIK_BASIS_MEASURED && a.mode == HIK_MODE_GPU);
        if (b->tps < a.tps_low || b->tps > a.tps_high) {
            ++failures;
            fprintf(stderr, "%s: published %.1f outside %.1f-%.1f\n", b->device, b->tps, a.tps_low, a.tps_high);
        }
    }
    CHECK(compared >= 8);
    /* Published hybrid run on the RTX 4060 Laptop GPU */
    const hik_device rtxm = hik_device_resolve(HIK_LINUX, "13th Gen Intel(R) Core(TM) i7-13700H", "NVIDIA GeForce RTX 4060 Laptop GPU", 0, 31, 8, 0, 0, HIK_ENGINE_GPU);
    a = hik_advise(&rtxm, "x/y", "gpt-oss-20b-mxfp4.gguf", G(11.27), HIK_TOPO_MOE, 0, 0, 4096);
    CHECK(a.mode == HIK_MODE_HYBRID && a.tps_low < 42.32 && a.tps_high > 42.32 && a.basis != HIK_BASIS_MEASURED);

    /* Hardware names */
#define NAME(text, vram, want) do { const int i_ = hik_match_gpu(text, vram); CHECK(!strcmp(i_ < 0 ? "" : hik_hw_at(i_)->key, want)); } while (0)
    NAME("NVIDIA GeForce RTX 4060 Laptop GPU", 8, "rtx4060m");
    NAME("NVIDIA GeForce RTX 4060 Ti", 16, "rtx4060ti");
    NAME("NVIDIA GeForce RTX 4070 Ti SUPER", 16, "rtx4070tis");
    NAME("NVIDIA GeForce RTX 3060", 12, "rtx3060");
    NAME("Navi 31 [Radeon RX 7900 XT/7900 XTX/7900M]", 24, "rx7900xtx");
    NAME("Navi 31 [Radeon RX 7900 XT/7900 XTX/7900M]", 20, "rx7900xt");
    NAME("Alder Lake-P GT2 [Iris Xe Graphics]", 0, "");
    NAME("", 0, "");

    /* Unknown, missing and contradictory input */
    a = dense8(&strange, 4096);
    CHECK(a.level == HIK_LEVEL_UNKNOWN && a.tps_high == 0 && a.comparison_count == 0 && (a.notes & HIK_NOTE_HARDWARE_UNKNOWN));
    const hik_device noRam = hik_device_resolve(HIK_LINUX, NULL, NULL, 0, NAN, -5, INFINITY, 0, HIK_ENGINE_UNKNOWN);
    a = dense8(&noRam, 4096);
    CHECK(a.level == HIK_LEVEL_UNKNOWN && a.need > 0 && a.tps_high == 0);
    a = hik_advise(&m4, NULL, NULL, 0, 0, 0, 0, 0);
    CHECK((a.notes & HIK_NOTE_INVALID) && a.level == HIK_LEVEL_UNKNOWN);
    CHECK(hik_advise(&m4, "a/b", "b-8B-Q4_0.gguf", -1, 0, 0, 0, 4096).notes & HIK_NOTE_INVALID);
    a = hik_advise(&m4, "a/b", "Model-70B-Q4_K_M.gguf", G(1), 0, 0, 0, 4096);
    CHECK((a.notes & HIK_NOTE_INCONSISTENT) && (a.notes & HIK_NOTE_PARAMS_FROM_SIZE) && a.params < 3 && a.confidence == HIK_CONF_LOW);
    a = hik_advise(&m4, "a/Model-GGUF", "Model-Q4_K_M.gguf", G(4), 0, 0, 0, 4096);
    CHECK((a.notes & HIK_NOTE_PARAMS_FROM_SIZE) && (a.notes & HIK_NOTE_ASSUMED_DENSE) && a.confidence == HIK_CONF_LOW);
    a = hik_advise(&m4, "Qwen/Qwen3-4B-GGUF", "", 0, 0, 0, 0, 4096);
    CHECK((a.notes & HIK_NOTE_ASSUMED_Q4) && a.tps_high > 0 && a.confidence == HIK_CONF_LOW);
    CHECK(hik_advise(&m4, "a/Something-GGUF", "", 0, 0, 0, 0, 4096).level == HIK_LEVEL_UNKNOWN);

    /* Nothing breaks for any device, size and context */
    for (int i = 0; i < devices; ++i)
        for (double size = 0.05; size < 800; size *= 1.7)
            for (int c = 0; c <= 262144; c = c ? c * 4 : 512)
                for (int t = 0; t < 3; ++t) sane(hik_advise(all[i].d, "a/b", "m-Q4_K_M.gguf", G(size), t, t == 2 ? size * 1.7 : 0, t == 2 ? size * 0.2 : 0, c));

    printf("%s: %d checks, %d failures, %d benchmark rows, %d gpt-oss comparisons\n", failures ? "FAIL" : "PASS", checks, failures, hik_bench_count(), compared);
    return failures != 0;
}
