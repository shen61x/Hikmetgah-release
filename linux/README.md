# Hikmetgâh für Linux (x86-64 Preview)

Lokale KI mit Chat, Coding, Audio und Bild-Workflows direkt im Chat. Diese Vorabversion ist auf Debian 13 mit Qt 6.8 gebaut. Die macOS-Version ist eine separate native App.

## Installation: ein Befehl

Lade `Hikmetgah-Linux-x86_64.AppImage`, `Hikmetgah-Linux-x86_64.AppImage.sha256`, `install-linux.sh` und `hikmetgah.svg` in denselben Ordner. Öffne diesen Ordner im Terminal und führe einmal aus:

```bash
bash install-linux.sh
```

Hikmetgâh erscheint anschließend mit eigenem Icon im Anwendungsmenü. Kein sudo, kein Autostart und kein Terminal für die tägliche Nutzung. Der Installer verwendet das lokale Benutzerverzeichnis und prüft die Prüfsumme, wenn die mitgelieferte SHA-256-Datei vorhanden ist. Eine erneute Installation aktualisiert die App, ohne Chats, Einstellungen oder Modelle zu entfernen.

Deinstallation (Benutzerdaten bleiben erhalten):

```bash
bash install-linux.sh --uninstall
```

## Text und Bilder

- Chat und Coding unterstützen lokale GGUF-Modelle über llama.cpp. Die App startet bei Bedarf den mitgelieferten CPU-Server oder verbindet sich mit einer bereits laufenden lokalen Instanz. Ein fremder Server wird nicht beendet.
- Bilder werden im Chat erstellt und angezeigt; verfügbar sind Text zu Bild, Bearbeiten mit einer Referenz, zwei Referenzbilder, Stiltransfer sowie 4× Upscale für Fotos und Illustrationen. Ergebnisse enthalten Abmessungen, Laufzeit, Kopieren und Download.
- Audio bleibt erhalten. Die separaten Bild- und Video-Menüs und OpenClaw sind nicht verfügbar. Alte Nutzerdaten werden nicht gelöscht.
- Bildgenerierung benötigt eine separat installierte lokale ComfyUI-Umgebung. Das AppImage enthält weder PyTorch noch Modellgewichte. Die Einrichtung lädt ca. 5,29 GB FLUX.2-Klein-Modellgewichte plus Laufzeit herunter. Optionaler lokaler CPU-Betrieb (langsam):

```bash
bash setup-comfyui.sh --cpu
```

Für einen unterstützten Grafikprozessor wähle den passenden offiziellen PyTorch-Wheel-Index auf https://pytorch.org/get-started/locally/ und setze `TORCH_INDEX`, bevor du `bash setup-comfyui.sh --gpu` ausführst. Die Einrichtung verwendet keine Systempaketinstallation und überschreibt keine vorhandene ComfyUI-Umgebung. Der Bildserver arbeitet danach lokal auf Loopback. Internet wird zur Runtime-Einrichtung und Modelldownloads benötigt; die Modelle können danach offline verwendet werden. Die Modelldateien unterliegen den Lizenzbedingungen ihrer jeweiligen Anbieter.

## Prüfergebnisse und Einschränkungen

18/18 automatisierte Qt-Tests bestanden. Der neue AppImage-Start und der durch den Installer erstellte Launcher wurden in der Debian-13-Buildumgebung geprüft. Installieren, erneutes Installieren und Deinstallieren wurden mit isolierten Benutzerverzeichnissen geprüft. Die lokale ComfyUI-API wurde mit einer Testumgebung geprüft, einschließlich zwei Referenzbildern und persistenter Bilder. Der Besitzer meldet den erfolgreichen App-Start am ThinkPad T490 unter Omarchy. Ein echter FLUX-/Upscale-Lauf auf Linux, CachyOS und ältere Mint-/Ubuntu-Versionen sind noch nicht verifiziert. Wild-Africa-LoRA und der Mac-LLM-Promptplaner sind noch nicht vollständig portiert; die Linux-Variante verwendet eine explizite Workflow-Auswahl und automatische Erkennung von Bildanfragen. Keine vollständige Parität behauptet.

Quellcode liegt in `Hikmetgah-Quellcode.tar.gz`; das Archiv enthält auch die ursprüngliche Entwicklungsdokumentation. Prüfsummen: `SHA256SUMS`.
