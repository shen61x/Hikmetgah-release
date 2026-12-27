# Hikmetgâh – lokale KI

Native KI-App für Apple Silicon und Linux x86-64. Chat, Coding, Audio und Bild-Workflows direkt im Chat. Modellinferenz läuft lokal; Internet nur für die Modellsuche und optionale erstmalige Einrichtung/Downloads.

**Neue Linux-Funktion:** Oben im Chat unter **Bildmodelle** lässt sich
FLUX.2 Klein 4B Q4 direkt einrichten (5,29 GB Modelle plus Python/Engine).
Unter **Modellspeicher** lassen sich die Zielordner für Sprach- und Audio-
Modelle frei wählen. Den Bildmodellordner wählst du im Bildmodell-Dialog.
Vorhandene Dateien werden nicht automatisch verschoben oder gelöscht.


**Aktueller getesteter Quellcode:** [1.3.11 Preview](https://github.com/shen61x/Hikmetgah-release/tree/e5c36ba9cc78ddc1625790361fa19d71d48f8815) mit Vulkan, Metal und CPU/GPU-Anzeige. Das ZIP unten ist auf den geprüften Commit festgelegt; es gibt kein neues Binärrelease.

## Linux installieren

Das [Linux 1.3.11 Preview herunterladen](https://github.com/shen61x/Hikmetgah-release/archive/e5c36ba9cc78ddc1625790361fa19d71d48f8815.zip) entpacken. Falls die benötigten Systempakete installiert sind, einmal im entpackten Ordner ausführen:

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
