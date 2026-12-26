import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import QtMultimedia

Rectangle {
    id: pane
    required property var engine
    required property var wanEngine
    required property var wanBundle
    property bool canGenerate: true
    property string importSlot: "model"
    required property string language
    required property color fg
    required property color subdued
    required property color accent
    required property color panel
    required property color edge
    property real startMs: 0
    property real endMs: 0
    property bool previewFailed: false
    readonly property real previewPosition: player.position
    readonly property bool previewPlaying: player.playbackState===MediaPlayer.PlayingState
    function previewSmokePlay() { player.audioOutput.muted=true; player.play() }
    function previewSmokePause() { player.pause() }
    function previewSmokeSeek(ms) { player.position=ms }
    color: panel; radius: 12; border.color: edge
    function loc(de,en,tr) { return language==="tr"?tr:language==="en"?en:de }
    function stamp(ms) {
        const s=Math.floor(Math.max(0,ms)/1000)
        return Math.floor(s/60)+":"+String(s%60).padStart(2,"0")+"."+String(Math.floor(ms%1000/100))
    }
    onVisibleChanged: if (!visible) player.pause()
    Connections {
        target: wanEngine
        function onCompleted(url) { player.stop(); engine.select(url) }
    }
    FileDialog {
        id: wanWeightFile
        nameFilters: ["Model weights (*.gguf *.safetensors)"]
        onAccepted: wanBundle.importPart(pane.importSlot,selectedFile)
    }
    FileDialog {
        id: wanReferenceFile
        nameFilters:["Images (*.png *.jpg *.jpeg *.webp)"]
        onAccepted: wanEngine.selectReference(selectedFile)
    }
    Dialog {
        id: wanDelete
        title: pane.loc("Wan-Modell löschen?","Delete Wan model?","Wan modeli silinsin mi?")
        standardButtons: Dialog.Yes|Dialog.No
        onAccepted: wanBundle.remove()
    }
    Connections {
        target: engine
        function onChanged() {
            if (player.source.toString()!==engine.source.toString()) {
                player.stop(); pane.previewFailed=false
                player.source=engine.source; pane.startMs=0; pane.endMs=engine.duration
            }
        }
    }
    MediaPlayer {
        id: player
        videoOutput: preview
        audioOutput: AudioOutput { volume: 0.7 }
        onErrorOccurred: pane.previewFailed=true
    }
    FileDialog {
        id: pick
        nameFilters: ["Video (*.mp4 *.mov *.m4v)"]
        onAccepted: { player.stop(); engine.select(selectedFile) }
    }
    FileDialog {
        id: save
        fileMode: FileDialog.SaveFile
        defaultSuffix:"mp4"
        nameFilters:["MP4 (*.mp4)"]
        onAccepted: { player.pause(); engine.exportClip(Math.round(pane.startMs),Math.round(pane.endMs),selectedFile) }
    }
    FileDialog {
        id: saveGif
        fileMode: FileDialog.SaveFile
        defaultSuffix:"gif"
        nameFilters:["GIF (*.gif)"]
        onAccepted: { player.pause(); engine.exportGif(Math.round(pane.startMs),Math.round(pane.endMs),selectedFile) }
    }
    ScrollView {
        anchors.fill: parent; anchors.margins:12; clip:true; contentWidth:availableWidth
        ColumnLayout {
            width: parent.width; spacing: 9
            Label { text:pane.loc("KI-Video (lokal)","AI video (local)","YZ video (yerel)");color:pane.fg;font.pixelSize:24;font.bold:true }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued
                text:pane.loc("Wan2.2 TI2V 5B Q4 · 8,18 GB · Vulkan erforderlich. Technischer Test ist keine Qualitätsvorschau; größere Clips können sehr langsam sein.","Wan2.2 TI2V 5B Q4 · 8.18 GB · requires Vulkan. Technical test is not a quality preview; larger clips may be very slow.","Wan2.2 TI2V 5B Q4 · 8,18 GB · Vulkan gerekli. Teknik test kalite örneği değildir; büyük klipler çok yavaş olabilir.") }
            RowLayout {
                Layout.fillWidth:true; enabled:!wanEngine.running&&!engine.busy
                Button { text:pane.loc("Vulkan prüfen","Check Vulkan","Vulkan kontrolü");enabled:!wanBundle.running;onClicked:wanEngine.checkDevice() }
                Button { objectName:"wanModelReady";text:wanBundle.installed?pane.loc("Modell vorhanden","Model ready","Model hazır"):pane.loc("8,18 GB laden","Download 8.18 GB","8,18 GB indir");enabled:!wanBundle.running&&!wanBundle.installed;onClicked:wanBundle.install() }
                Button { text:pane.loc("Importieren","Import","İçe aktar");enabled:!wanBundle.running;onClicked:wanImportMenu.open()
                    Menu { id:wanImportMenu
                        MenuItem { text:"Wan2.2 Q4_K_S";onTriggered:{pane.importSlot="model";wanWeightFile.open()} }
                        MenuItem { text:"UMT5 Q4_K_M";onTriggered:{pane.importSlot="encoder";wanWeightFile.open()} }
                        MenuItem { text:"Wan 2.2 VAE";onTriggered:{pane.importSlot="vae";wanWeightFile.open()} }
                    }
                }
                Button { text:pane.loc("Löschen","Delete","Sil");enabled:!wanBundle.running;onClicked:wanDelete.open() }
                Button { text:pane.loc("Abbrechen","Cancel","İptal");visible:wanBundle.running;onClicked:wanBundle.cancel() }
            }
            ProgressBar { Layout.fillWidth:true;visible:wanBundle.running;from:0;to:Math.max(1,wanBundle.state==="importing"?wanBundle.remaining+wanBundle.transferred:wanBundle.total);value:wanBundle.state==="importing"?wanBundle.transferred:wanBundle.received }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued
                text:wanBundle.running?(wanBundle.transferred/1e9).toFixed(2)+" GB · "+(wanBundle.remaining/1e9).toFixed(2)+" GB "+pane.loc("verbleibend","remaining","kalan")
                    :wanBundle.state==="error"||wanBundle.state==="disk"?pane.loc("Modell nicht geprüft / Speicher oder Download prüfen.","Model not verified / check storage or download.","Model doğrulanmadı / depolama veya indirmeyi kontrol et.")
                    :wanBundle.installed?pane.loc("Alle drei Dateien geprüft.","All three files verified.","Üç dosya doğrulandı."):""
            }
            TextArea { id:wanPrompt;Layout.fillWidth:true;Layout.preferredHeight:72;wrapMode:TextEdit.Wrap;enabled:!wanEngine.running
                placeholderText:pane.loc("Beschreibe dein Video …","Describe your video …","Videonu tarif et …") }
            RowLayout {
                Layout.fillWidth:true;enabled:!wanEngine.running
                Button { text:pane.loc("Startbild (optional)","Start image (optional)","Başlangıç görseli (isteğe bağlı)");onClicked:wanReferenceFile.open() }
                Button { text:pane.loc("Entfernen","Remove","Kaldır");visible:wanEngine.reference.toString()!=="";onClicked:wanEngine.clearReference() }
                Image { Layout.preferredWidth:100;Layout.preferredHeight:64;source:wanEngine.reference;fillMode:Image.PreserveAspectFit;visible:wanEngine.reference.toString()!=="" }
            }
            RowLayout {
                Layout.fillWidth:true
                ComboBox { id:wanPreset;Layout.fillWidth:true;enabled:!wanEngine.running
                    model:[pane.loc("Technischer Test · 128×64 · 5 Frames / 1 Schritt","Technical test · 128×64 · 5 frames / 1 step","Teknik test · 128×64 · 5 kare / 1 adım"),
                        pane.loc("Kurz · 256×128 · 9 Frames / 8 Schritte","Short · 256×128 · 9 frames / 8 steps","Kısa · 256×128 · 9 kare / 8 adım"),
                        pane.loc("Detail · 320×192 · 17 Frames / 16 Schritte","Detail · 320×192 · 17 frames / 16 steps","Detay · 320×192 · 17 kare / 16 adım")] }
                Button { text:wanEngine.running?pane.loc("Abbrechen","Cancel","İptal"):pane.loc("Video erzeugen","Generate video","Video üret")
                    enabled:wanEngine.running||(!wanBundle.running&&wanBundle.installed&&pane.canGenerate&&!engine.busy&&wanPrompt.text.trim().length>0)
                    onClicked:{if(wanEngine.running)wanEngine.cancel();else{player.pause();wanBundle.apply();wanEngine.generate(wanPrompt.text,wanPreset.currentIndex)}} }
            }
            Label { Layout.fillWidth:true;color:pane.subdued;wrapMode:Text.Wrap;visible:!pane.canGenerate
                text:pane.loc("Beende zuerst aktive Bild-, Audio- oder Chat-Modelle.","Stop active image, audio or chat models first.","Önce etkin görsel, ses veya sohbet modellerini durdur.") }
            ProgressBar { Layout.fillWidth:true;visible:wanEngine.running;from:0;to:Math.max(1,wanEngine.totalSteps);value:wanEngine.step;indeterminate:wanEngine.status!=="generating"||wanEngine.step===0 }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued
                text:wanEngine.running?(wanEngine.status==="verifying"?pane.loc("Prüfsummen prüfen","Checking checksums","Doğrulama"):wanEngine.status==="probing"?pane.loc("Vulkan prüfen","Checking Vulkan","Vulkan kontrolü"):wanEngine.status==="encoding"?pane.loc("MP4 erstellen","Encoding MP4","MP4 hazırlanıyor"):pane.loc("Generierung","Generating","Üretim")+" "+wanEngine.step+"/"+wanEngine.totalSteps)+" · "+Math.floor(wanEngine.seconds)+" s"
                    :wanEngine.status==="done"?pane.loc("Video erzeugt; im Editor geöffnet.","Video generated; opened in editor.","Video üretildi; düzenleyicide açıldı.")
                    :wanEngine.status==="weights"?pane.loc("Prüfsumme falsch oder Datei fehlt.","Checksum mismatch or missing file.","Doğrulama hatası veya eksik dosya.")
                    :wanEngine.status==="device"||wanEngine.status==="runtime"?pane.loc("Vulkan-Runtime oder kompatible GPU/FFmpeg nicht verfügbar.","Vulkan runtime or compatible GPU/FFmpeg unavailable.","Vulkan çalışma zamanı veya uyumlu GPU/FFmpeg yok.")
                    :wanEngine.status==="cancelled"?pane.loc("Abgebrochen.","Cancelled.","İptal edildi.")
                    :["error","frames","referenceError"].includes(wanEngine.status)?pane.loc("Generierung fehlgeschlagen; kein Platzhaltervideo erstellt.","Generation failed; no placeholder video created.","Üretim başarısız; sahte video oluşturulmadı."):"" }
            Label { visible:wanEngine.device.length>0;text:wanEngine.device+" · Vulkan";color:pane.subdued }
            Rectangle { Layout.fillWidth:true;Layout.preferredHeight:1;color:pane.edge }
            Label { text:pane.loc("Video schneiden","Trim video","Video kes"); color:pane.fg;font.pixelSize:24;font.bold:true }
            RowLayout {
                Layout.fillWidth:true
                Button { text:pane.loc("Video öffnen","Open video","Video aç");enabled:!wanEngine.running&&!engine.busy&&engine.toolsAvailable;onClicked:pick.open() }
                Button { text:pane.loc("Entfernen","Remove","Kaldır");enabled:!wanEngine.running&&!engine.busy&&engine.source.toString()!=="";onClicked:{player.stop();engine.clear()} }
                Label { Layout.fillWidth:true; elide:Text.ElideMiddle;color:pane.subdued;text:engine.name||"MP4 · MOV · M4V" }
            }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued;visible:!engine.toolsAvailable
                text:pane.loc("FFmpeg und ffprobe fehlen. Installiere sie über dein System.","FFmpeg and ffprobe are missing. Install them through your system.","FFmpeg ve ffprobe eksik. Sisteminden yükle.") }
            Rectangle {
                Layout.fillWidth:true;Layout.preferredHeight:Math.max(180,Math.min(350,pane.height*.37));color:"#10141b";radius:8
                VideoOutput { id:preview;anchors.fill:parent;fillMode:VideoOutput.PreserveAspectFit }
                Label { anchors.centerIn:parent;visible:player.source.toString()===""||pane.previewFailed;color:pane.fg
                    text:pane.previewFailed?pane.loc("Vorschau nicht unterstützt","Preview unsupported","Önizleme desteklenmiyor"):pane.loc("Lokales Video auswählen","Choose a local video","Yerel video seç") }
            }
            RowLayout {
                Layout.fillWidth:true
                Button { text:player.playbackState===MediaPlayer.PlayingState?"Ⅱ":"▶";enabled:!wanEngine.running&&engine.duration>0&&!pane.previewFailed&&!engine.busy
                    onClicked:player.playbackState===MediaPlayer.PlayingState?player.pause():player.play() }
                Slider { id:scrub;Layout.fillWidth:true;from:0;to:Math.max(1,engine.duration);value:player.position;enabled:!wanEngine.running&&engine.duration>0&&!pane.previewFailed&&!engine.busy
                    onMoved:player.position=Math.round(value) }
                Label { color:pane.subdued;text:pane.stamp(player.position)+" / "+pane.stamp(engine.duration) }
            }
            Label { Layout.fillWidth:true;color:pane.subdued;wrapMode:Text.Wrap
                text:pane.loc("Start und Ende wählen; die Originaldatei bleibt unverändert.","Choose start and end; the original file stays unchanged.","Başlangıç ve bitişi seç; orijinal dosya değişmez.") }
            RowLayout {
                Layout.fillWidth:true
                Label { text:pane.loc("Start","Start","Başlangıç");color:pane.fg;Layout.preferredWidth:60 }
                Slider { Layout.fillWidth:true;from:0;to:Math.max(1,pane.endMs-100);value:pane.startMs;enabled:!wanEngine.running&&engine.duration>0&&!engine.busy;onMoved:pane.startMs=Math.round(value);stepSize:100 }
                Label { color:pane.fg;text:pane.stamp(pane.startMs) }
                Button { text:pane.loc("Abspielkopf","Playhead","Oynatma");enabled:!wanEngine.running&&!engine.busy&&engine.duration>0&&!pane.previewFailed;onClicked:pane.startMs=Math.min(pane.endMs-100,Math.max(0,player.position)) }
            }
            RowLayout {
                Layout.fillWidth:true
                Label { text:pane.loc("Ende","End","Bitiş");color:pane.fg;Layout.preferredWidth:60 }
                Slider { Layout.fillWidth:true;from:Math.min(engine.duration,pane.startMs+100);to:Math.max(1,engine.duration);value:pane.endMs;enabled:!wanEngine.running&&engine.duration>0&&!engine.busy;onMoved:pane.endMs=Math.round(value);stepSize:100 }
                Label { color:pane.fg;text:pane.stamp(pane.endMs) }
                Button { text:pane.loc("Abspielkopf","Playhead","Oynatma");enabled:!wanEngine.running&&!engine.busy&&engine.duration>0&&!pane.previewFailed;onClicked:pane.endMs=Math.min(engine.duration,Math.max(pane.startMs+100,player.position)) }
            }
            RowLayout {
                Layout.fillWidth:true
                Label { color:pane.accent;text:pane.loc("Clipdauer","Clip duration","Klip süresi")+" · "+pane.stamp(pane.endMs-pane.startMs) }
                Item { Layout.fillWidth:true }
                Button { text:pane.loc("MP4 exportieren","Export MP4","MP4 dışa aktar");enabled:!wanEngine.running&&engine.duration>0&&pane.endMs-pane.startMs>=100&&!engine.busy;onClicked:save.open() }
                Button { text:pane.loc("GIF exportieren","Export GIF","GIF dışa aktar");enabled:!wanEngine.running&&engine.duration>0&&pane.endMs-pane.startMs>=100&&pane.endMs-pane.startMs<=10000&&!engine.busy;onClicked:saveGif.open() }
                Button { text:pane.loc("Abbrechen","Cancel","İptal");visible:engine.busy;onClicked:engine.cancel() }
            }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued
                text:pane.loc("GIF: max. 10 Sekunden, 480 px, 10 Bilder/s, Endlosschleife ohne Ton.","GIF: max 10 seconds, 480 px, 10 fps, continuous loop without audio.","GIF: en fazla 10 saniye, 480 px, 10 kare/sn, sessiz döngü.") }
            ProgressBar { Layout.fillWidth:true;visible:engine.busy;indeterminate:engine.status==="probing";from:0;to:1;value:engine.progress }
            Label { Layout.fillWidth:true;wrapMode:Text.Wrap;color:pane.subdued
                text:engine.status==="saved"?pane.loc("Datei gespeichert.","File saved.","Dosya kaydedildi.")
                    : engine.status==="cancelled"?pane.loc("Abgebrochen.","Cancelled.","İptal edildi.")
                    : engine.status==="invalid"?pane.loc("Ungültiges Video oder Zeitbereich (max. 10 GB / 2 Stunden).","Invalid clip or range (max 10 GB / 2 hours).","Geçersiz video veya aralık (maks. 10 GB / 2 saat).")
                    : engine.status==="missing"?pane.loc("FFmpeg/ffprobe fehlen.","FFmpeg/ffprobe missing.","FFmpeg/ffprobe eksik.")
                    : engine.status==="error"||engine.status==="timeout"?pane.loc("Import/Export fehlgeschlagen oder Zeitlimit erreicht.","Import/export failed or timed out.","İçe/dışa aktarma başarısız veya zaman aşımı.")
                    : engine.status==="probing"?pane.loc("Video wird geprüft …","Checking video …","Video kontrol ediliyor …")
                    : engine.status==="exporting"?pane.loc("Clip wird exportiert …","Exporting clip …","Klip dışa aktarılıyor …"):"" }
        }
    }
}
