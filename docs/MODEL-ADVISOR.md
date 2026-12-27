# Modellberatung vor dem Download

Die Modellübersicht zeigt je Download, ob das Modell auf diesem Gerät voraussichtlich gut läuft. macOS und Linux nutzen dieselbe Datei: [`shared/modeladvisor.h`](../shared/modeladvisor.h). Sie enthält Messwerte und Rechenweg. Alles läuft lokal, ohne Telemetrie und ohne zusätzlichen Download.

## Was die Karte zeigt

- **Einstufung:** flüssig (ab etwa 10 Tok/s im ungünstigen Fall), brauchbar (im Mittel ab 5), langsam oder passt voraussichtlich nicht. Bei knappem Speicher höchstens „brauchbar“.
- **Ausgabetempo** als Spanne. Es geht um das Erzeugen von Text, nicht um das Einlesen der Frage.
- **Speicher** für Gewichte, Kontext und Reserve sowie die erwartete Ausführung auf CPU, GPU oder beiden.
- **Grundlage:** drei Stufen, damit gleiche Chipnamen nicht verwechselt werden:
  - „gemessen“: Modell, Quantisierung, Backend, Chip, GPU-Kernzahl **und** RAM (bei Grafikkarten VRAM) stimmen mit der Quelle überein, Kontext höchstens 4k.
  - „gleicher Chip“: Chip und Kernzahl stimmen. Weicht der RAM ab oder nennt ihn die Quelle nicht, steht das auf der Karte.
  - „ähnliche Hardware“: andere oder unbekannte Kernzahl, anderer VRAM oder nur dieselbe Geräteklasse. Größere Spanne, geringe Sicherheit.
- **Rundung:** unter 3 Tok/s auf 0,5, bis 30 auf 1, bis 100 auf 5, darüber auf 10. Unter 1 Tok/s auf 0,1.
- **Vergleichsmessungen** mit Gerät, Modell, Quantisierung, Backend, Datum und Link.
- Ohne passende Messung: „Noch keine verlässliche Schätzung“, höchstens mit grober Einordnung.

Suchtreffer zeigen eine Kurzform. Dort ist noch keine Datei gewählt, gerechnet wird mit Q4_K_M.

## Linux: Intel Core Ultra 5 325/335 und ältere ThinkPads

Der Modellberater erkennt die suffixlosen Panther-Lake-Modelle 325 und 335 mit vier Xe-Kernen getrennt von stärkeren Ultra-300-Grafikvarianten. Der 322 hat lediglich zwei Xe-Kerne und übernimmt diese Messung nicht. [Eigenmessung am ThinkPad T14 Gen 7](benchmarks/thinkpad-t14g7-pantherlake.md), 16 GB: Llama 2 7B Q4_0 mit Vulkan und CPU im identischen Benchmark. Aus diesen echten Referenzwerten werden konservative Spannen für andere Modelle abgeleitet; unterschiedliche RAM-Geschwindigkeit, Leistungsprofil und Kontext bleiben Unsicherheiten.

Ein ThinkPad T490 mit i5-8365U, UHD 620 und 16 GB wird als Core-8-Generation mit getrennten CPU-/iGPU-Referenzen erkannt und ist im Regressionstest enthalten; die Ergebnisse sind Hochrechnungen, keine neue Messung auf einem T490.

## Beispiele

Bildschirmfotos aus dem signierten Mac-Build auf einem M4 mit 16 GB, mit leeren Testdaten:

| Empfohlen | Details aufgeklappt |
|---|---|
| ![Empfohlen](model-advisor/app-empfohlen.jpg) | ![Details](model-advisor/app-details.jpg) |

| Hub-Suche | Quantisierungen | Q8 bei 32k Kontext |
|---|---|---|
| ![Suche](model-advisor/app-suche.jpg) | ![Varianten](model-advisor/app-varianten.jpg) | ![32k](model-advisor/app-kontext-32k.jpg) |

