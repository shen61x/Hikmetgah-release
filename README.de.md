# Hikmetgâh – lokale KI

Native KI-App für Apple Silicon und Linux x86-64. Chat, Coding, Audio und Bild-Workflows direkt im Chat. Modellinferenz läuft lokal; Internet nur für die Modellsuche und optionale erstmalige Einrichtung/Downloads.

**Neue Linux-Funktion:** Oben im Chat unter **Bildmodelle** lässt sich
FLUX.2 Klein 4B Q4 direkt einrichten (5,29 GB Modelle plus Python/Engine).
Unter **Modellspeicher** lassen sich die Zielordner für Sprach- und Audio-
Modelle frei wählen. Den Bildmodellordner wählst du im Bildmodell-Dialog.
Vorhandene Dateien werden nicht automatisch verschoben oder gelöscht.

## Linux installieren

Das [Linux 1.3.11 Preview herunterladen](https://github.com/shen61x/Hikmetgah-release/archive/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770.zip) entpacken. Falls die benötigten Systempakete installiert sind, einmal im entpackten Ordner ausführen:

```bash
bash install-linux.sh
```

Die App erscheint danach im Anwendungsmenü. Fehlende Abhängigkeiten erklärt der Installer (`bash install-linux.sh --deps`). Kein automatisches sudo oder Installieren von Systempaketen, keine ungewollten Downloads. [Ausführliche Anleitung](README-NATIVE.md) inklusive optionaler lokaler Modell-Engines und ComfyUI.

## macOS installieren

[Mac-ZIP](https://github.com/shen61x/Hikmetgah-release/releases/tag/v1.3.9-preview) entpacken und Hikmetgâh.app nach Programme ziehen. Apple Silicon; ad hoc signierte, noch nicht notarisierte Vorschau. Die optionalen Setup-Skripte beziehen FLUX/ComfyUI und Real-ESRGAN direkt von den jeweiligen Anbietern. [Anleitung](macos/README-MAC-INSTALL.md).

## macOS 1.3.9 Preview / Linux 1.3.11 Preview

Mac auf dem M4 gestartet und externer Upscale getestet. Linux-Nativinstaller und 19/19 Tests auf Debian 13 mit Qt 6.8.2 bestanden. Der Besitzer meldet einen erfolgreichen Start des früheren privaten AppImage auf einem T490 mit Omarchy; der neue Native-Installer und echte GPU-Inferenz auf Omarchy/CachyOS müssen noch getestet werden. Es gibt keine öffentliche AppImage-Datei dieser Version. Alle Bildfunktionen bleiben lokal, teilweise bestehen Mac-/Linux-Unterschiede. Keine Modellgewichte in den Veröffentlichungspaketen.

Eigener Quellcode: [MIT-Lizenz](LICENSE). Fremde Bibliotheken und Modelle behalten ihre jeweiligen Lizenzen. [Drittanbieterhinweise](THIRD_PARTY.md) und [Linux-Abhängigkeiten](THIRD-PARTY-NOTICES.md).

**Linux 1.3.11 Preview (27.12.2026):** [Geprüftes Quellcode-ZIP herunterladen](https://github.com/shen61x/Hikmetgah-release/archive/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770.zip) · [Testbericht und Quellcode](https://github.com/shen61x/Hikmetgah-release/tree/d0359d2f50262f63e75bf7aac5fa3a5adbdc3770). Responsive Tiling-Ansicht, ausklappbare Sidebar, automatische llama.cpp-Erkennung und optionale Engine-Installation. 21/21 Tests auf Omarchy bestanden; Modelle und Chats bleiben erhalten.
