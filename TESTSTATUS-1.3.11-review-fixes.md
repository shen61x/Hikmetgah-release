# 1.3.11 – Prüfstand der Review-Korrekturen

Stand: 27. Dezember 2026, Branch `fix/1.3.11-review-findings`. Alle Prüfungen liefen in Kopien außerhalb des Repositorys. Die installierte App, Chats und Modelle blieben unverändert.

## Wirklich auf dem Mac ausgeführt (M4, 16 GB, macOS)

| Prüfung | Ergebnis |
|---|---|
| `macos/build.sh`: optimierter Build und Signaturprüfung | Bestanden |
| `HubSmoke`, `RAMSmoke`, `ArchitectureSmoke`, `Smoke` | 4/4 bestanden |
| `HubEngineIntegrationSmoke` mit echter llama.cpp-Engine b13547 und Metal | Bestanden (1) |
| Mac-Badge-Auswertung von 14 echten Startlogs der Engine b13547 | Bestanden (2) |
| Chat-Inhalte im Engine-Log bei Verbosity 3, 4 und 5 | Gemessen, siehe unten |

(1) Statt des Downloads von `stories260K.gguf` diente ein lokal erzeugtes Mini-Modell mit Zufallsgewichten; Größe und SHA-256 im Test waren in der Kopie entsprechend angepasst.
(2) Voll, 3/6, 0/6, ohne Layerzahl; MoE mit `--cpu-moe`, `--n-cpu-moe 2`, `-ot exps=CPU`; `--n-cpu-ffn 2`; automatische Anpassung (`--fit-target`); mit mmap und mit `--load-mode none`. Das Badge wurde über die Logik geprüft, nicht per Sichtprüfung im Fenster.

## Nur mit Ersatz auf dem Mac ausgeführt – kein Linux-Nachweis

| Prüfung | Ersatz | Ergebnis |
|---|---|---|
| Original `linux/app/executionmode.h` mit den Klassifizierungsprüfungen aus `test_desktop.cpp` | Kleiner Nachbau der benötigten Qt-Klassen, kein Qt | 63/63 bestanden |
| Dieselbe Datei gegen die 14 Startlogs | Qt-Nachbau; Logs stammen von Metal, nicht von Vulkan | Bestanden |
| `linux/packaging/test-llama-installer.sh` und Neustart nach `SIGKILL` | Nachgebildetes GNU-`mv -T` und `flock` | Bestanden |

## Nicht ausgeführt

- Kompilieren von `desktop.cpp`, `Main.qml` und den übrigen Qt-Quellen mit diesen Änderungen.
- Vollständige CTest-Suite (22 Tests), einschließlich der neuen Prüfungen in `test_desktop.cpp`, `test_input.cpp` und `test_runtime_fixture.cpp`.
- Start mit echter Vulkan-Engine. Die Pufferbezeichnung `Vulkan_Host` und das Laden ohne mmap sind nur mit Testtext bzw. Metal geprüft.

## Chat-Inhalte und Start-Log

Gemessen mit der echten Engine b13547:

| Verbosity | Gültige Anfrage | Antworttext | Fehlerhafte Anfrage (ungültiges JSON) |
|---|---|---|---|
| 3 (Standard) | Nicht im Log | Nicht im Log | Ausschnitt im Log |
| 4 (App) | Nicht im Log | Nicht im Log | Ausschnitt im Log |
| 5 (nicht verwendet) | Im Log | Im Log | Ausschnitt im Log |

- **Linux:** `llama-server.log` wird bei der Zeile „model loaded“ geschlossen, bevor der Server Anfragen annimmt. Alles danach wird gelesen und verworfen. Engines ohne diese Zeile: Schließen bei erkannter Bereitschaft, wie bisher; dort bleibt ein Zeitfenster bis zur nächsten Bereitschaftsprüfung, in dem ein fremder lokaler Client eine fehlerhafte Anfrage senden könnte.
- **Mac:** Startausgaben liegen nur im Arbeitsspeicher und werden nach Bereitschaft verworfen.

## MoE-Gewichte auf der CPU

llama.cpp meldet auch dann `6/6`, wenn alle MoE-Experten auf der CPU liegen. Ausgewertet werden deshalb zusätzlich die Warnung „tensor overrides to CPU“ (nur mit mmap) und CPU-Modellpuffer oberhalb der geschätzten Token-Embeddings. Anzeige: Linux `GPU + CPU · 6/6 · Gewichte teils auf CPU`, Mac `GPU + CPU · 6/6`.

Grenzen: Ohne mmap ist die Größe eine Schätzung. Sehr kleine CPU-Anteile können unerkannt bleiben; ungewöhnlich große Embeddings auf der CPU erscheinen als GPU + CPU. Ein nur auf der CPU liegender KV-Cache (`--no-kv-offload`) wird nicht ausgewertet.

## Offen auf dem ThinkPad

1. `bash install-linux.sh --test` vollständig, erwartet 22/22 ohne übersprungene Tests. Der Befehl installiert den Build; für einen isolierten Lauf `XDG_DATA_HOME` und `XDG_BIN_HOME` auf einen leeren Ordner setzen.
2. Vulkan-Start mit vollständiger Auslagerung: `GPU · Vulkan · x/x`.
3. MoE-Modell mit `LLAMA_ARG_N_CPU_MOE=2` in der Umgebung der App: `GPU + CPU · x/x · Gewichte teils auf CPU`.
4. Teil-Auslagerung mit `LLAMA_ARG_N_GPU_LAYERS=3`: `GPU + CPU · 3/x`.
5. Nach einem Chat: `llama-server.log` endet bei „model loaded“ und enthält keinen Chattext.