Einzelne Karten: [englisch](model-advisor/karten-m4-en.png), [türkisch](model-advisor/karten-m4-tr.png), [gemessen und unbekannt](model-advisor/karten-gemessen-unbekannt-de.png).

Linux-Karte, RTX 4060 mit 16 GB RAM. Textwiedergabe, **kein Bildschirmfoto**; das Qt-Fenster wurde noch nicht gestartet:

```text
● Auf deinem Gerät: flüssig                         ca. 28–60 Tok/s
Hochrechnung aus Messungen auf ähnlicher Hardware · geringe Sicherheit
Speicher: ca. 6,2 / 7,2 GiB VRAM · davon Kontext (4k) 0,6 GiB
Läuft voraussichtlich auf: GPU
```

Ausgabe des Schätzers für die Testgeräte (Mac mit 16k Kontext, sonst 4k). Alle Tempowerte sind **Hochrechnungen**:

| Gerät | Modell | Einstufung | Ausgabe | Läuft auf | Bedarf / nutzbar | Grundlage |
|---|---|---|---|---|---|---|
| Mac M4, 16 GB | Qwen3-8B Q4_K_M | flüssig | 10-21 Tok/s | GPU | 7.7 / 12.5 GiB | gleicher Chip |
| Mac M4, 16 GB | Qwen3-8B Q8_0 | brauchbar | 7-13 Tok/s | GPU | 11.1 / 12.5 GiB | gleicher Chip |
| Mac M4, 16 GB | gpt-oss-20b MXFP4 (MoE) | passt voraussichtlich nicht | – | - | 15.6 / 12.5 GiB | – |
| Mac M4, 16 GB | Qwen3-30B-A3B Q4_K_M (MoE) | passt voraussichtlich nicht | – | - | 22.5 / 12.5 GiB | – |
| Intel-Laptop i7-1185G7, 16 GB, iGPU | Qwen3-8B Q4_K_M | brauchbar | 2.5-10 Tok/s | iGPU | 6.2 / 12.0 GiB | ähnliche Hardware |
| Intel-Laptop i7-1185G7, 16 GB, iGPU | Qwen3-8B Q8_0 | langsam | 1.5-6 Tok/s | iGPU | 9.6 / 12.0 GiB | ähnliche Hardware |
| Intel-Laptop i7-1185G7, 16 GB, iGPU | gpt-oss-20b MXFP4 (MoE) | passt voraussichtlich nicht | – | iGPU | 12.8 / 12.0 GiB | – |
| Intel-Laptop i7-1185G7, 16 GB, iGPU | Qwen3-30B-A3B Q4_K_M (MoE) | passt voraussichtlich nicht | – | iGPU | 19.4 / 12.0 GiB | – |
| Intel-Laptop i7-1185G7, 16 GB, nur CPU | Qwen3-8B Q4_K_M | langsam | 2.5-9 Tok/s | CPU | 6.2 / 12.0 GiB | ähnliche Hardware |
| Intel-Laptop i7-1185G7, 16 GB, nur CPU | Qwen3-8B Q8_0 | langsam | 1.5-6 Tok/s | CPU | 9.6 / 12.0 GiB | ähnliche Hardware |
| Intel-Laptop i7-1185G7, 16 GB, nur CPU | gpt-oss-20b MXFP4 (MoE) | passt voraussichtlich nicht | – | CPU | 12.8 / 12.0 GiB | – |
| Intel-Laptop i7-1185G7, 16 GB, nur CPU | Qwen3-30B-A3B Q4_K_M (MoE) | passt voraussichtlich nicht | – | CPU | 19.4 / 12.0 GiB | – |
| Alter Laptop i7-8550U, 16 GB, iGPU | Qwen3-8B Q4_K_M | langsam | 1.5-3 Tok/s | iGPU | 6.2 / 12.0 GiB | ähnliche Hardware |
| Alter Laptop i7-8550U, 16 GB, iGPU | Qwen3-8B Q8_0 | langsam | 0.9-2 Tok/s | iGPU | 9.6 / 12.0 GiB | ähnliche Hardware |
| Alter Laptop i7-8550U, 16 GB, iGPU | gpt-oss-20b MXFP4 (MoE) | passt voraussichtlich nicht | – | iGPU | 12.8 / 12.0 GiB | – |
| Alter Laptop i7-8550U, 16 GB, iGPU | Qwen3-30B-A3B Q4_K_M (MoE) | passt voraussichtlich nicht | – | iGPU | 19.4 / 12.0 GiB | – |
| RTX 4060 8 GB + 16 GB RAM | Qwen3-8B Q4_K_M | flüssig | 28-60 Tok/s | GPU | 6.2 / 7.2 GiB | ähnliche Hardware |
| RTX 4060 8 GB + 16 GB RAM | Qwen3-8B Q8_0 | brauchbar | 4-19 Tok/s | GPU+CPU | 9.6 / 19.2 GiB | ähnliche Hardware |
| RTX 4060 8 GB + 16 GB RAM | gpt-oss-20b MXFP4 (MoE) | flüssig | 10-50 Tok/s | GPU+CPU | 12.8 / 19.2 GiB | ähnliche Hardware |
| RTX 4060 8 GB + 16 GB RAM | Qwen3-30B-A3B Q4_K_M (MoE) | passt voraussichtlich nicht | – | GPU+CPU | 19.4 / 19.2 GiB | – |
| RTX 4090 24 GB + 64 GB RAM | Qwen3-8B Q4_K_M | flüssig | 100-180 Tok/s | GPU | 6.2 / 22.1 GiB | gleicher Chip |
| RTX 4090 24 GB + 64 GB RAM | Qwen3-8B Q8_0 | flüssig | 60-130 Tok/s | GPU | 9.6 / 22.1 GiB | gleicher Chip |
| RTX 4090 24 GB + 64 GB RAM | gpt-oss-20b MXFP4 (MoE) | flüssig | 100-280 Tok/s | GPU | 12.8 / 22.1 GiB | gleicher Chip |
| RTX 4090 24 GB + 64 GB RAM | Qwen3-30B-A3B Q4_K_M (MoE) | flüssig | 100-320 Tok/s | GPU | 19.4 / 22.1 GiB | gleicher Chip |
| Unbekannte Hardware | Qwen3-8B Q4_K_M | keine Schätzung | – | GPU | 6.2 / 11.0 GiB | – |
| Unbekannte Hardware | Qwen3-8B Q8_0 | keine Schätzung | – | GPU | 9.6 / 11.0 GiB | – |
| Unbekannte Hardware | gpt-oss-20b MXFP4 (MoE) | keine Schätzung | – | GPU+CPU | 12.8 / 36.0 GiB | – |
| Unbekannte Hardware | Qwen3-30B-A3B Q4_K_M (MoE) | keine Schätzung | – | GPU+CPU | 19.4 / 36.0 GiB | – |

