# Lokale FLUX-Workflows für Hikmetgâh 1.3.1

Native Presets verwenden FLUX.2 Klein 4B Q4_K_M und Qwen3 4B Q4_K_M mit offizieller FLUX2-VAE. Die API-JSON-Dateien sind zusätzlich als eigene Workflows importierbar. Prompt-Node ist 4, beim Bildbearbeitungs-Workflow LoadImage-Node ist 14 (Referenzbild in Hikmetgâh wählen). Es sind keine Cloud-Nodes erforderlich. Die einzige zugelassene zusätzliche Erweiterung ist ComfyUI-GGUF (city96, Commit 6ea2651e7df66d7585f6ffee804b20e92fb38b8a).

Quellen: https://github.com/city96/ComfyUI-GGUF und https://github.com/Comfy-Org/workflow_templates/blob/main/templates/image_flux2_klein_text_to_image.json; Bildbearbeitung https://github.com/Comfy-Org/workflow_templates/blob/main/templates/image_flux2_klein_image_edit_4b_distilled.json. Angepasst an GGUF, 512 Pixel und 4 destillierte Schritte. Weitere Vorlagen im lokalen Node-Editor unter Templates; nicht alle sind auf 16 GB lauffähig.

Modelldateien: https://huggingface.co/unsloth/FLUX.2-klein-4B-GGUF, https://huggingface.co/unsloth/Qwen3-4B-GGUF, https://huggingface.co/Comfy-Org/Flux-2-Klein-4B. Keine Modelldateien im Workflow-Verzeichnis dupliziert.

## Multi-Reference / Object Swap (1.3.4)
Im eingebauten Modus `ComfyUI → FLUX.2 Klein – Multi-Reference / Object Swap` werden zwei Bilder getrennt ausgewählt. Bild 1 ist die Szene und bestimmt das Seitenverhältnis. Bild 2 liefert das neue Objekt, die Person oder den Stil. 512 als erste Auflösung wählen (16 GB RAM). Prompt: `Replace the chair in image 1 with the chair from image 2. Keep the rest of the room unchanged.`

Für den Node-Editor ist auch `FLUX2-Klein-Q4-Multi-Reference.api.json` vorhanden. Die beiden LoadImage-Nodes 14/21 brauchen eigene lokale Eingabedateien, der native Mehrbildmodus übernimmt diese Auswahl automatisch. Die API-Datei ist keine zusätzliche Modell-Datei. Der offizielle Referenzaufbau ist unter https://docs.comfy.org/tutorials/flux/flux-2-klein dokumentiert; die GGUF-Loader und die Auflösung sind an das MacBook angepasst.

## Style Transfer (1.3.5)
ComfyUI → FLUX.2 Klein – Style Transfer. Ausgangsbild auswählen, Stil angeben (Ölgemälde, Aquarell, Bleistift, Anime, Comic, Ausmalbild, eigener Stil oder Stilbild), Auflösung wählen und ausführen. Für Stil aus Bild 2 zusätzlich ein Stilbild wählen. Mit 16 GB zunächst 512 wählen. Das Modell versucht Motiv und Komposition zu bewahren, kann aber Details ändern. Export erzeugt eine neue Datei.

## Attribution

Adapted workflow examples: [Comfy Org workflow templates](https://github.com/Comfy-Org/workflow_templates), MIT License, copyright (c) 2023-present Comfy Org. See the accompanying [upstream license](LICENSE-ComfyOrg).
