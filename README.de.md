# Hikmetgâh – lokale KI

Hikmetgâh ist eine native App für Apple Silicon und Linux x86-64. Chat, Coding, Audio und Bild-Workflows laufen lokal; Internet wird für Modellsuche, Downloads und die erstmalige Einrichtung benötigt. Die Modellgewichte sind nicht Teil dieses Quellcode-Repositories.

## Linux: Installation mit einem Befehl

Entpacke das Linux-Release-Paket, öffne dessen Ordner im Terminal und führe aus:

```bash
bash install-linux.sh
```

Die App erscheint mit eigenem Icon im Anwendungsmenü. Kein sudo, kein Autostart, kein Terminal bei der normalen Nutzung. Eine erneute Installation aktualisiert die App. Benutzerdaten bleiben bei der Deinstallation mit `bash install-linux.sh --uninstall` erhalten. Details und optionale lokale ComfyUI-Einrichtung: [Linux-Anleitung](linux/README.md).

## macOS

Das geprüfte Apple-Silicon-Paket entpacken und `Hikmetgâh.app` nach Programme verschieben. Der aktuelle Entwicklungs-Build ist ad hoc signiert und noch nicht notarisiert. [Entwicklungs- und Laufzeithinweise](macos/README.md).

## Entwicklungsstand

Mac 1.3.8 ist auf dem M4 gestartet und geprüft, OpenClaw ist entfernt. Linux-Preview: AppImage, Installer und 18 automatisierte Tests in Debian 13 bestanden. Die neue Linux-App bietet Bild-Workflows direkt im Chat, mit Referenzen, Stiltransfer, Kopieren, Speichern und Upscale. Die tatsächliche GPU-Inferenz sowie der Omarchy-Praxistest stehen aus. Mac-Promptplanung und Wild-Africa-LoRA fehlen teilweise auf Linux. Für Bildgenerierung ist die separate lokale ComfyUI-Einrichtung erforderlich.

Der eigene Hikmetgâh-Quellcode steht unter der [MIT-Lizenz](LICENSE). Drittanbieterkomponenten, Bilder und Modellgewichte behalten ihre jeweiligen Lizenzbedingungen. Die erste öffentliche Veröffentlichung folgt erst nach Endabnahme sowie Prüfung der Drittanbieterhinweise und der Git-Historie. Die persönlichen Daten und Modelle der Entwickler werden nicht veröffentlicht.