## Rechenweg

1. **Modell:** Parameterzahl aus Name oder Hub-Metadaten. Widerspricht sie der Dateigröße, zählt die Dateigröße. Bei MoE belegen alle Gewichte Speicher, für das Tempo zählen die aktiven. Fehlt deren Zahl, gibt es keine Tok/s.
2. **Kontext (KV):** `60 × Parameter[Mrd.]^0,45` KiB je Token. Die Kurve soll eher zu hoch als zu niedrig liegen; genaue Schichtdaten sind vor dem Download nicht bekannt.
3. **Speicher:** Vom RAM bleiben 22 % frei, mindestens 3,5 GiB (unter 8 GB RAM: 2 GiB). Vom VRAM bleiben 8 % frei, mindestens 0,8 GiB.
4. **Ausführung:** Auf dem Mac GPU, oberhalb der Metal-Grenze CPU. Unter Linux GPU, wenn alles in den VRAM passt, sonst GPU + CPU.
5. **Tempo:** Ausgangspunkt ist die Messung von Llama 2 7B Q4_0 (3,56 GiB) auf derselben oder einer ähnlichen Hardware, umgerechnet auf die je Token gelesene Datenmenge. Kleine Modelle gewinnen weniger als proportional. Große Quants verlieren auf schnellen Chips weniger; das berücksichtigt die Obergrenze. MoE erhält einen Abschlag von 25–40 %. Der untere Wert nimmt einen vollen Kontext an.
6. **Sicherheitsspanne:** gleicher Chip × 0,80–1,10, ähnliche × 0,65–1,15, CPU und integrierte GPU × 0,65–1,20, GPU + CPU × 0,65–1,70, gemessen × 0,85–1,05.

