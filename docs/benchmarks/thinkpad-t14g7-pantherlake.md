# ThinkPad T14 Gen 7 — Panther Lake reference benchmark

Measured on December 28, 2026 (local time) for the Hikmetgâh model advisor. This is one real machine, not a guarantee of performance on every Core Ultra 300-series chip.

## Hardware and method

- Lenovo ThinkPad T14 Gen 7; Intel Core Ultra 5 325, 8 CPU cores/threads (4 P + 4 LP-E).
- Intel Graphics (Panther Lake), PCI ID 8086:B090, 4 Xe cores, shared memory (see [Intel 325 specifications](https://www.intel.com/content/www/us/en/products/sku/245720/intel-core-ultra-5-processor-325-12m-cache-up-to-4-50-ghz/specifications.html)). The [335](https://www.intel.com/content/www/us/en/products/sku/245727/intel-core-ultra-5-processor-335-12m-cache-up-to-4-60-ghz/specifications.html) has the same GPU class and CPU core topology; the [322](https://www.intel.com/content/www/us/en/products/sku/245716/intel-core-ultra-5-processor-322-12m-cache-up-to-4-40-ghz/specifications.html) has two Xe cores and is not grouped with these results.
- 16 GB installed; Linux /proc/meminfo MemTotal 15,883,712 KiB (~15.15 GiB OS-visible). Actual memory transfer rate was not verified.
- Omarchy Linux x86_64, kernel 7.3.10-6-omarchy, performance power profile. AC-online changed between observations; this was not a controlled AC-only run. Normal desktop apps were open; some pre-existing swap was in use. The results are therefore comparison anchors, not an exact promise.
- Official llama.cpp Vulkan release b13547, commit f8de65784; release SHA-256 `51ba3ee77cbdf977bb4a324a86338677bc3c2cf763b9e4ece8e36c541e62a818` verified.
- Model: [TheBloke/Llama-2-7B-GGUF](https://huggingface.co/TheBloke/Llama-2-7B-GGUF) revision `b4e04e128f421c93a5f1e34ac4d7ca9b0af47b80`, file `llama-2-7b.Q4_0.gguf`, SHA-256 `78b8f9777dd620ad29cd2cffb6653b17fa8a5b1fddc1b8821180d60eedd24d48` verified. Same reference model as [llama.cpp Vulkan discussion 10879](https://github.com/ggml-org/llama.cpp/discussions/10879). Model file and temporary runtime were not added to the repository.
- Three repetitions, eight threads, 512-token prompt processing (pp512) and 128-token generation (tg128), flash attention off. Vulkan: device Vulkan0, 100 GPU layers (all available layers); CPU: zero GPU layers. The CPU JSON also reports the compiled-in Vulkan backend, but its `n_gpu_layers` is 0.

Commands (with the verified official runtime in PATH/library path):

```bash
llama-bench -m llama-2-7b.Q4_0.gguf -ngl 100 -dev Vulkan0 -fa off -p 512 -n 128 -t 8 -r 3 -o json
llama-bench -m llama-2-7b.Q4_0.gguf -ngl 0 -fa off -p 512 -n 128 -t 8 -r 3 -o json
```

## Raw results (tokens/sec)

| Execution | Test | Mean | Std. dev. | Samples |
|---|---|---:|---:|---|
| Vulkan | pp512 | 403.561980 | 22.302731 | 395.7280, 386.2340, 428.7250 |
| Vulkan | tg128 | 17.383066 | 1.750737 | 18.4905, 18.2940, 15.3647 |
| CPU | pp512 | 256.128702 | 4.296706 | 253.2340, 261.0660, 254.0860 |
| CPU | tg128 | 7.932794 | 0.599991 | 8.6082, 7.7289, 7.4613 |

The estimator uses only the measured tg128 means as reference values. The shared-memory iGPU and CPU classes intentionally keep the result labeled “similar hardware” for model-speed estimates, because RAM speed, power, model architecture, and context vary. The published generic Ultra 300-series score is not substituted for the four-Xe-core 325/335 class.
