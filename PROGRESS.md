# Hikmetgâh – Entwicklungsstand 1.3.11

**Datum:** 27. Dezember 2026
**Lokaler Git-Zweig:** `startup-fixes-local`
**Basis:** `d0359d2f50262f63e75bf7aac5fa3a5adbdc3770`

## 1. macOS: Oberfläche und Modellverwaltung

- Responsives Fensterlayout; unter 870 Punkten klappt die Seitenleiste automatisch ein. Sie lässt sich manuell öffnen und schließen.
- Kompakte Navigation für Chat, Coding und Audio sowie angepasste Composer-Bedienelemente.
- Bildmodellübersicht mit Status von ComfyUI und FLUX.2 Klein.
- Frei wählbarer Speicherort für neue Sprachmodell-Downloads. Bereits vorhandene Modelle bleiben an ihrem bisherigen Speicherort auffindbar.
- Erkennung und Auswahl einer kompatiblen vorhandenen llama.cpp-Engine; gebündelte Metal-Engine bleibt erhalten.
- macOS-App 1.3.11 optimiert gebaut, signaturgeprüft, lokal installiert und gestartet. Vorige App 1.3.8 als Rückfallkopie erhalten.

## 2. macOS: Modellstart und CPU-/GPU-Wechsel

- Erfolgreicher Startmodus und CPU-Rückfallgrund werden erfasst und in der Oberfläche angezeigt.
- CPU-Rückfall bei einem anderen laufenden llama-server auf Systemen mit bis zu 16 GiB RAM oder nach fehlgeschlagenem GPU-Start.
- Schaltfläche „Auf GPU neu starten“ prüft den Konflikt erneut und startet ausschließlich den eigenen Modellserver neu. Fremde Prozesse werden nicht beendet.
- Neue Hinweise auf Deutsch, Englisch und Türkisch.
- Beim Stoppen des eigenen Servers wird die Modusanzeige zurückgesetzt.

## 3. Linux: Modellstart

- Optionaler Vulkan-Installer: `bash install-engines.sh llama-vulkan`.
- Offizielles llama.cpp-Paket b13547: `llama-b13547-bin-ubuntu-vulkan-x64.tar.gz`.
- SHA-256 des tatsächlich heruntergeladenen Archivs: `51ba3ee77cbdf977bb4a324a86338677bc3c2cf763b9e4ece8e36c541e62a818`.
- `libggml-vulkan.so` und CPU-Backends enthalten. Neue Engine vor dem Wechsel validiert; vorhandene verwaltete CPU-Engine als Backup erhalten. Externe Engine-Auswahl bleibt unverändert.
- Suchreihenfolge in `runtimepath.h` unverändert: `HIKMETGAH_LLAMA_SERVER`, mitgelieferte Engine, weitere vorhandene Pfade/PATH.
- Gemeinsame Prüfung von `llama-server --help` für MTP und RAM-Optionen, auch bei Modellen ohne MTP. `--parallel 1` und `--cache-ram 0` werden nur gesetzt, wenn unterstützt.
- Lokale Startdiagnose `llama-server.log` mit Dateirechten `0600`, bei jedem Start erneuert, maximal 4 MiB. Bei Startfehlern letzte acht Zeilen sowie „Log öffnen“. Nach Serverbereitschaft werden Ausgaben verworfen, um Chat-Inhalte nicht zu protokollieren. Kein `--verbose`.

## 4. Testergebnisse

| Prüfung | Ergebnis |
|---|---|
| macOS-Build und tiefe Signaturprüfung | Bestanden |
| Mac-Tiling, Sidebar, Modellverwaltung | Auf M4 geprüft |
| Hub-, Streaming-, RAM- und Architektur-Smoke-Tests | Bestanden |
| CPU-/GPU-Startargumente und Übersetzungen | Bestanden |
| Realer konkurrierender Testserver bleibt aktiv | Bestanden |
| GPU-Neustart nach Auflösung des Konflikts | Bestanden |
| Simulierter GPU-Startfehler, CPU-Rückfall und anschließender GPU-Neustart | Bestanden |
| Echter Metal-Test mit kleinem Referenzmodell | 6/6 Layer auf GPU, lokale Inferenz erfolgreich |
| Linux `bash install-linux.sh --test` | 22/22 (Debian 13, Qt 6.8.2, 11,94 s) |
| Tatsächlicher CPU→Vulkan-Wechsel und CPU-Backup | Bestanden |
| Logrechte, Fehlerausgabe, Argumentprüfung, Engine-Auswahl | Bestanden |
| Quellcode-Prüfsummen und `git diff --check` | Bestanden |