## Grenzen

- Der MoE-Abschlag wurde an gpt-oss-20b eingestellt. Dass dessen Messungen in der Spanne liegen, ist eine Plausibilitätsprüfung, kein unabhängiger Beleg.
- Die Obergrenze für große Quants wurde an den Q8_0- und F16-Werten aus Diskussion 4167 eingestellt. Alle 34 Apple-Zeilen liegen jetzt in der Spanne. Auch das ist kein unabhängiger Beleg für andere Modelle.
- Die Quelle der gpt-oss-20b-Messung auf dem M4 Pro nennt keine GPU-Kernzahl. Sie gilt deshalb nur als Vergleich, nicht als „gemessen“.
- Für die **Desktop-RTX 4060** fand sich keine belastbare Primärmessung. Der Wert ist aus der RTX 4060 Mobile über die Speicherbandbreite hochgerechnet.
- Bandbreiten sind Herstellerangaben aus Fachwissen und wurden nicht einzeln online nachgeprüft.
- CPU- und iGPU-Werte gelten für Prozessorklassen. RAM-Takt und Kanäle sind nicht bekannt und ändern das Tempo stark.
- Hitze, Akkubetrieb, andere Apps, spekulatives Decoding und spätere Engine-Versionen sind nicht eingerechnet.
- Steht bei einer Messung „Quelle, Stand“, nennt die Quelle kein eigenes Messdatum. Das Datum ist dann der Tag des Abrufs oder der Stand der Seite.

## Quellen

Abgerufen am 27.12.2026. Jede Zeile in `hik_benches` enthält den Link zu ihrer Quelle.

| Inhalt | Quelle |
|---|---|
| Apple Silicon, Metal | [llama.cpp #4167](https://github.com/ggml-org/llama.cpp/discussions/4167); [M4](https://github.com/ggml-org/llama.cpp/discussions/4167#discussioncomment-11202046), [M4 Pro](https://github.com/ggml-org/llama.cpp/discussions/4167#discussioncomment-11185614), [M2](https://github.com/ggml-org/llama.cpp/discussions/4167#discussioncomment-7644774), [M3 Max](https://github.com/ggml-org/llama.cpp/discussions/4167#discussioncomment-7656623) |
| Grafikkarten und integrierte GPUs, Vulkan | [llama.cpp #10879](https://github.com/ggml-org/llama.cpp/discussions/10879) |
| NVIDIA, CUDA | [llama.cpp #15013](https://github.com/ggml-org/llama.cpp/discussions/15013) |
| gpt-oss-20b (MoE), auch GPU + CPU | [llama.cpp #15396](https://github.com/ggml-org/llama.cpp/discussions/15396) |
| Ältere Laptops, nur CPU | [mgroeber.de](https://www.mgroeber.de/benchmarking-llamacpp-on-legacy-hardware-2.html) |

## Neue Messung ergänzen

Zeile in `hik_benches` mit Link zur Primärquelle eintragen, bei neuer Hardware auch in `hik_hw`. Danach:

```bash
cc -std=c99 -Wall -Wextra shared/test_modeladvisor.c -lm -o /tmp/advisor-test && /tmp/advisor-test
```

`/tmp/advisor-test --table` gibt die Beispieltabelle aus.
