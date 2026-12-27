# Teststatus: Modellberatung vor dem Download

Stand 27.12.2026, Branch `feature/model-performance-advisor`, Basis `8086609`. Testgerät: Mac mit M4, 16 GB. Methode und Quellen: [docs/MODEL-ADVISOR.md](docs/MODEL-ADVISOR.md).

## Auf dem Mac ausgeführt

| Prüfung | Ergebnis |
|---|---|
| `shared/test_modeladvisor.c` als C99 (mit Adress- und UB-Prüfung) und als C++17 | 18.930 Prüfungen, 0 Fehler |
| Vollständiger Build mit `macos/build.sh` und Seed-App 1.3.11 | `macos/.build/Hikmetgâh.app`, Version 1.3.11 (81) |
| `codesign --verify --strict --deep` | Gültig, ad hoc signiert, nicht notarisiert |
| `macos/test-model-startup.sh` mit dem neuen Build: CPU-Rückfall, Metal 6/6 Layer, echte Antwort, Neustart (2) | 7/7 bestanden |
| `AdvisorSmoke`: gemessen, hochgerechnet, unbekannt, passt nicht, Suche, DE/EN/TR | Bestanden |
| `HubSmoke`, `RAMSmoke`, `ArchitectureSmoke`, `Smoke`, `PreviewSmoke`, `LocalDiagnosticSmoke`, `DownloadsInventorySmoke`, `PersonalContextSmoke`, `PersonalFilesSmoke`, `PersonalTasksSmoke`, `DocumentWorkflowSmoke`, `PictureReferenceSmoke` | 12/12 bestanden (1) |
| Gebaute App gestartet und bedient (3): Empfohlen, Coding, Hub-Suche, Quantisierungen, Details, Kontextwechsel | Karten überall sichtbar |

(1) Mit eigenem leerem Heimatordner; echte Chats, Modelle und App-Einstellungen wurden nicht verwendet.
(2) Winziges öffentliches Testmodell (stories260K, SHA-256 geprüft) in einem temporären Ordner. Das prüft den Start, nicht das Tempo.
(3) Geprüft an einer Kopie mit identischem Programmcode, aber eigener App-Kennung. macOS speichert Einstellungen nach Kennung; der direkte Start hätte die Einstellungen der installierten App mitbenutzt.

Im Fenster angezeigt für Qwen3-8B, 16k Kontext: Q4_K_M 10–21, Q5_K_M 9–18, Q8_0 7–13 Tok/s. Bei 32k passt Q8_0 nicht mehr.

## Bei der Nachprüfung gefunden und behoben

- „Gemessen“ galt auch ohne bekannte GPU-Kernzahl und bei anderem RAM. Jetzt müssen beide mit der Quelle übereinstimmen.
- Ein M4 mit 8 GPU-Kernen galt als gleiche Hardware wie einer mit 10. Jetzt „ähnliche Hardware“ mit größerer Spanne.
- Die Obergrenze für Q8 war auf schnellen Chips zu niedrig (M4 Pro: veröffentlicht 30,7, Spanne bis 29,8).
- Hohe Werte waren zu genau gerundet, etwa 101–157; jetzt gröber.

Die Prüfungen decken Mac M4 16 GB, Intel-Laptop 16 GB, alte Intel-iGPU, RTX 4060 8 GB + 16 GB RAM und RTX 4090 + 64 GB ab. Dazu kommen Dense und MoE, Q2 bis Q8, 4k bis 128k Kontext, nur CPU, GPU, GPU + CPU sowie fehlende und widersprüchliche Eingaben. Außer dem M4 sind das **simulierte Gerätedaten**, keine Tests auf diesen Geräten.

## Nur mit Ersatz geprüft – kein Linux-Nachweis

| Prüfung | Ersatz | Ergebnis |
|---|---|---|
| Kartentexte aus `Main.qml`, DE/EN/TR | JavaScriptCore statt Qt | Sichtprüfung in Ordnung |

## Nicht ausgeführt

- Qt-Kompilierung von `advisor.h`, `catalog.cpp` und `Main.qml` sowie die CTest-Suite, einschließlich der neuen Prüfungen in `test_catalog.cpp` und `test_input.cpp`. Auf dem Mac fehlen Qt und CMake.
- Hardwareerkennung und Karte auf einem echten Linux-Gerät.
- Die gebaute App unter ihrer eigentlichen Kennung zu starten, aus dem Grund in (3).
- Notarisierung.
- Eigene Tempomessung: Ob die Schätzung auf diesem M4 zutrifft, wurde nicht nachgemessen.
- `AgentSmoke` und `PlanSmoke` lassen sich nicht bauen: `LocalAgents.swift` gehört schon in der Basis nicht zum Build. `UpdateSmoke` und `AppLaunchSmoke` wurden nicht gestartet, weil sie auf dieselbe Datei angewiesen sind und Programme auslösen können. Tests mit Bild-, Video- oder Druckmodellen wurden nicht ausgeführt.