Die vorherigen 21/21 Linux-Regressionstests liefen auf dem eigenen Omarchy-ThinkPad (Qt 6.12.1). Die neuen 22/22 Tests liefen in einer isolierten Debian-13-Umgebung, da das ThinkPad offline war. Das ist kein Widerspruch.

**Noch offen:** frische Installation auf einem zweiten Omarchy-/Arch-Gerät und CachyOS. Kein großer Produktionsmodell-Benchmark im Rahmen dieses Updates. Ein kompletter neuer ComfyUI-Installationslauf und nicht betroffene Video-/Agent-Tests wurden nicht wiederholt.

## 5. Geänderte Dateien

### macOS-Modellstart
- `macos/HuggingFace.swift`, `macos/QwenLokal.swift`, `macos/L10n.swift`
- `macos/HubSmoke.swift`, `macos/HubEngineIntegrationSmoke.swift`, `macos/test-model-startup.sh`

### macOS-Oberfläche und Modellverwaltung
- `macos/Info.plist`, `macos/LlamaRuntime.swift`, `macos/ModelPanel.swift`, `macos/QwenLokal.swift`
- `macos/README.md`, `macos/README-MAC-INSTALL.md`

### Linux-Modellstart
- `linux/app/desktop.cpp`, `linux/app/desktop.h`, `linux/app/Main.qml`
- `linux/app/test_desktop.cpp`, `linux/app/test_runtime_fixture.cpp`, `linux/CMakeLists.txt`
- `linux/packaging/build-llama-runtime.sh`, `linux/packaging/test-llama-installer.sh`, `install-engines.sh`

### Dokumentation und Prüfungen
- `README.md`, `README.de.md`, `README-NATIVE.md`
- `SOURCE-SHA256SUMS`, `MAC-SOURCE-SHA256SUMS`
- [Mac-Testbericht](TESTSTATUS-1.3.11-mac.md)
- [Linux-Testbericht](TESTSTATUS-1.3.11-linux-startup.txt)

## 6. Lokaler Abschluss

Zum ursprünglichen Abschluss waren die Modellstart-Änderungen nur lokal gesichert. Nach anschließender ausdrücklicher Freigabe wurde der Quellcode für einen GitHub-Push vorbereitet; ein neues Binärrelease ist nicht vorgesehen. Die Mac-App ist lokal installiert. Auch der ThinkPad-Build samt Vulkan-Engine wurde nach erfolgreichem Test lokal installiert und gestartet. Persönliche Modelle, Chats und Einstellungen blieben unverändert; die vorherige App und System-Runtime bleiben als Rückfallmöglichkeit erhalten. Temporäre Testmodelle und Downloadarchive wurden entfernt.

## 7. Abschlussprüfung auf dem realen ThinkPad

- Omarchy, Intel Panther Lake, Kernel 7.3.10-6-omarchy: `bash install-linux.sh --test` in isoliertem XDG-Prefix, **22/22 bestanden** (18,55 s).
- Vulkan-Runtime b13547 offiziell heruntergeladen und SHA-256 geprüft; `--list-devices` meldet `Vulkan0: Intel(R) Graphics (PTL)`.
- Lokale Inferenz mit einem verifizierten temporären 1,2-MB-Referenzmodell und `-ngl 99`: **6/6 Layer tatsächlich auf die GPU ausgelagert**, Vulkan-Modell-/Compute-Buffer vorhanden, vier Tokens erfolgreich generiert. Kein Benchmark eines großen Modells.
- Geprüfter App-Build und Vulkan-Engine im normalen Benutzerprefix installiert und App gestartet. Vorherige Binärdatei gesichert, vorhandene System-Runtime unverändert.
- [ThinkPad-Testbericht](TESTSTATUS-1.3.11-thinkpad.md).

