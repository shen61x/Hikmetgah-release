import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

ScrollView {
    id: pane
    required property var engine
    property string language: "de"
    property color ink: "#0c121d"
    property color panel: "#1b2639"
    property color edge: "#394a61"
    property color accent: "#26dffA"
    property color fg: "#eaf2ff"
    property color subdued: "#a6b0bd"
    property bool canTranscribe: true
    signal requestTranscribe()
    function loc(de,en,tr) { return language === "en" ? en : language === "tr" ? tr : de }
    function bytes(n) { return n >= 1000000000 ? (n/1000000000).toFixed(2)+" GB" : (n/1000000).toFixed(1)+" MB" }
    function progressText() {
        switch(engine.status) {
        case "downloading": return loc("Modell wird heruntergeladen …","Downloading model …","Model indiriliyor …")
        case "verifying": return loc("Datei wird überprüft …","Verifying file …","Dosya doğrulanıyor …")
        case "preparing": return loc("Audiospur wird vorbereitet …","Preparing audio …","Ses hazırlanıyor …")
        case "transcribing": return loc("Transkription läuft …","Transcribing …","Yazıya dönüştürülüyor …")
        case "saved": return loc("Audiomodell bereit","Audio model ready","Ses modeli hazır")
        case "done": return engine.transcript.trim().length ? loc("Transkription fertig","Transcription complete","Yazıya dönüştürme tamamlandı") : loc("Keine Sprache erkannt","No speech detected","Konuşma algılanmadı")
        case "cancelled": return loc("Abgebrochen","Cancelled","İptal edildi")
        case "error":
            switch(engine.error) {
            case "checksum": return loc("Dateigröße oder Prüfsumme falsch.","Invalid size or checksum.","Dosya boyutu veya sağlama toplamı yanlış.")
            case "download": return loc("Download oder Prüfsummenprüfung fehlgeschlagen.","Download or checksum verification failed.","İndirme veya doğrulama başarısız.")
            case "destination": return loc("Vorhandene Datei wird nicht überschrieben; entferne sie zuerst.","An existing file won't be overwritten; remove it first.","Mevcut dosyanın üzerine yazılmaz; önce kaldır.")
            case "disk": return loc("Nicht genügend Speicherplatz oder Dateifehler.","Insufficient space or file error.","Yetersiz alan veya dosya hatası.")
            case "trash": return loc("Datei konnte nicht in den Papierkorb verschoben werden.","Could not move file to Trash.","Dosya çöp kutusuna taşınamadı.")
            case "duration": return loc("Maximal zwei Stunden pro Datei.","Maximum two hours per file.","Dosya başına en fazla iki saat.")
            case "decode": return loc("Audiospur konnte nicht gelesen werden.","Audio track could not be decoded.","Ses parçası okunamadı.")
            case "processStart": return loc("Lokale Audio-Engine konnte nicht starten.","Local audio engine could not start.","Yerel ses motoru başlatılamadı.")
            case "notReady": return loc("Modell, Datei oder lokale Audio-Engine fehlt.","Model, file or local audio engine missing.","Model, dosya veya yerel ses motoru eksik.")
            default: return loc("Transkription fehlgeschlagen.","Transcription failed.","Yazıya dönüştürme başarısız.")
            }
        default: return ""
        }
    }
    FileDialog {
        id: mediaDialog
        options:FileDialog.DontUseNativeDialog | FileDialog.ReadOnly
        title: pane.loc("Audio oder Video wählen","Choose audio or video","Ses veya video seç")
        nameFilters: [pane.loc("Audio und Video","Audio and video","Ses ve video") + " (*.mp3 *.wav *.m4a *.aac *.aiff *.flac *.ogg *.opus *.mp4 *.mov *.m4v *.mkv *.webm *.avi)"]
        onAccepted: engine.chooseMedia(selectedFile)
    }
    FileDialog {
        id: modelDialog
        options:FileDialog.DontUseNativeDialog | FileDialog.ReadOnly
        title: pane.loc("Passende offizielle Whisper-Datei wählen","Choose matching official Whisper file","Uygun resmi Whisper dosyasını seç")
        nameFilters: ["Whisper (*.bin)"]
        onAccepted: engine.importModel(selectedFile)
    }
    FileDialog {
        id: exportDialog
        options:FileDialog.DontUseNativeDialog
        property bool srt: false
        fileMode: FileDialog.SaveFile
        defaultSuffix: srt ? "srt" : "txt"
        nameFilters: srt ? ["SubRip (*.srt)"] : ["Text (*.txt)"]
        onAccepted: if (!engine.save(selectedFile,srt)) exportError.open()
    }
    Dialog {
        id: exportError
        title: pane.loc("Speichern fehlgeschlagen","Save failed","Kaydetme başarısız")
        standardButtons: Dialog.Ok
        Label { text: pane.loc("Die Datei konnte nicht gespeichert werden.","Could not save this file.","Dosya kaydedilemedi."); wrapMode: Text.Wrap }
    }
    Dialog {
        id: removal
        objectName: "audioRemoveConfirmation"
        modal: true
        title: pane.loc("Audiomodell entfernen?","Remove audio model?","Ses modeli kaldırılsın mı?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        Label {
            width: parent.width; wrapMode: Text.Wrap
            text: engine.modelName + "\n" + pane.loc("Das Modell wird in den Papierkorb verschoben. Andere Modelle und Transkripte bleiben erhalten.",
                    "The model moves to Trash. Other models and transcripts are kept.",
                    "Model çöp kutusuna taşınır. Diğer modeller ve metinler korunur.")
        }
        onAccepted: engine.removeModel()
    }
    contentWidth: availableWidth
    clip: true
    ColumnLayout {
        width: Math.min(900,pane.availableWidth)
        x: Math.max(0,(pane.availableWidth-width)/2)
        spacing: 16
        Label { Layout.leftMargin: 22; Layout.topMargin: 22; text: pane.loc("Audio transkribieren","Transcribe audio","Sesi yazıya dönüştür"); color: pane.fg; font.pixelSize: 26; font.bold: true }
        Label { Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.fillWidth: true; wrapMode: Text.Wrap
            text: pane.loc("Audio und Video lokal in Text umwandeln. Keine Datei verlässt deinen Rechner.","Convert audio and video to text locally. No media file leaves your computer.","Ses ve videoyu yerel olarak metne dönüştür. Hiçbir medya dosyası bilgisayarından çıkmaz.")
            color: pane.subdued }
        Rectangle {
            Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.fillWidth: true; radius: 14; color: pane.panel; border.color: pane.edge
            implicitHeight: modelBox.implicitHeight+28
            ColumnLayout {
                id: modelBox
                anchors.fill: parent; anchors.margins: 14; spacing: 9
                Label { text: pane.loc("Audiomodell","Audio model","Ses modeli"); color: pane.accent; font.bold: true }
                ComboBox {
                    objectName: "audioModels"
                    Layout.fillWidth: true; enabled: !engine.busy
                    model: engine.models
                    currentIndex: engine.selected
                    displayText: engine.modelName + " · " + pane.bytes(engine.total) + (engine.installed ? " ✓" : "")
                    textRole: "name"
                    delegate: ItemDelegate {
                        required property var modelData
                        width: parent ? parent.width : 300
                        text: modelData.name + " · " + pane.bytes(modelData.bytes) + (modelData.installed ? " ✓" : "")
                    }
                    onActivated: function(index) { engine.selected = index }
                }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; color: pane.subdued
                    text: engine.modelDetail === "base" ? pane.loc("Klein und schnell","Small and fast","Küçük ve hızlı")
                          : engine.modelDetail === "small" ? pane.loc("Gute Balance","Good balance","İyi denge")
                          : engine.modelDetail === "turbo" ? pane.loc("Hohe Qualität, schneller als Large-v3","High quality, faster than Large-v3","Yüksek kalite, Large-v3'ten hızlı")
                          : pane.loc("Hohe Genauigkeit, mehr Rechenaufwand","High accuracy, higher compute","Yüksek doğruluk, daha fazla işlem")
                }
                Label { text: engine.installed ? pane.loc("✓ Audiomodell bereit","✓ Audio model ready","✓ Ses modeli hazır") : engine.present ? pane.loc("Datei nicht verifiziert","File not verified","Dosya doğrulanmadı") : pane.loc("Audiomodell fehlt","Audio model missing","Ses modeli eksik"); color: engine.installed ? pane.accent : pane.subdued }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    Button { text: pane.loc("Modell herunterladen","Download model","Modeli indir"); visible: !engine.present; enabled: !engine.busy; onClicked: engine.download() }
                    Button { text: pane.loc("Datei importieren","Import file","Dosyayı içe aktar"); visible: !engine.present; enabled: !engine.busy; onClicked: modelDialog.open() }
                    Button { text: pane.loc("Entfernen","Remove","Kaldır"); visible: engine.present; enabled: !engine.busy; onClicked: removal.open() }
                }
                Label {
                    Layout.fillWidth: true; color: pane.subdued
                    visible: engine.status==="downloading" || engine.status==="verifying"
                    text: pane.bytes(engine.transferred) + " / " + pane.bytes(engine.total) + (engine.rate > 0 ? " · "+(engine.rate/1000000).toFixed(1)+" MB/s" : "")
                }
            }
        }
        Rectangle {
            Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.fillWidth: true; radius: 14; color: pane.panel; border.color: pane.edge
            implicitHeight: controls.implicitHeight+28
            ColumnLayout {
                id: controls
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                Button { text: pane.loc("Audio oder Video wählen","Choose audio or video","Ses veya video seç"); enabled: !engine.busy; onClicked: mediaDialog.open() }
                Label { Layout.fillWidth: true; visible: engine.inputName.length>0; elide: Text.ElideMiddle; text: engine.inputName; color: pane.fg }
                Label { text: pane.loc("Sprache","Language","Dil"); color: pane.subdued }
                ComboBox {
                    objectName: "audioLanguage"
                    Layout.fillWidth: true; enabled: !engine.busy
                    property var codes: ["auto","de","tr","en"]
                    model: [pane.loc("Automatisch","Automatic","Otomatik"),"Deutsch","Türkçe","English"]
                    currentIndex: Math.max(0,codes.indexOf(engine.speechLanguage))
                    onActivated: engine.speechLanguage=codes[currentIndex]
                }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; visible: !engine.runtimeAvailable; color: "#e8a96d"
                    text: pane.loc("Lokal fehlt: ","Missing locally: ","Yerelde eksik: ") + engine.missingRuntime
                }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    Button {
                        objectName: "audioTranscribe"
                        text: pane.loc("Transkribieren","Transcribe","Yazıya dönüştür")
                        enabled: pane.canTranscribe && !engine.busy && engine.runtimeAvailable && engine.installed && engine.inputName.length>0
                        highlighted: true; onClicked: pane.requestTranscribe()
                    }
                    Button { visible: engine.busy; text: pane.loc("Stopp","Stop","Durdur"); onClicked: engine.cancel() }
                }
                Label { visible: text.length>0; Layout.fillWidth: true; wrapMode: Text.Wrap; text: pane.progressText(); color: engine.status==="error" ? "#e8a96d" : pane.subdued }
                ProgressBar { Layout.fillWidth: true; visible: engine.busy || engine.progress>=0; indeterminate: engine.busy && engine.progress<0; from:0; to:1; value:Math.max(0,engine.progress) }
                Label { visible: engine.progress>=0; text: Math.round(engine.progress*100)+" %"; color: pane.subdued }
            }
        }
        Rectangle {
            visible: engine.transcript.length>0
            Layout.leftMargin: 22; Layout.rightMargin: 22; Layout.fillWidth: true; radius: 14; color: pane.panel; border.color: pane.edge
            implicitHeight: resultBox.implicitHeight+28
            ColumnLayout {
                id: resultBox
                anchors.fill: parent; anchors.margins: 14; spacing: 10
                Label { text: pane.loc("Transkript","Transcript","Metin"); font.bold:true; color:pane.fg }
                TextArea { Layout.fillWidth:true; readOnly:true; selectByMouse:true; wrapMode:TextEdit.Wrap; text:engine.transcript; color:pane.fg; background: Rectangle { color:"transparent" }
                    implicitHeight: Math.max(80,contentHeight+16) }
                Flow {
                    Layout.fillWidth: true; spacing: 8
                    Button { text: pane.loc("Kopieren","Copy","Kopyala"); onClicked: engine.copy() }
                    Button { text: pane.loc("TXT speichern","Save TXT","TXT kaydet"); onClicked: { exportDialog.srt=false; exportDialog.open() } }
                    Button { text: pane.loc("SRT speichern","Save SRT","SRT kaydet"); onClicked: { exportDialog.srt=true; exportDialog.open() } }
                }
            }
        }
        Item { Layout.preferredHeight: 18 }
    }
}

