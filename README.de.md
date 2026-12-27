# Hikmetgâh – lokale KI

Native KI-App für Apple Silicon und Linux x86-64. Chat, Coding, Audio und Bild-Workflows direkt im Chat. Modellinferenz läuft lokal; Internet nur für die Modellsuche und optionale erstmalige Einrichtung/Downloads.

**Vor dem Download wissen, ob ein Modell passt (Quellstand):** Die Modellübersicht schätzt je Variante Tempo, Speicherbedarf und Ausführung auf CPU/GPU und nennt echte Vergleichsmessungen mit Quelle. [Methode, Grenzen und Quellen](docs/MODEL-ADVISOR.md) · [Teststatus](TESTSTATUS-model-advisor.md)

**Neue Linux-Funktion:** Oben im Chat unter **Bildmodelle** lässt sich
FLUX.2 Klein 4B Q4 direkt einrichten (5,29 GB Modelle plus Python/Engine).
Unter **Modellspeicher** lassen sich die Zielordner für Sprach- und Audio-
Modelle frei wählen. Den Bildmodellordner wählst du im Bildmodell-Dialog.
Vorhandene Dateien werden nicht automatisch verschoben oder gelöscht.


**Historischer Snapshot (älter, zuvor geprüft):** [1.3.11 Preview auf `e5c36ba`](https://github.com/shen61x/Hikmetgah-release/tree/e5c36ba9cc78ddc1625790361fa19d71d48f8815) mit Vulkan, Metal und CPU/GPU-Anzeige. Das festgelegte ZIP unter „Linux installieren“ ist dieser ältere Stand ohne die später zusammengeführten Änderungen; es gibt kein neues Binärrelease.

**Aktuell zusammengeführte Quelle (neuester Stand):** [main-ZIP](https://github.com/shen61x/Hikmetgah-release/archive/refs/heads/main.zip). Linux zeigt vollständige oder teilweise GPU-Auslagerung mit exakten Layerzahlen (6/6, 3/6 oder CPU bei 0/6); bei nachgewiesener GPU-Aktivität ohne Layerzahl wird diese als unbekannt angezeigt. Der Mac zeigt CPU, GPU · Metal, bei teilweiser Auslagerung GPU + CPU mit Layerzahl, oder Unbekannt direkt neben dem Modellnamen, auch beim eingebauten Qwen4. Für den Folgepatch bestanden 2/2 gezielte Linux-Tests; die vollständige Linux-Suite wurde nicht erneut ausgeführt. Die Mac-Anzeige wurde auf dem M4 geprüft. [Linux-Folgeprüfung](TESTSTATUS-1.3.11-thinkpad.md) · [Mac-Tests](TESTSTATUS-1.3.11-mac.md).

## Linux installieren

Entweder die [aktuell zusammengeführte Quelle (main-ZIP)](https://github.com/shen61x/Hikmetgah-release/archive/refs/heads/main.zip) oder den älteren [historischen Snapshot `e5c36ba` (festgelegtes ZIP)](https://github.com/shen61x/Hikmetgah-release/archive/e5c36ba9cc78ddc1625790361fa19d71d48f8815.zip) herunterladen und entpacken. Falls die benötigten Systempakete installiert sind, einmal im entpackten Ordner ausführen:

```bash
bash install-linux.sh
```

Die App erscheint danach im Anwendungsmenü. Fehlende Abhängigkeiten erklärt der Installer (`bash install-linux.sh --deps`). Kein automatisches sudo oder Installieren von Systempaketen, keine ungewollten Downloads. [Ausführliche Anleitung](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/README-NATIVE.md) inklusive optionaler lokaler Modell-Engines und ComfyUI.

## macOS installieren

[Bisheriges Mac-1.3.9-ZIP](https://github.com/shen61x/Hikmetgah-release/releases/tag/v1.3.9-preview) entpacken und Hikmetgâh.app nach Programme ziehen. Apple Silicon; ad hoc signierte, noch nicht notarisierte Vorschau. Die optionalen Setup-Skripte beziehen FLUX/ComfyUI und Real-ESRGAN direkt von den jeweiligen Anbietern. [Anleitung](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/macos/README-MAC-INSTALL.md). Neuer 1.3.11-Quellcode liegt hier vor; er lässt sich mit `macos/build.sh` und einer geprüften vorhandenen App bauen. Es wurde kein neues Mac-Binärrelease erstellt.

## macOS 1.3.11 Quellcode-Vorschau / Linux 1.3.11 Quellcode-Vorschau

Mac auf dem M4 gestartet und externer Upscale getestet. Linux-Nativinstaller und 19/19 Tests auf Debian 13 mit Qt 6.8.2 bestanden. Später wurden der native Installer 1.3.11 und 21/21 CTest-Regressionstests auf dem eigenen Omarchy-ThinkPad (Qt 6.12.1) geprüft. Eine frische Installation auf einem zweiten Arch-Gerät und CachyOS ist noch nicht bestätigt. Die lokalen Modellstart-Änderungen bestanden anschließend 22/22 CTest-Tests mit `bash install-linux.sh --test` unter Debian 13/Qt 6.8.2. Dieselben 22/22 Tests bestanden auch direkt auf dem Omarchy-ThinkPad. Vulkan wurde mit echter Intel-GPU-Inferenz (6/6 Layer) bestätigt; auf dem M4 wurde echte Metal-Inferenz (6/6 Layer) sowie der CPU-/GPU-Neustart geprüft. [ThinkPad-Testbericht](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-thinkpad.md) · [Mac-Testbericht](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-mac.md). Größere Modellbenchmarks und andere GPUs bleiben offen. Der Besitzer meldet außerdem einen erfolgreichen Start des früheren privaten AppImage auf einem T490 mit Omarchy. Es gibt keine öffentliche AppImage-Datei dieser Version. Alle Bildfunktionen bleiben lokal, teilweise bestehen Mac-/Linux-Unterschiede. Keine Modellgewichte in den Veröffentlichungspaketen.

Eigener Quellcode: [MIT-Lizenz](LICENSE). Fremde Bibliotheken und Modelle behalten ihre jeweiligen Lizenzen. [Drittanbieterhinweise](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/THIRD_PARTY.md) und [Linux-Abhängigkeiten](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/THIRD-PARTY-NOTICES.md).

## Linux 1.3.11 Preview

Tiling-Layout, kompakte ausklappbare Sidebar, automatische llama.cpp-Erkennung und optionaler CPU-Engine-Installer im Modellmenü. Modelle und Chats bleiben erhalten. [Testbericht](https://github.com/shen61x/Hikmetgah-release/blob/e5c36ba9cc78ddc1625790361fa19d71d48f8815/TESTSTATUS-1.3.11-linux.md).

Optional: Hikmetgâh zuerst schließen, dann `bash install-engines.sh llama-vulkan` für das offizielle, SHA-256-geprüfte Vulkan-Paket ausführen. Dafür ist ein kompatibler Vulkan-Treiber nötig. Die vorhandene verwaltete CPU-Engine bleibt als Backup erhalten; die Vulkan-Engine enthält ebenfalls CPU-Backends. `bash install-engines.sh llama` bleibt die CPU-Variante. Unterstützte RAM-Optionen werden beim Modellstart automatisch erkannt. Bei Startfehlern zeigt **Log öffnen** die private Startdiagnose; Chat-Ausgaben werden nicht gespeichert.

Die CPU-/GPU-Anzeige direkt unter der Modellauswahl zeigt beobachtete Prozessdaten an, etwa **GPU · Vulkan**. Eine lediglich erkannte Engine gilt nicht als Nachweis; bei unklarer oder externer Laufzeit wird dies ausdrücklich angezeigt.

## Aktualisierungen

Ab 1.3.12 prüft die App beim Start optional auf GitHub-Updates (standardmäßig aktiviert). Die Installation erfolgt erst nach Bestätigung. Linux-Nativupdates benötigen die bestehenden Build-Abhängigkeiten und Python 3; die geprüften Quellen werden vor dem Austausch lokal gebaut. Der macOS-Updater ist im Quellcode enthalten; Build- und Installationstests am Mac stehen noch aus. Modelle, Chats und Einstellungen bleiben erhalten.