Zusatzprüfung mit dem vom Nutzer gestarteten LFM2.5-8B-A1B Q4: Die installierte App nutzte nachweislich `libggml-vulkan.so`. Rund 5,31 GiB GPU-zugeordneter Speicher; bei einer kurzen, nicht im Chat gespeicherten Inferenz stieg der Intel-Compute-Zähler um 4.335.522 Zyklen. Vier Tokens wurden generiert (2,5 Tok/s im sehr kurzen Test; kein belastbarer Benchmark).

## 8. Sichtbare CPU-/GPU-Anzeige

Unterhalb der Modellauswahl wird der tatsächliche Betriebsmodus angezeigt: CPU, GPU (z. B. Vulkan) oder noch nicht nachgewiesen. Die Linux-Anzeige wertet das Startlog und die GPU-zugeordneten Speicher-/Compute-Zähler des eigenen Modellserver-Prozesses aus. Externe Server und eine lediglich geladene Accelerator-Bibliothek werden nicht als nachgewiesene GPU-Nutzung angezeigt.

- Geänderte Dateien: `linux/app/executionmode.h`, `desktop.cpp`, `desktop.h`, `Main.qml`, `test_desktop.cpp`, Dokumentation und Prüfsummen.
- Neue Erkennungsregressionen (GPU-Log, DRM-Zähler, CPU und unbekannter Modus) bestanden; dieselben 22/22 CTest-Tests auf dem Omarchy-ThinkPad (18,14 s).
- Dieselbe Erkennungslogik am laufenden LFM-Modell geprüft: `gpu-vulkan`. Neue ausführbare Datei atomar installiert und vorherige gesichert; laufende LFM-Sitzung nicht unterbrochen. Anzeige gilt nach Neustart der App und Modellstart; eine Sichtprüfung nach diesem Neustart steht noch aus.

## 9. Sichtbare CPU/GPU-Anzeige auf macOS

- Im Mac-Chat steht direkt unter der Modellauswahl nun **GPU · Metal**, **CPU** oder „CPU/GPU · noch nicht nachgewiesen“. Reine Geräteerkennung reicht nicht aus. Externe Modellserver werden nicht als bestätigt angezeigt.
- Der eigene llama.cpp-Server liefert begrenzte Startdiagnosen in einem RAM-Puffer. Nur bei unterstützter Option wird die numerische Startdiagnose ausführlicher aktiviert; keine dauerhafte Logdatei und keine Unterhaltungsausgaben werden gespeichert. Nach Bereitschaft werden Daten verworfen.
- CPU-Rückfallwarnung und „Auf GPU neu starten“ bleiben erhalten. Die Anzeige wird beim Stoppen zurückgesetzt.
- Geänderte Dateien: `macos/Core.swift`, `HuggingFace.swift`, `QwenLokal.swift`, `L10n.swift`, `HubSmoke.swift`, `HubEngineIntegrationSmoke.swift`, Dokumentation und Prüfsummen.
- Optimierter Build und Signaturprüfung bestanden, vorhandene Hub-Smoke-Tests und neuer Metal-/CPU-Evidenztest bestanden. Echter Integrationstest: M4 6/6 Layer auf GPU sowie CPU-Rückfall/Neustart bestanden. Native App lokal installiert; mit dem zuvor verwendeten Modell wurde sichtbar **GPU · Metal** bestätigt. Temporäre Fixtures werden entfernt; die alte App bleibt als Rückfallkopie erhalten.

## 10. Mac-Modus direkt neben Modellname; Merge-Review

- Modusbadge immer direkt rechts neben der Modellauswahl: CPU, GPU · Metal, GPU oder Unbekannt. Auch bei deaktiviertem Modell sichtbar (Unbekannt), kein behaupteter GPU-Modus ohne Nachweis.
- Tatsächlich auf dem Mac mit eingebautem Qwen4 geprüft: vor Start **Unbekannt**, nach erfolgreichem Serverstart **GPU · Metal**. Optimierter Build, Signaturprüfung und vorhandene Hub-Smoke-Tests erfolgreich. Die vorherige App ist aufbewahrt.
- Änderungen sind lokal; laut letzter Vorgabe wird der Merge-Diff vor jedem Push zur Prüfung vorgelegt.

## 11. Linux: vollständige und teilweise Auslagerung unterscheiden

- Validierte Layerzahlen werden genau angezeigt: 6/6 → GPU · Vulkan · 6/6, 3/6 → GPU + CPU · 3/6, 0/6 → CPU. Nachgewiesene GPU-Aktivität ohne Layerzahl wird als GPU aktiv · Layer unbekannt angezeigt. Bei unklarer Backend-Zuordnung wird kein Backend geraten.
- Die letzte valide Layerzahl bleibt auch bei mehr als 8 KiB Startausgabe erhalten. Pro Serverstart wird der Nachweis zurückgesetzt. Chat-Ausgaben werden nicht gespeichert.
- Auf dem Omarchy-ThinkPad (Qt 6.12.1) bestanden die beiden neu gebauten gezielten CTest-Tests local_chat_integration und engine_acceleration_status (2/2, 5,29 s), einschließlich geteilter Logzeilen, ungültiger Zahlen, UI-Text und Startlog-Verdrängung. Die vollständige Suite und echte GPU-Inferenz wurden für diesen Folgepatch nicht erneut ausgeführt; die bisherigen 22/22 Tests und Vulkan-Inferenz beziehen sich auf den vorherigen Stand.

## 12. Korrekturen aus dem Merge-Review

- Linux fordert bei unterstützter Engine `--log-verbosity 4` an. Ohne diese Option gibt llama.cpp b13547 keine Layerzahl aus, die Anzeige blieb daher bei „Layer unbekannt“. Die Test-Engine bildet dieses Verhalten nun nach.
- Linux erkennt GPU-Speicher der Treiber i915 und xe (`system0`, `localN`, `vramN`). Unbekannte ggml-Backends gelten nicht mehr als CPU.
- Mac zeigt teilweise Auslagerung als GPU + CPU mit Layerzahl; ungültige Zahlen gelten nicht als Nachweis, lange Startausgaben verdrängen ihn nicht mehr.
- Installer-Sperre per `flock`: Ein hart beendeter Installer blockiert keinen neuen Versuch mehr.
- Ungültiger `HIKMETGAH_LLAMA_SERVER` wird gemeldet statt still ignoriert. Zeitlimit für `llama-server --help` 5 s; ein Fehlschlag steht im Startlog.
- Neue Mac-Texte auf Deutsch, Englisch und Türkisch. `MAC-SOURCE-SHA256SUMS` deckt alle Dateien unter `macos/` ab.
- `llama-server.log` endet bei „model loaded“, bevor der Server Anfragen annimmt. MoE-Experten oder andere Gewichte auf der CPU erscheinen auch bei voller Layerzahl als GPU + CPU.
- Welche Prüfungen echt auf dem Mac und welche nur mit Qt-/GNU-Ersatz liefen, steht in [TESTSTATUS-1.3.11-review-fixes.md](TESTSTATUS-1.3.11-review-fixes.md). **Noch offen:** Qt-Build, vollständige CTest-Suite und echte Vulkan-Auslagerung unter Linux.

## 13. Modellberatung vor dem Download

- Je Download eine Karte mit Einstufung, geschätzten Tok/s, Speicherbedarf inklusive Kontext, erwarteter Ausführung und echten Vergleichsmessungen. Suchtreffer zeigen eine Kurzform.
- Ein Schätzer für beide Plattformen: `shared/modeladvisor.h`. Methode, Grenzen und Quellen stehen in [docs/MODEL-ADVISOR.md](docs/MODEL-ADVISOR.md).
- Mac-Build signiert, Start und Karten in der App geprüft. „Gemessen“ verlangt gleichen Chip, gleiche Kernzahl und gleichen RAM. **Noch offen:** Qt-Build, CTest-Suite und Linux-Gerät, siehe [TESTSTATUS-model-advisor.md](TESTSTATUS-model-advisor.md).
