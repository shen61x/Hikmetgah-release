import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import Qt.labs.folderlistmodel

ApplicationWindow {
    id: win
    visible: true
    width: 1000; height: 700
    minimumWidth: 420; minimumHeight: 420
    title: "Hikmetgâh"
    onClosing: function(close) {
        if (["download", "verify", "installing"].indexOf(nativeUpdater.state) >= 0)
            close.accepted = false
    }
    color: "#0c121d"
    property color ink: "#0c121d"
    property color glass: "#e01b2639"
    property color edge: "#335a7795"
    property color mint: "#26defa"
    property color fg: "#f2f4fb"
    property color subdued: "#a5aec1"
    palette.window: "#1b2639"
    palette.windowText: win.fg
    palette.base: "#253249"
    palette.text: win.fg
    palette.button: "#253249"
    palette.buttonText: win.fg
    palette.highlight: win.mint
    palette.highlightedText: win.ink
    property bool audioArea: false
    property bool videoArea: false
    property bool textArea: !audioArea && !videoArea && studio.area !== "images"
    property bool imageArea: !audioArea && !videoArea && studio.area === "images"
    property bool waitingForAudioStop: false
    property string lastRuntimeStatus: ""
    function startLocalModel() { if (studio.runtimePath.length === 0) runtimeDialog.open(); else studio.startServer() }
    function requestAudio() {
        if (studio.ownsServer) { waitingForAudioStop = true; studio.stopServer() }
        else audioEngine.transcribe()
    }
    readonly property bool compact: width < 870
    property bool wideSidebarOpen: true
    property bool compactSidebarOpen: false
    readonly property bool sidebarVisible: compact ? compactSidebarOpen : wideSidebarOpen
    readonly property bool narrowControls: mainColumn.width < 510
    function toggleSidebar() { if (compact) compactSidebarOpen = !compactSidebarOpen; else wideSidebarOpen = !wideSidebarOpen }
    function closeCompactSidebar() { if (compact) compactSidebarOpen = false }
    onCompactChanged: compactSidebarOpen = false
    property bool reducedMotion: false
    property string imagePrompt: ""
    property bool waitingForTextStop: false
    property bool waitingForChatImageStop: false
    property string imageWorkflow: "automatic"
    property string pendingImagePrompt: ""
    property string pendingImageWorkflow: ""
    function imageAction(id,mode) {
        if (studio.busy || chatImages.running || waitingForChatImageStop) return
        if (!chatImages.useResult(id)) return
        imageWorkflow=mode
        if (mode==="upscale" || mode==="illustration") { studio.draft="";submit() }
        else composer.forceActiveFocus()
    }
    function imageStatus() {
        switch(chatImages.status) {
        case "starting": return loc("Lokale Engine startet …","Starting local engine …","Yerel motor başlatılıyor …")
        case "generating": return loc("FLUX.2 Klein erzeugt dein Bild …","FLUX.2 Klein is creating an image …","FLUX.2 Klein görsel oluşturuyor …")
        case "upscaling": return loc("Real-ESRGAN skaliert 4× …","Real-ESRGAN upscaling 4× …","Real-ESRGAN 4× büyütüyor …")
        case "missing": return loc("Bildmodell fehlt. Öffne Bildmodelle zum Herunterladen.","Image model missing. Open Image models to download.","Görsel modeli eksik. İndirmek için Görsel modellerini aç.")
        case "references": return loc("Prompt oder Anzahl der Referenzbilder prüfen.","Check prompt or number of reference images.","İstem veya referans görsel sayısını kontrol et.")
        case "cancelled": return loc("Abgebrochen","Cancelled","İptal edildi")
        case "done": return loc("Bild fertig","Image ready","Görsel hazır")
        case "upscaleMissing": return loc("Lokale Real-ESRGAN Engine fehlt.","Local Real-ESRGAN engine is missing.","Yerel Real-ESRGAN motoru eksik.")
        case "engine": case "workflow": case "output": case "timeout": case "upscaleError": case "reference": case "error":
            return loc("Bildauftrag fehlgeschlagen: ","Image request failed: ","Görsel işlemi başarısız: ")+chatImages.status
        default:return ""
        }
    }
    property string discoveryRecipe: "flux"
    property var imagePresets: [
        {key: "flux", name: "FLUX.2 Klein 4B · Q4", keywords: "flux klein 4b", search: "FLUX.2-klein-4B", steps: 4},
        {key: "flux9", name: "FLUX.2 Klein 9B · Q4", keywords: "flux klein 9b", search: "FLUX.2-klein-9B", steps: 4},
        {key: "zimage", name: "Z-Image Turbo · Q4", keywords: "z image turbo", search: "Z-Image-Turbo", steps: 9},
        {key: "sd", name: "Stable Diffusion XL Base", keywords: "stable diffusion sdxl xl base", search: "stable-diffusion-xl-base", steps: 20}
    ]
    property var currentPictureBundle: bundleFor(images.recipe)
    property var discoveryBundle: bundleFor(discoveryRecipe)
    property bool anyPictureDownload: fluxBundle.running || flux9Bundle.running || zBundle.running || sdxlBundle.running
    function bundleFor(recipe) {
        return recipe === "flux9" ? flux9Bundle : recipe === "zimage" ? zBundle : recipe === "sd" ? sdxlBundle : fluxBundle
    }
    function presetFor(recipe) {
        for (let i = 0; i < imagePresets.length; ++i)
            if (imagePresets[i].key === recipe) return imagePresets[i]
        return imagePresets[0]
    }
    function matchesPicture(preset, term) {
        const searchable = (preset.name + " " + preset.keywords).toLowerCase()
        return term.toLowerCase().trim().split(/[^a-z0-9]+/).every(function(token) {
            return !token || searchable.indexOf(token) >= 0
        })
    }
    function selectPictureMatches(term) {
        const matches = imagePresets.filter(function(item) { return win.matchesPicture(item, term) })
        if (term.trim() && matches.length === 1) {
            discoveryRecipe = matches[0].key
            return matches[0].search
        }
        return term
    }
    function submitPictureSearch() {
        pictureSearch.search(selectPictureMatches(pictureQuery.text))
    }
    function choosePicture(recipe) {
        if (images.running) return
        images.recipe = recipe
        imageSteps.value = presetFor(recipe).steps
        const bundle = bundleFor(recipe)
        if (bundle.installed) bundle.apply()
    }
    function browsePictures(recipe) {
        discoveryRecipe = recipe
        if (!imageDiscover.opened) {
            pictureQuery.text = ""
            pictureSearch.search("")
        }
        imageDiscover.open()
    }
    function submitImage() {
        if (images.running) {
            images.cancel()
            return
        }
        if (!images.hasWeights) {
            if (currentPictureBundle.installed)
                currentPictureBundle.apply()
            if (!images.hasWeights) {
                browsePictures(images.recipe)
                return
            }
        }
        if (!images.runtimeAvailable) {
            images.generate(imagePrompt, Number(imageSize.currentText), Number(imageSize.currentText), imageSteps.value)
            return
        }
        if (studio.ownsServer) {
            waitingForTextStop = true
            studio.stopServer()
        } else {
            images.generate(imagePrompt, Number(imageSize.currentText), Number(imageSize.currentText), imageSteps.value)
        }
    }
    Connections {
        target: studio
        function onChanged() {
            if (studio.status === "runtimeMissing" && win.lastRuntimeStatus !== "runtimeMissing")
                Qt.callLater(function(){ runtimeDialog.open() })
            win.lastRuntimeStatus=studio.status
            if (win.waitingForAudioStop && !studio.ownsServer) {
                win.waitingForAudioStop = false
                Qt.callLater(audioEngine.transcribe)
            }
            if (win.waitingForChatImageStop && !studio.ownsServer && !studio.modelTransition) {
                win.waitingForChatImageStop=false
                Qt.callLater(function() { chatImages.start(win.pendingImagePrompt,win.pendingImageWorkflow) })
            }
            if (win.waitingForTextStop && !studio.ownsServer) {
                win.waitingForTextStop = false
                Qt.callLater(win.submitImage)
            }
        }
    }

    function loc(de, en, tr) {
        return studio.language === "en" ? en : studio.language === "tr" ? tr : de
    }
    function executionModeText(mode) {
        if (mode === "cpu") return "CPU"
        if (mode === "gpu-active") return loc("GPU aktiv · Layer unbekannt", "GPU active · layers unknown", "GPU etkin · katmanlar bilinmiyor")
        const fields = mode.split(":")
        if (fields.length === 2) {
            if (fields[0] === "hybrid") {
                const count = fields[1].split("/")
                // All layers assigned, but e.g. MoE experts stay in system memory.
                return "GPU + CPU · " + fields[1] + (count[0] === count[1] ? loc(" · Gewichte teils auf CPU", " · some weights on CPU", " · ağırlıkların bir kısmı CPU'da") : "")
            }
            if (fields[0].startsWith("gpu")) {
                const names = {"gpu-vulkan":"Vulkan", "gpu-cuda":"CUDA", "gpu-rocm":"ROCm", "gpu-sycl":"SYCL", "gpu-opencl":"OpenCL", "gpu-cann":"CANN"}
                return "GPU" + (names[fields[0]] ? " · " + names[fields[0]] : "") + " · " + fields[1]
            }
        }
        if (mode === "external") return loc("Externer Server · CPU/GPU nicht geprüft", "External server · CPU/GPU not verified", "Harici sunucu · CPU/GPU doğrulanmadı")
        return loc("CPU/GPU · noch nicht nachgewiesen", "CPU/GPU · not verified yet", "CPU/GPU · henüz doğrulanmadı")
    }
    function statusText(code = studio.status) {
        switch (code) {
        case "ready": return loc("Bereit", "Ready", "Hazır")
        case "switchingModel": return loc("Modell wird gewechselt …", "Switching model …", "Model değiştiriliyor …")
        case "stopping": return loc("Modell wird gestoppt …", "Stopping model …", "Model durduruluyor …")
        case "externalServerActive": return loc("Ein externer Server ist aktiv. Beende ihn dort oder wähle einen anderen Server-Port.", "An external server is active. Stop it there or choose another server port.", "Harici sunucu çalışıyor. Oradan durdur veya başka bir sunucu bağlantı noktası seç.")
        case "starting": return loc("Startet …", "Starting …", "Başlatılıyor …")
        case "autoCountUnavailable": return loc("Automatisch benötigt eine zuverlässige Tokenzählung. Wähle vorübergehend ein manuelles Limit.","Automatic requires a reliable token count. Choose a manual limit temporarily.","Otomatik mod güvenilir jeton sayımı gerektirir. Geçici manuel sınır seç.")
        case "waitingForAnswer": return loc("Warte auf Modell …","Waiting for model …","Model bekleniyor …")
        case "countingTokens": return loc("Kontext wird geprüft …", "Checking context …", "Bağlam kontrol ediliyor …")
        case "contextTooSmall": return loc("Zu wenig Kontext. Kürze die Anhänge oder erhöhe den Kontext.", "Context is too small. Shorten attachments or increase context.", "Bağlam yetersiz. Ekleri kısalt veya bağlamı artır.")
        case "thinking": return loc("Modell denkt …", "Model is thinking …", "Model düşünüyor …")
        case "retryWithoutThinking": return loc("Neuer Versuch ohne Denken …", "Retrying without thinking …", "Düşünmeden tekrar deneniyor …")
        case "thinkingNoAnswer": return loc("Das Modell hat nur gedacht. Stell den Denkmodus auf Aus und versuch es erneut.", "The model only produced reasoning. Set thinking to Off and try again.", "Model sadece düşündü. Düşünme modunu kapatıp tekrar dene.")
        case "answerLimit": return loc("Antwort am Tokenlimit gekürzt.", "Response truncated at the token limit.", "Yanıt token sınırında kesildi.")
        case "interrupted": return loc("Antwort unterbrochen.", "Response interrupted.", "Yanıt kesildi.")
        case "stopped": return loc("Antwort gestoppt.", "Response stopped.", "Yanıt durduruldu.")
        case "responding": return loc("Antwortet …", "Responding …", "Yanıtlıyor …")
        case "runtimeMissing": return loc("llama-server ist nicht installiert oder nicht im PATH.", "llama-server is not installed or not on PATH.", "llama-server kurulu değil veya PATH içinde yok.")
        case "modelNotReady": return loc("Starte zuerst ein Modell.", "Start a model first.", "Önce bir model başlat.")
        case "modelMissing": return loc("Wähle zuerst eine GGUF-Datei.", "Choose a GGUF file first.", "Önce bir GGUF dosyası seç.")
        case "serverError": return loc("Modellserver konnte nicht starten.", "The model server could not start.", "Model sunucusu başlatılamadı.")
        case "requestError": return loc("Der lokale Server hat keine Antwort geliefert.", "The local server did not return an answer.", "Yerel sunucu yanıt vermedi.")
        case "attachmentLimit": return loc("Bis zu sechs Dateien pro Nachricht.", "Up to six files per message.", "Mesaj başına en fazla altı dosya.")
        case "attachmentError": return loc("Datei nicht lesbar oder kein Text gefunden.", "File unreadable or no text found.", "Dosya okunamadı veya metin bulunamadı.")
        case "attachmentTool": return loc("Für diese Datei fehlt das lokale PDF- oder OCR-Werkzeug.", "A local PDF or OCR tool is missing.", "Yerel PDF veya OCR aracı eksik.")
        default: return loc("Nicht verbunden", "Offline", "Bağlı değil")
        }
    }
    function tokenSummary(m) {
        if (!m) return ""
        let parts = []
        if (m.contextTokens !== undefined && (m.promptTokens !== undefined || m.promptTokensEstimate !== undefined))
            parts.push(loc("Kontext","Context","Bağlam") + ": " + (m.promptTokens !== undefined ? m.promptTokens : "≈ " + m.promptTokensEstimate) + " / " + m.contextTokens)
        if (m.answerTokens !== undefined) parts.push(loc("Antwort","Answer","Yanıt") + ": " + m.answerTokens)
        else if (m.visibleTokensEstimate !== undefined) parts.push(loc("Antwort ≈","Answer ≈","Yanıt ≈") + " " + m.visibleTokensEstimate)
        if (m.reasoningTokens !== undefined) parts.push(loc("Denken","Thinking","Düşünme") + ": " + m.reasoningTokens)
        else if (m.remainingTokensEstimate !== undefined) parts.push((m.sawThinking ? loc("Denken/Steuerung ≈","Reasoning/control ≈","Düşünme/kontrol ≈") : loc("Übrige Tokens ≈","Remaining tokens ≈","Kalan jeton ≈")) + " " + m.remainingTokensEstimate)
        if (m.firstVisibleMs !== undefined) parts.push(loc("Erster Text","First text","İlk metin") + ": " + (m.firstVisibleMs/1000).toFixed(1) + " s")
        return parts.join(" · ")
    }
    function submit() {
        if(chatImages.running || waitingForChatImageStop || studio.busy || studio.importing) return
        if(chatImages.shouldGenerate(studio.draft,imageWorkflow)){
            if(imageWorkflow!=="upscale" && imageWorkflow!=="illustration" && !chatImages.available){
                imageModelsDialog.open()
                return
            }
            if(chatImages.installing) return
            if(studio.ownsServer){
                pendingImagePrompt=studio.draft;pendingImageWorkflow=imageWorkflow
                waitingForChatImageStop=true;studio.stopServer()
            } else chatImages.start(studio.draft,imageWorkflow)
        } else studio.send()
    }

    component DownloadStats: Label {
        id: stats
        required property var transfer
        property bool active: false
        property double lastBytes: 0
        property double lastMs: 0
        property double bytesPerSecond: -1
        function reset() {
            lastBytes = transfer ? transfer.transferred : 0
            lastMs = Date.now()
            bytesPerSecond = -1
        }
        onActiveChanged: reset()
        onTransferChanged: reset()
        Component.onCompleted: reset()
        visible: active
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: win.subdued
        text: !transfer || transfer.total <= 0 ? "" :
            Math.min(100, 100 * transfer.received / transfer.total).toFixed(1) + " % · " +
            (bytesPerSecond < 0 ? win.loc("Geschwindigkeit wird ermittelt …", "Measuring speed …", "Hız ölçülüyor …") :
              (bytesPerSecond / 1000000).toFixed(2) + " MB/s · " +
              (bytesPerSecond > 0 ? win.loc("Restzeit ca. ", "ETA about ", "Kalan yaklaşık ") +
                Math.ceil(transfer.remaining / bytesPerSecond / 60) + " min" :
                win.loc("Restzeit unbekannt", "ETA unknown", "Kalan süre bilinmiyor")))
        Timer {
            interval: 1000
            repeat: true
            running: stats.active && !!stats.transfer
            onTriggered: {
                const now = Date.now()
                const bytes = stats.transfer.transferred
                if (now > stats.lastMs && bytes >= stats.lastBytes) {
                    const speed = (bytes - stats.lastBytes) * 1000 / (now - stats.lastMs)
                    stats.bytesPerSecond = speed === 0 || stats.bytesPerSecond < 0 ? speed : 0.4 * speed + 0.6 * stats.bytesPerSecond
                }
                stats.lastMs = now
                stats.lastBytes = bytes
            }
        }
    }

    component Chip: Button {
        id: control
        property bool highlight: false
        property bool quiet: false
        implicitHeight: 34
        leftPadding: 11; rightPadding: 11
        contentItem: Label {
            text: control.text
            color: control.highlight ? win.mint : win.fg
            opacity: control.enabled ? 1 : 0.5
            font.pixelSize: 13
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 11
            color: control.down ? "#64465e79" : control.highlight ? "#67356880" :
                control.hovered || control.activeFocus ? "#78405b78" : control.quiet ? "transparent" : "#64304460"
            border.width: control.quiet && !control.hovered && !control.activeFocus ? 0 : 1
            border.color: control.highlight ? "#7426defa" : win.edge
            Behavior on color { ColorAnimation { duration: win.reducedMotion ? 0 : 140 } }
        }
    }
    component TextActions: Menu {
        id: actions
        required property var editor
        property bool writable: false
        MenuItem {
            visible: actions.writable
            text: win.loc("Ausschneiden", "Cut", "Kes")
            enabled: actions.editor.selectedText.length > 0
            onTriggered: actions.editor.cut()
        }
        MenuItem {
            text: win.loc("Kopieren", "Copy", "Kopyala")
            enabled: actions.editor.selectedText.length > 0
            onTriggered: actions.editor.copy()
        }
        MenuItem {
            visible: actions.writable
            objectName: "pasteTextMenuItem"
            text: win.loc("Einfügen", "Paste", "Yapıştır")
            enabled: actions.editor.canPaste
            onTriggered: actions.editor.paste()
        }
        MenuItem {
            text: win.loc("Alles auswählen", "Select all", "Tümünü seç")
            enabled: actions.editor.length > 0
            onTriggered: actions.editor.selectAll()
        }
    }

    component RightClickMenu: MouseArea {
        required property Item target
        required property var menu
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: function(event) {
            target.forceActiveFocus()
            menu.popup(target, event.x, event.y)
        }
    }

    component Glass: Rectangle {
        color: win.glass; border.color: win.edge; border.width: 1; radius: 20
    }

    background: Item {
        Image { anchors.fill: parent; source: "qrc:/assets/QuietSignals.jpg"; fillMode: Image.PreserveAspectCrop; opacity: 0.08 }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#a30c1422" }
                GradientStop { position: 1.0; color: "#dc0b1720" }
            }
        }
    }

    Item {
        id: appShell
        anchors.fill: parent
        anchors.margins: win.compact ? 8 : 12

        Rectangle {
            objectName: "sidebarBackdrop"
            anchors.fill: parent; z: 2
            visible: win.compact && win.sidebarVisible
            color: "#80101624"
            MouseArea { anchors.fill: parent; onClicked: win.closeCompactSidebar() }
        }
        Glass {
            id: sidebarPanel
            objectName: "sidebarPanel"
            anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: Math.min(230, parent.width - 44)
            z: 3
            visible: win.sidebarVisible
            color: "#e0141c2b"
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 13; spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 1
                        Label { text: "Hikmetgâh"; font.pixelSize: 20; font.bold: true; color: win.fg }
                        Label { text: win.loc("LOKALER ARBEITSPLATZ", "LOCAL WORKSPACE", "YEREL ÇALIŞMA ALANI"); color: win.subdued; font.pixelSize: 9; font.letterSpacing: 0.9 }
                    }
                    Chip { text: "◎"; quiet: true; leftPadding: 6; rightPadding: 6; onClicked: languages.popup(); Accessible.name: win.loc("Sprache", "Language", "Dil") }
                    Chip { objectName: "sidebarCloseButton"; text: "‹"; quiet: true; leftPadding: 6; rightPadding: 6; onClicked: win.toggleSidebar(); Accessible.name: win.loc("Seitenleiste schließen", "Close sidebar", "Kenar çubuğunu kapat") }
                }
                Chip {
                    objectName: "newConversation"
                    visible: win.textArea
                    Layout.fillWidth: true
                    text: win.loc("+ Neuer Chat", "+ New chat", "+ Yeni sohbet")
                    highlight: true
                    enabled: !studio.busy && !studio.importing && !chatImages.running && !win.waitingForChatImageStop
                    onClicked: { studio.newChat(); win.closeCompactSidebar(); composer.forceActiveFocus() }
                }
                ColumnLayout {
                    objectName: "workspaceNavigation"
                    Layout.fillWidth: true; spacing: 4
                    enabled: !studio.busy && !studio.importing && !chatImages.running && !win.waitingForChatImageStop && !studio.modelTransition && !images.running && !audioEngine.busy && !videoEngine.busy && !wanGenerator.running && !wanModels.running && !win.waitingForAudioStop
                    Label {
                        Layout.fillWidth: true; color: win.subdued
                        text: win.loc("Arbeitsbereich", "Workspace", "Çalışma alanı")
                    }
                    RowLayout {
                        objectName: "workspaceTabs"
                        Layout.fillWidth: true; spacing: 4
                        Chip { objectName: "chatWorkspace"; text: "Chat"; leftPadding: 8; rightPadding: 8; implicitHeight: 30; Layout.fillWidth: true; Layout.minimumWidth: 0; highlight: win.textArea && studio.area === "chat"; onClicked: { win.audioArea = false; win.videoArea = false; studio.area = "chat"; win.closeCompactSidebar() } }
                        Chip { objectName: "codingWorkspace"; text: "Coding"; leftPadding: 8; rightPadding: 8; implicitHeight: 30; Layout.fillWidth: true; Layout.minimumWidth: 0; highlight: win.textArea && studio.area === "coding"; onClicked: { win.audioArea = false; win.videoArea = false; studio.area = "coding"; win.closeCompactSidebar() } }
                        Chip { objectName: "audioWorkspace"; text: win.loc("Audio","Audio","Ses"); leftPadding: 8; rightPadding: 8; implicitHeight: 30; Layout.fillWidth: true; Layout.minimumWidth: 0; highlight: win.audioArea; onClicked: { win.videoArea = false; win.audioArea = true; win.closeCompactSidebar() } }
                    }
                    Chip { visible: false; text: win.loc("Bilder", "Images", "Görseller"); Layout.fillWidth: true; highlight: win.imageArea; onClicked: { win.audioArea = false; win.videoArea = false; studio.area = "images" } }
                    Chip { objectName:"videoWorkspace"; visible:false; text:"Video"; Layout.fillWidth:true;highlight:win.videoArea;onClicked:{win.audioArea=false;win.videoArea=true} }
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: win.edge }
                RowLayout {
                    visible: win.textArea
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true; color: win.subdued; font.pixelSize: 10
                        text: studio.area === "coding" ? win.loc("CODING-VERLAUF", "CODING HISTORY", "KOD GEÇMİŞİ")
                            : win.loc("CHAT-VERLAUF", "CHAT HISTORY", "SOHBET GEÇMİŞİ")
                    }
                    Chip {
                        quiet: true; text: "×"; visible: studio.activeId.length > 0
                        enabled: !studio.busy && !studio.importing && !chatImages.running && !win.waitingForChatImageStop
                        Accessible.name: win.loc("Unterhaltung löschen", "Delete conversation", "Sohbeti sil")
                        onClicked: { removeChat.chatId = studio.activeId; removeChat.open() }
                    }
                }
                Item { visible: !win.textArea; Layout.fillHeight: true }
                ListView {
                    Layout.fillHeight: true; Layout.fillWidth: true
                    spacing: 4
                    clip: true
                    visible: win.textArea
                    enabled: !studio.busy && !studio.importing && !chatImages.running && !win.waitingForChatImageStop
                    model: studio.chats
                    delegate: RowLayout {
                        id: historyRow
                        required property var modelData
                        width: ListView.view.width
                        spacing: 2
                        Chip {
                            Layout.fillWidth: true; quiet: true
                            highlight: studio.activeId === historyRow.modelData.id
                            text: historyRow.modelData.title
                            onClicked: { studio.selectChat(historyRow.modelData.id); win.closeCompactSidebar() }
                        }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: studio.ready ? "●  " + win.loc("Lokal verbunden", "Local server connected", "Yerel sunucu bağlı") : "○  " + win.loc("Lokaler Modus", "Local mode", "Yerel kip")
                    color: studio.ready ? win.mint : win.subdued
                    font.pixelSize: 11
                }
            }
        }
        ColumnLayout {
            id: mainColumn
            objectName: "mainColumn"
            anchors.fill: parent
            anchors.leftMargin: !win.compact && win.sidebarVisible ? sidebarPanel.width + 12 : 0
            spacing: 10
            Glass {
                objectName: "mainHeader"
                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredHeight: 60
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                    spacing: win.narrowControls ? 4 : 8
                    Chip {
                        objectName: "sidebarToggleButton"
                        text: "☰"; quiet: true; highlight: win.sidebarVisible
                        leftPadding: 9; rightPadding: 9
                        Accessible.name: win.sidebarVisible ? win.loc("Seitenleiste schließen", "Close sidebar", "Kenar çubuğunu kapat") : win.loc("Seitenleiste öffnen", "Open sidebar", "Kenar çubuğunu aç")
                        ToolTip.visible: hovered; ToolTip.text: Accessible.name
                        onClicked: win.toggleSidebar()
                    }
                    Label {
                        visible: win.imageArea
                        text: win.loc("Bilder", "Images", "Görseller")
                        font.pixelSize: 17; font.bold: true; color: win.fg
                    }
                    Item { visible: win.imageArea; Layout.fillWidth: true }
                    Label { visible: win.audioArea; text: win.loc("Audio","Audio","Ses"); font.pixelSize:17; font.bold:true; color:win.fg }
                    Item { visible: win.audioArea; Layout.fillWidth: true }
                    Chip {visible:win.audioArea;quiet:true;text:win.loc("Modellspeicher","Model storage","Model depolama");onClicked:modelStorageDialog.open()}
                    Label { visible:win.videoArea;text:"Video";font.pixelSize:17;font.bold:true;color:win.fg }
                    Item { visible:win.videoArea;Layout.fillWidth:true }
                    Chip {
                        visible: win.imageArea
                        text: win.presetFor(images.recipe).name + " ▾"
                        enabled: !images.running
                        onClicked: imageMenu.popup()
                    }
                    Chip {
                        id: textModelButton
                        objectName: "textModelMenuButton"
                        Layout.minimumWidth: 64; Layout.maximumWidth: 215; Layout.fillWidth: true
                        enabled: !studio.busy && !studio.modelTransition
                        text: (studio.modelName || win.loc("Modell auswählen", "Choose model", "Model seç")) + " ▾"
                        visible: win.textArea
                        onClicked: modelMenu.popup(textModelButton,0,textModelButton.height)
                    }
                    Item { visible: win.textArea && !win.narrowControls; Layout.fillWidth: true; Layout.minimumWidth: 0 }
                    Chip {
                        objectName: "imageModelsButton"
                        visible: win.textArea && studio.area === "chat"
                        text: (win.narrowControls ? win.loc("Bilder","Images","Görseller") : win.loc("Bildmodelle","Image models","Görsel modelleri")) + (chatImages.available ? " ✓" : " ▾")
                        Accessible.name: win.loc("Bildmodelle","Image models","Görsel modelleri")
                        onClicked: imageModelsDialog.open()
                    }
                    Label {
                        visible: win.textArea && studio.mtpActive
                        text: "MTP"
                        color: win.mint; font.pixelSize: 11
                        Accessible.name: win.loc("MTP aktiv", "MTP active", "MTP etkin")
                    }
                    Chip {
                        visible: win.textArea; quiet: true; text: "◉"
                        Accessible.name: win.loc("Hardware-Monitor","Hardware monitor","Donanım izleme")
                        onClicked: hardwareDialog.open()
                    }
                    Label {
                        visible: win.textArea && !win.narrowControls
                        Layout.minimumWidth: 0; Layout.maximumWidth: 110; elide: Text.ElideRight
                        color: win.subdued
                        text: studio.modelTransition ? win.statusText() : studio.ownsServer ? win.loc("An","On","Açık") : studio.ready ? win.loc("Extern","External","Harici") : win.loc("Aus","Off","Kapalı")
                        font.pixelSize:12
                    }
                    Switch {
                        id: modelToggle
                        objectName: "modelPowerButton"
                        visible: win.textArea
                        checked: studio.ownsServer && studio.status !== "stopping"
                        enabled: !studio.modelTransition && !studio.runtimeInstalling && (!studio.ready || studio.ownsServer)
                        Accessible.name: win.loc("Modell starten oder stoppen","Start or stop model","Modeli başlat veya durdur")
                        indicator: Rectangle {
                            implicitWidth: 42; implicitHeight: 23
                            x: parent.leftPadding; y: parent.height/2-height/2
                            radius:height/2; color: parent.checked ? win.mint : "#45536a"
                            Rectangle {
                                width:19; height:19; radius:height/2; y:2
                                x: modelToggle.checked ? parent.width-width-2 : 2
                                color:"#f2f4fb"
                            }
                        }
                        onClicked: studio.ownsServer ? studio.stopServer() : win.startLocalModel()
                    }
                }
            }

            Label {
                objectName: "modelExecutionMode"
                Layout.fillWidth: true; Layout.leftMargin: 12
                visible: win.textArea && studio.ready
                property string mode: studio.executionMode
                text: win.executionModeText(mode)
                color: mode.startsWith("gpu") && mode !== "gpu-active" ? win.mint : (mode === "cpu" || mode.startsWith("hybrid:")) ? "#ffb676" : win.subdued
                font.pixelSize: 12; font.bold: true
                Accessible.name: text
            }
            ColumnLayout {
                objectName: "serverErrorPanel"
                Layout.fillWidth: true
                visible: win.textArea && studio.status === "serverError"
                spacing: 4
                Label {
                    Layout.fillWidth:true; color:"#ffb676"; font.bold:true
                    text:win.statusText("serverError"); wrapMode:Text.Wrap; textFormat:Text.PlainText
                }
                Label {
                    objectName:"serverErrorTail"; Layout.fillWidth:true
                    visible: text.length>0; maximumLineCount:8; elide:Text.ElideRight
                    text:studio.serverErrorDetails; color:win.subdued; font.pixelSize:11
                    wrapMode:Text.WrapAnywhere; textFormat:Text.PlainText
                }
                Chip {
                    objectName:"openServerLogButton"; quiet:true
                    text:win.loc("Log öffnen","Open log","Günlüğü aç")
                    enabled:studio.serverLogAvailable; onClicked:studio.openServerLog()
                }
            }
            VideoPane {
                objectName:"videoPane"
                visible:win.videoArea
                Layout.fillWidth:true;Layout.fillHeight:true
                engine:videoEngine;wanEngine:wanGenerator;wanBundle:wanModels;canGenerate:!studio.ownsServer&&!studio.busy&&!images.running&&!audioEngine.busy;language:studio.language;panel:win.glass;edge:win.edge;fg:win.fg;subdued:win.subdued;accent:win.mint
            }
            AudioPane {
                objectName: "audioPane"
                visible: win.audioArea
                Layout.fillWidth: true; Layout.fillHeight: true
                engine: audioEngine; language: studio.language
                ink: win.ink; panel: win.glass; edge: win.edge; accent: win.mint; fg: win.fg; subdued: win.subdued
                canTranscribe: !studio.busy && !studio.modelTransition && !images.running && !win.waitingForAudioStop
                onRequestTranscribe: win.requestAudio()
            }

            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: win.textArea
                Column {
                    anchors.centerIn: parent; width: Math.min(parent.width - 22, 440); spacing: 12
                    visible: studio.turns.length === 0 || win.imageArea
                    Canvas {
                        id: workspaceOrb
                        objectName: "workspaceOrb"
                        width:80; height:80; anchors.horizontalCenter:parent.horizontalCenter
                        property real angle: win.reducedMotion ? 0.25 : 0
                        property bool coding: studio.area === "coding"
                        onCodingChanged: requestPaint()
                        onAngleChanged: requestPaint()
                        Timer {
                            interval:42; repeat:true; running:workspaceOrb.visible && win.active && !win.reducedMotion
                            onTriggered: workspaceOrb.angle = (workspaceOrb.angle + 2*Math.PI*interval/8600) % (2*Math.PI)
                        }
                        onPaint: {
                            var ctx=getContext("2d"); ctx.reset(); ctx.clearRect(0,0,width,height)
                            var a=angle+(coding?0.30*2*Math.PI:0), lift=Math.sin(a), drift=Math.cos(a)
                            ctx.save(); ctx.translate(40,38+(win.reducedMotion?0:lift*3.6))
                            var scale=win.reducedMotion?1:1+0.025*drift; ctx.scale(scale,scale)
                            var glow=ctx.createRadialGradient(0,5,20,0,5,39)
                            glow.addColorStop(0,"#4026defa"); glow.addColorStop(1,"#0026defa")
                            ctx.fillStyle=glow; ctx.beginPath(); ctx.arc(0,5,39,0,2*Math.PI); ctx.fill()
                            var g=ctx.createRadialGradient(-9+8*drift,-10+8*lift,0,0,0,48)
                            g.addColorStop(0,"#26a8bc"); g.addColorStop(0.55,"#174151"); g.addColorStop(1,"#0c121d")
                            ctx.fillStyle=g; ctx.beginPath(); ctx.arc(0,0,32,0,2*Math.PI); ctx.fill()
                            ctx.lineWidth=1.2
                            for(var i=0;i<64;i++){
                                var t=i*2*Math.PI/64; var alpha=0.15+0.53*(0.5+0.5*Math.cos(t-a))
                                ctx.strokeStyle="rgba(170,237,255,"+alpha+")"
                                ctx.beginPath();ctx.arc(0,0,31.5,t,t+2*Math.PI/64+0.02);ctx.stroke()
                            }
                            ctx.fillStyle="#f2f4fb"; ctx.strokeStyle="#f2f4fb";ctx.lineWidth=2;ctx.lineCap="round";ctx.lineJoin="round"
                            if(coding){
                                ctx.beginPath();ctx.moveTo(-6,-7);ctx.lineTo(-14,0);ctx.lineTo(-6,7)
                                ctx.moveTo(6,-7);ctx.lineTo(14,0);ctx.lineTo(6,7)
                                ctx.moveTo(3,-10);ctx.lineTo(-3,10);ctx.stroke()
                            } else {
                                function sparkle(x,y,r){
                                    ctx.beginPath();ctx.moveTo(x,y-r);ctx.quadraticCurveTo(x+2,y-2,x+r,y)
                                    ctx.quadraticCurveTo(x+2,y+2,x,y+r);ctx.quadraticCurveTo(x-2,y+2,x-r,y)
                                    ctx.quadraticCurveTo(x-2,y-2,x,y-r);ctx.fill()
                                }
                                sparkle(-2,1,11);sparkle(10,-10,5);sparkle(10,11,4)
                            }
                            ctx.restore()
                        }
                    }
                    Label {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: win.imageArea ? win.loc("Bildgenerierung", "Image generation", "Görsel üretimi") : "Hikmetgâh"
                        font.pixelSize: 29; font.bold: true; color: win.fg
                    }
                    Label {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                        text: win.imageArea
                              ? win.loc("Die lokale Linux-Bildengine ist noch nicht angebunden.", "The local Linux image engine is not connected yet.", "Yerel Linux görsel motoru henüz bağlı değil.")
                              : (studio.area === "coding" ? win.loc("Was möchtest du programmieren?", "What would you like to build?", "Ne geliştirmek istersin?")
                                : win.loc("Wie kann ich dir helfen?", "How can I help?", "Nasıl yardımcı olabilirim?"))
                        font.pixelSize: 15; color: win.subdued
                    }
                }
                ListView {
                    id: timeline
                    anchors.fill: parent; anchors.margins: 5
                    visible: win.textArea && studio.turns.length > 0
                    clip: true; spacing: 9
                    model: studio.turns
                    onModelChanged: if (visible) Qt.callLater(positionViewAtEnd)
                    ScrollBar.vertical: ScrollBar {}
                    footer: RowLayout {
                        id: generationFooter
                        width:timeline.width; height:studio.busy?32:0
                        visible:studio.busy; spacing:7
                        BusyIndicator {
                            objectName:"responseActivity"
                            Layout.preferredWidth:22; Layout.preferredHeight:22
                            running:studio.busy && win.textArea && !win.reducedMotion && win.active
                        }
                        Label { Layout.fillWidth:true; text:win.statusText(); color:win.subdued; font.pixelSize:12 }
                    }
                    delegate: Item {
                        id: turn
                        required property var modelData
                        required property int index
                        width: ListView.view.width; height: messageBody.implicitHeight + 20
                        Glass {
                            anchors.right: turn.modelData.role === "user" ? parent.right : undefined
                            anchors.left: turn.modelData.role === "user" ? undefined : parent.left
                            width: parent.width * (turn.modelData.role === "user" ? 0.77 : 0.92)
                            height: parent.height
                            color: turn.modelData.role === "user" ? "#a222475d" : "#e01b2639"
                            Column {
                                id: messageBody
                                x:10; y:10; width:parent.width-20; spacing:4
                                Label {
                                    text: turn.modelData.role === "user" ? win.loc("Du", "You", "Sen") : "Hikmetgâh"
                                    color: win.mint; font.pixelSize: 12
                                }
                                Repeater {
                                    model: turn.modelData.role === "assistant" ? presentation.blocks(turn.modelData.content)
                                        : [{code:false,language:"",text:turn.modelData.content}]
                                    delegate: Column {
                                        id: block
                                        required property var modelData
                                        width:messageBody.width
                                        spacing:4
                                        RowLayout {
                                            visible: block.modelData.code; width:parent.width
                                            Label { text: block.modelData.language || "Code"; color:win.mint; font.pixelSize:11 }
                                            Item { Layout.fillWidth:true }
                                            Chip { quiet:true; text:win.loc("Code kopieren","Copy code","Kodu kopyala"); onClicked:studio.copy(block.modelData.text) }
                                            Chip {
                                                visible: block.modelData.language === "html" || block.modelData.language === "svg"
                                                quiet:true; text:win.loc("Vorschau","Preview","Önizleme")
                                                onClicked: {
                                                    win.previewText = block.modelData.text
                                                    win.previewLanguage = block.modelData.language
                                                    if (!presentation.showAnimatedPreview(win.previewText))
                                                        win.staticPreview()
                                                }
                                            }
                                        }
                                        Rectangle {
                                            width:block.width
                                            height:block.modelData.code ? Math.min(290,codeText.contentHeight+18) : formatted.contentHeight+8
                                            radius:8; color:block.modelData.code ? win.ink : "transparent"
                                            Flickable {
                                                id: codeScroll
                                                anchors.fill:parent; anchors.margins:6; visible:block.modelData.code; clip:true
                                                contentWidth:Math.max(width,codeText.contentWidth)
                                                contentHeight:Math.max(height,codeText.contentHeight)
                                                ScrollBar.horizontal: ScrollBar {}
                                                ScrollBar.vertical: ScrollBar {}
                                                TextEdit {
                                                    id: codeText
                                                    width:codeScroll.width; height:contentHeight
                                                    readOnly:true; selectByMouse:true; persistentSelection:true
                                                    wrapMode:TextEdit.NoWrap; textFormat:TextEdit.PlainText
                                                    text:block.modelData.text; color:win.fg; font.family:"monospace"; font.pixelSize:13
                                                    TextActions { id:codeActions; editor:codeText }
                                                    RightClickMenu { target:codeText; menu:codeActions }
                                                }
                                            }
                                            TextEdit {
                                                id: formatted
                                                anchors.left:parent.left; anchors.right:parent.right; anchors.top:parent.top
                                                visible:!block.modelData.code; height:contentHeight
                                                readOnly:true; selectByMouse:true; persistentSelection:true; wrapMode:TextEdit.Wrap
                                                textFormat: turn.modelData.role === "assistant" ? TextEdit.RichText : TextEdit.PlainText
                                                text:turn.modelData.role === "assistant" ? presentation.markdown(block.modelData.text) : block.modelData.text
                                                color:win.fg; font.pixelSize:14
                                                TextActions { id:formattedActions; editor:formatted }
                                                RightClickMenu { target:formatted; menu:formattedActions }
                                            }
                                        }
                                    }
                                }
                                Label {
                                    width:messageBody.width
                                    visible: !!turn.modelData.attachments && turn.modelData.attachments.length > 0
                                    text: visible ? turn.modelData.attachments.map(function(file) { return file.name }).join(" · ") : ""
                                    color: win.subdued; font.pixelSize: 11; elide: Text.ElideRight
                                }
                                Label {
                                    width:messageBody.width; wrapMode:Text.Wrap
                                    visible:turn.modelData.role === "assistant" && !!turn.modelData.notice
                                    text:visible ? win.statusText(turn.modelData.notice) : ""
                                    color:win.subdued; font.pixelSize:12
                                }
                                Label {
                                    width:messageBody.width; wrapMode:Text.Wrap; color:win.subdued; font.pixelSize:11
                                    visible:turn.modelData.role === "assistant" && !!text
                                    text:turn.modelData.role === "assistant" ? ((turn.modelData.metrics || "") + " " + win.tokenSummary(turn.modelData.tokenMetrics || (studio.busy && turn.index === studio.turns.length-1 ? studio.tokenMetrics : {}))).trim() : ""
                                }
                                Image {
                                    visible: !!turn.modelData.imageId
                                    width:messageBody.width
                                    height:visible ? Math.min(420,width * ((turn.modelData.imageHeight || 512)/(turn.modelData.imageWidth || 512))) : 0
                                    fillMode:Image.PreserveAspectFit
                                    source:visible ? chatImages.imageUrl(turn.modelData.imageId) : ""
                                    asynchronous:true
                                }
                                Label {
                                    visible:!!turn.modelData.imageId
                                    text:visible ? turn.modelData.imageWidth+" × "+turn.modelData.imageHeight+" · "+Number(turn.modelData.imageSeconds).toFixed(1)+" s" : ""
                                    color:win.subdued;font.pixelSize:11
                                }
                                Flow {
                                    visible:!!turn.modelData.imageId
                                    width:messageBody.width;spacing:5
                                    Chip {quiet:true;text:win.loc("Kopieren","Copy","Kopyala");onClicked:chatImages.copy(turn.modelData.imageId)}
                                    Chip {quiet:true;text:win.loc("Download","Download","İndir");onClicked:{chatImageSave.imageId=turn.modelData.imageId;chatImageSave.open()}}
                                    Chip {quiet:true;text:win.loc("Bearbeiten","Edit","Düzenle");enabled:!chatImages.running&&!studio.busy;onClicked:win.imageAction(turn.modelData.imageId,"edit")}
                                    Chip {quiet:true;text:"Anime";enabled:!chatImages.running&&!studio.busy;onClicked:{win.imageAction(turn.modelData.imageId,"style");studio.draft=win.loc("Anime-Stil, Motiv beibehalten","Anime style, preserve subject","Anime stili, konuyu koru")}}
                                    Chip {quiet:true;text:"Upscale 4×";enabled:!chatImages.running&&!studio.busy;onClicked:win.imageAction(turn.modelData.imageId,"upscale")}
                                    Chip {quiet:true;text:win.loc("Illustration 4×","Illustration 4×","İllüstrasyon 4×");enabled:!chatImages.running&&!studio.busy;onClicked:win.imageAction(turn.modelData.imageId,"illustration")}
                                }
                                RowLayout {
                                    visible:turn.modelData.content.trim().length > 0
                                    width:messageBody.width
                                    Chip { quiet:true; text:win.loc("Kopieren","Copy","Kopyala"); onClicked:studio.copy(turn.modelData.content) }
                                    Chip { visible:turn.modelData.role==="assistant"; quiet:true; text:win.loc("Exportieren","Export","Dışa aktar"); onClicked:{ exportReply.replyText=turn.modelData.content; exportReply.open() } }
                                    Chip { visible:turn.modelData.role==="assistant" && turn.index===studio.turns.length-1; enabled:!studio.busy && studio.ready; quiet:true; text:win.loc("Neue Antwort","New reply","Yeni yanıt"); onClicked:studio.regenerate() }
                                }
                            }
                        }
                    }
                }
            }

            Glass {
                visible: win.imageArea
                Layout.fillWidth: true; Layout.fillHeight: true
                color: "#5420344b"
                ScrollView {
                    anchors.fill: parent; anchors.margins: 12
                    clip: true
                    contentWidth: availableWidth
                    ColumnLayout {
                        width: parent.width; spacing: 9
                        Label { text: win.loc("Bildgenerierung", "Image generation", "Görsel üretimi"); color: win.fg; font.pixelSize: 24; font.bold: true }
                        TextArea {
                            Layout.fillWidth: true; Layout.preferredHeight: 82
                            color: win.fg; placeholderTextColor: win.subdued; wrapMode: TextEdit.Wrap
                            placeholderText: win.loc("Beschreibe dein Bild …", "Describe your image …", "Görselini tarif et …")
                            text: win.imagePrompt; onTextChanged: win.imagePrompt = text
                            background: Glass { radius: 12; color: "#68304059" }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Chip {
                                text: win.loc("Referenzbild wählen", "Choose reference image", "Referans görsel seç")
                                enabled: images.referenceSupported && !images.running
                                onClicked: referenceFile.open()
                            }
                            Chip {
                                text: win.loc("Referenz entfernen", "Remove reference", "Referansı kaldır")
                                visible: images.reference.toString().length > 0
                                enabled: !images.running
                                onClicked: images.clearReference()
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Label {
                            color: win.subdued; wrapMode: Text.Wrap; Layout.fillWidth: true
                            text: images.referenceSupported
                                ? win.loc("SDXL: Bildvariante mit Textprompt · Seitenverhältnis erhalten, ggf. grauer Rand; Stärke 65 %.", "SDXL: image variant with text prompt · aspect preserved, gray padding if needed; 65% strength.", "SDXL: metinle görsel varyantı · oran korunur, gerekirse gri kenar; %65 güç.")
                                : win.loc("Referenzbilder sind hier nur für Stable Diffusion XL verfügbar.", "Reference images here are available only for Stable Diffusion XL.", "Referans görseller burada yalnızca Stable Diffusion XL için kullanılabilir.")
                        }
                        Image {
                            source: images.reference; visible: images.reference.toString().length > 0
                            Layout.fillWidth: true; Layout.preferredHeight: 130
                            fillMode: Image.PreserveAspectFit; cache: false
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 7
                            ComboBox { id: imageSize; model: ["512", "768", "1024"]; enabled: !images.running }
                            Label { text: win.loc("Schritte", "Steps", "Adımlar"); color: win.subdued }
                            SpinBox { id: imageSteps; from: 1; to: 50; value: 4; editable: true; enabled: !images.running }
                            Item { Layout.fillWidth: true }
                            Chip {
                                property bool needsWeights: !images.hasWeights && !win.currentPictureBundle.installed
                                text: images.running ? win.loc("Abbrechen", "Cancel", "İptal et") :
                                      needsWeights ? (win.currentPictureBundle.running ? win.loc("Download anzeigen", "Show download", "İndirmeyi göster") :
                                          win.loc("Modell herunterladen", "Download model", "Modeli indir")) :
                                      (images.reference.toString().length > 0 ? win.loc("Variante erzeugen", "Generate variant", "Varyant üret") : win.loc("Bild erzeugen", "Generate image", "Görsel üret"))
                                highlight: true
                                enabled: !win.waitingForTextStop && (images.running || needsWeights ||
                                         (!studio.busy && win.imagePrompt.trim().length > 0))
                                onClicked: win.submitImage()
                            }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap
                            color: win.subdued
                            text: images.status === "runtime" ? win.loc("Lokale Bildengine sd-cli fehlt.", "Local image engine sd-cli was not found.", "Yerel sd-cli görsel motoru bulunamadı.")
                                : images.status === "weights" ? win.loc("Wähle die passenden Modell-Dateien im Modellmenü.", "Choose matching files in the model menu.", "Model menüsünden eşleşen dosyaları seç.")
                                : images.status === "referenceError" ? win.loc("Referenzbild ungültig (PNG/JPEG/WebP, max. 20 MB, 4096 × 4096).", "Invalid reference image (PNG/JPEG/WebP, max. 20 MB, 4096 × 4096).", "Geçersiz referans görsel (PNG/JPEG/WebP, maks. 20 MB, 4096 × 4096).")
                                : images.status === "error" ? win.loc("Bildgenerierung fehlgeschlagen.", "Image generation failed.", "Görsel üretilemedi.")
                                : images.running || images.status === "done"
                                ? (images.backend ? images.backend + " · " : "") +
                                  (images.step > 0 && images.running ? images.step + " / " + imageSteps.value + " · " : "") +
                                  images.seconds.toLocaleString(Qt.locale(studio.language), "f", 1) + " s"
                                : images.checkpoint ? images.checkpoint.split("/").pop() :
                                  win.currentPictureBundle.installed ? win.loc("Modell installiert", "Model installed", "Model yüklü") :
                                  (win.currentPictureBundle.total / 1000000000).toLocaleString(Qt.locale(studio.language), "f", 2) + " GB"
                        }
                        ProgressBar {
                            visible: images.running; Layout.fillWidth: true
                            from: 0; to: imageSteps.value; value: images.step; indeterminate: images.step === 0
                        }
                        Image {
                            visible: status === Image.Ready
                            source: images.result
                            Layout.fillWidth: true; Layout.preferredHeight: 330
                            fillMode: Image.PreserveAspectFit
                            cache: false
                        }
                        RowLayout {
                            visible: images.result.toString().length > 0
                            enabled: !images.printing
                            Chip { text: win.loc("Bild kopieren", "Copy image", "Görseli kopyala"); onClicked: images.copy() }
                            Chip { text: win.loc("PNG speichern", "Save PNG", "PNG kaydet"); onClicked: saveImage.open() }
                            Chip { text: "A4-PDF · 300 dpi"; onClicked: printPdf.open() }
                            Chip { text: "A4 PNG · 300 dpi"; onClicked: printPng.open() }
                        }
                        RowLayout {
                            visible: images.result.toString().length > 0
                            Label { text: win.loc("KI-Hochskalierung", "AI upscaling", "Yapay zekâ büyütme"); color: win.subdued }
                            ComboBox {
                                id: printAI; currentIndex: 1; enabled: !images.printing
                                model: [win.loc("Illustrationen", "Illustrations", "Çizimler"),win.loc("Fotos / Allgemein", "Photos / general", "Fotoğraf / genel"),win.loc("Aus (ohne KI)", "Off (no AI)", "Kapalı (YZ yok)")]
                            }
                            Chip { visible: images.printing; text: win.loc("Abbrechen","Cancel","İptal"); onClicked: images.cancelPrint() }
                        }
                        ProgressBar { visible: images.printing; Layout.fillWidth:true; from:0; to:1; value:Math.max(0,images.printProgress); indeterminate:images.printProgress<0 }
                        Label {
                            visible: images.result.toString().length > 0
                            Layout.fillWidth: true; wrapMode: Text.Wrap; color: win.subdued
                            text: images.printStatus==="running" ? win.loc("KI skaliert 4× …","AI upscaling 4× …","YZ 4× büyütüyor …")
                                : images.printStatus==="done" ? win.loc("KI-Druckexport gespeichert.","AI print export saved.","YZ baskı dışa aktarımı kaydedildi.")
                                : images.printStatus==="plainDone" ? win.loc("Druckexport ohne KI gespeichert.","Print export saved without AI.","YZ olmadan baskı dışa aktarımı kaydedildi.")
                                : images.printStatus==="cancelled" ? win.loc("KI-Export abgebrochen.","AI export cancelled.","YZ dışa aktarımı iptal edildi.")
                                : ["error","timeout","missing","size"].includes(images.printStatus) ? win.loc("KI-Export nicht abgeschlossen. Ohne KI nur bei ausdrücklicher Auswahl exportieren.","AI export did not complete. Select Off explicitly to export without AI.","YZ dışa aktarımı tamamlanmadı. YZ olmadan açıkça Kapalı seçin.")
                                : win.loc("A4 · 10 mm Rand · 300 dpi · KI kann Details schätzen, nicht Originaldetails zurückholen.","A4 · 10 mm margins · 300 dpi · AI estimates detail, not original recovery.","A4 · 10 mm kenar · 300 dpi · YZ ayrıntı tahmin eder, orijinali geri getirmez.")
                        }
                    }
                }
            }

            Glass {
                visible: win.textArea
                objectName: "composerPanel"
                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredHeight: (studio.attachments.length > 0 ? 140 : 113) + (chatImages.references.length>0 ? 42:0) + 32
                color: "#e01b2639"
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 9; spacing: 4
                    ScrollView {
                        visible: studio.attachments.length > 0
                        Layout.fillWidth: true; Layout.preferredHeight: 28
                        clip: true
                        ScrollBar.vertical.policy: ScrollBar.AlwaysOff
                        Row {
                            spacing: 5
                            Repeater {
                                model: studio.attachments
                                Chip {
                                    required property int index
                                    required property var modelData
                                    text: modelData.name + " ×"
                                    enabled: !studio.importing && !studio.busy
                                    Accessible.name: win.loc("Anhang entfernen", "Remove attachment", "Eki kaldır") + ": " + modelData.name
                                    onClicked: studio.removeAttachment(index)
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth:true
                        Chip {quiet:true;text:win.loc("Bild-Workflow","Image workflow","Görsel iş akışı")+" ▾";enabled:!chatImages.running&&!studio.busy;onClicked:chatImageModes.popup()}
                        Label {visible:!win.narrowControls;text:win.imageWorkflow;color:win.subdued;font.pixelSize:11}
                        Chip {quiet:true;text:win.loc("Bild hinzufügen","Add image","Görsel ekle");enabled:!chatImages.running&&!studio.busy&&chatImages.references.length<2;onClicked:chatImageReference.open()}
                        Item {Layout.fillWidth:true}
                        Label {text:win.imageStatus();color:win.subdued;Layout.minimumWidth:0;Layout.maximumWidth:310;Layout.fillWidth:true;elide:Text.ElideRight;font.pixelSize:11}
                    }
                    RowLayout {
                        visible:chatImages.references.length>0
                        Layout.fillWidth:true;Layout.preferredHeight:38
                        Repeater {
                            model:chatImages.references
                            RowLayout {
                                required property int index
                                required property var modelData
                                Image {source:modelData.url;Layout.preferredWidth:36;Layout.preferredHeight:36;fillMode:Image.PreserveAspectFit}
                                Chip {quiet:true;text:modelData.name+" ×";enabled:!chatImages.running;onClicked:chatImages.removeReference(index)}
                            }
                        }
                    }
                    TextArea {
                        id: composer
                        persistentSelection: true
                        selectByMouse: true
                        readOnly: studio.busy || chatImages.running || win.waitingForChatImageStop
                        Layout.fillWidth: true; Layout.fillHeight: true
                        color: win.fg; placeholderTextColor: win.subdued
                        placeholderText: win.loc("Schreibe eine Nachricht …", "Write a message …", "Bir mesaj yaz …")
                        text: studio.draft; onTextChanged: if (text !== studio.draft) studio.draft = text
                        wrapMode: TextEdit.Wrap; font.pixelSize: 15
                        background: Item {}
                        TextActions { id: composerActions; objectName: "composerTextMenu"; editor: composer; writable: !composer.readOnly }
                        RightClickMenu { target: composer; menu: composerActions }
                        Keys.priority: Keys.BeforeItem
                        Keys.onPressed: function(event) {
                            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                                return
                            if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) !== 0)
                                return
                            event.accepted = true
                            if (readOnly || studio.importing || event.isAutoRepeat)
                                return
                            if ((event.modifiers & Qt.ShiftModifier) !== 0) {
                                if (selectionStart !== selectionEnd)
                                    remove(selectionStart, selectionEnd)
                                insert(cursorPosition, "\n")
                            } else {
                                win.submit()
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 5
                        Chip { quiet: true; text: win.narrowControls ? "+" : win.loc("Anhängen", "Attach", "Dosya ekle"); Accessible.name: win.loc("Anhängen", "Attach", "Dosya ekle"); ToolTip.visible: hovered; ToolTip.text: Accessible.name; enabled: !studio.busy && !studio.importing && !chatImages.running && !win.waitingForChatImageStop; onClicked: attachmentFile.open() }
                        Chip { quiet: true; text: win.narrowControls ? "⚙" : win.loc("Einstellungen", "Settings", "Ayarlar"); Accessible.name: win.loc("Einstellungen", "Settings", "Ayarlar"); ToolTip.visible: hovered; ToolTip.text: Accessible.name; onClicked: settings.open() }
                        Chip {
                            quiet: true
                            text: studio.reasoning === "off" ? win.loc("Aus", "Off", "Kapalı") : studio.reasoning === "low" ?
                                  win.loc("Niedrig", "Low", "Düşük") : studio.reasoning === "medium" ? win.loc("Mittel", "Medium", "Orta") :
                                  studio.reasoning === "high" ? win.loc("Hoch", "High", "Yüksek") : win.loc("Auto", "Auto", "Otomatik")
                            onClicked: reasoningMenu.popup()
                        }
                        Item { Layout.fillWidth: true }
                        Label {
                            Layout.minimumWidth: 0; Layout.maximumWidth: 260; Layout.fillWidth: true
                            text: studio.importing ? win.loc("Dateien werden gelesen …", "Reading files …", "Dosyalar okunuyor …") :
                                (studio.status.startsWith("attachment") || studio.status === "contextTooSmall" || studio.status === "countingTokens" || studio.status === "modelNotReady" || studio.status === "externalServerActive" || studio.modelTransition) ? win.statusText() : studio.metrics || win.statusText()
                            color: win.subdued; font.pixelSize: 11; elide: Text.ElideRight
                        }
                        Chip {
                            objectName: "sendButton"
                            text: studio.busy || chatImages.running || win.waitingForChatImageStop ? win.loc("Stopp", "Stop", "Durdur") : "↑"
                            highlight: true
                            enabled: studio.busy || chatImages.running || win.waitingForChatImageStop || (!studio.importing && (chatImages.shouldGenerate(composer.text,win.imageWorkflow) || (studio.ready && (composer.text.trim().length > 0 || studio.attachments.length > 0))))
                            onClicked: {
                                if(chatImages.running) chatImages.cancel()
                                else if(win.waitingForChatImageStop) win.waitingForChatImageStop=false
                                else if(studio.busy) studio.cancel()
                                else win.submit()
                            }
                            Accessible.name: studio.busy ? win.loc("Stopp", "Stop", "Durdur") : win.loc("Senden", "Send", "Gönder")
                        }
                    }
                }
            }
        }
    }

    Menu {
        id: chatImageModes
        Repeater {
            model: [
                {key:"automatic",name:win.loc("Automatisch","Automatic","Otomatik")},
                {key:"create",name:win.loc("Text zu Bild","Text to image","Metinden görsel")},
                {key:"edit",name:win.loc("Bild bearbeiten","Edit image","Görsel düzenle")},
                {key:"multi",name:"Multi-Reference / Object Swap"},
                {key:"style",name:"Style Transfer"},
                {key:"upscale",name:"Upscale 4× (Foto)"},
                {key:"illustration",name:"Upscale 4× (Illustration)"}
            ]
            MenuItem {required property var modelData;text:modelData.name;checkable:true;checked:win.imageWorkflow===modelData.key;onTriggered:win.imageWorkflow=modelData.key}
        }
        MenuSeparator {}
        MenuItem {text:win.loc("Engine prüfen","Check engine","Motoru kontrol et");onTriggered:chatImages.refresh()}
        MenuItem {text:win.loc("Engine-Ordner kopieren","Copy engine folder","Motor klasörünü kopyala");onTriggered:studio.copy(chatImages.root)}
    }
    FileDialog {
        id:chatImageReference;title:win.loc("Referenzbild wählen","Choose reference image","Referans görsel seç")
        nameFilters:["Images (*.png *.jpg *.jpeg *.webp *.bmp *.tiff *.gif)"]
        onAccepted:chatImages.addReference(selectedFile)
    }
    FileDialog {
        id:chatImageSave
        property string imageId:""
        title:win.loc("PNG speichern","Save PNG","PNG kaydet")
        fileMode:FileDialog.SaveFile
        nameFilters:["PNG (*.png)"]
        defaultSuffix:"png"
        onAccepted:if(!chatImages.save(imageId,selectedFile)) printError.open()
    }
    Menu {
        id: languages
        MenuItem { text: "English"; checkable: true; checked: studio.language === "en"; onTriggered: studio.language = "en" }
        MenuItem { text: "Türkçe"; checkable: true; checked: studio.language === "tr"; onTriggered: studio.language = "tr" }
        MenuItem { text: "Deutsch"; checkable: true; checked: studio.language === "de"; onTriggered: studio.language = "de" }
    }
    Menu {
        id: reasoningMenu
        MenuItem { text: win.loc("Aus", "Off", "Kapalı"); onTriggered: studio.reasoning = "off" }
        MenuItem { text: win.loc("Auto", "Auto", "Otomatik"); onTriggered: studio.reasoning = "auto" }
        MenuItem { text: win.loc("Niedrig", "Low", "Düşük"); onTriggered: studio.reasoning = "low" }
        MenuItem { text: win.loc("Mittel", "Medium", "Orta"); onTriggered: studio.reasoning = "medium" }
        MenuItem { text: win.loc("Hoch", "High", "Yüksek"); onTriggered: studio.reasoning = "high" }
    }
    Menu {
        id: imageMenu
        MenuItem {
            text: win.loc("Modelle entdecken", "Discover models", "Modelleri keşfet")
            onTriggered: win.browsePictures(images.recipe)
        }
        MenuSeparator {}
        MenuItem { text: "FLUX.2 Klein 4B"; onTriggered: win.choosePicture("flux") }
        MenuItem { text: "FLUX.2 Klein 9B"; onTriggered: win.choosePicture("flux9") }
        MenuItem { text: "Z-Image Turbo"; onTriggered: win.choosePicture("zimage") }
        MenuItem { text: "Stable Diffusion XL"; onTriggered: win.choosePicture("sd") }
        MenuSeparator {}
        MenuItem { text: win.loc("Modell-Datei wählen …", "Choose model file …", "Model dosyası seç …"); onTriggered: { imageFile.slotName = "model"; imageFile.open() } }
        MenuItem { text: win.loc("Text-Encoder wählen …", "Choose text encoder …", "Metin kodlayıcıyı seç …"); enabled: images.recipe !== "sd"; onTriggered: { imageFile.slotName = "encoder"; imageFile.open() } }
        MenuItem { text: win.loc("VAE wählen …", "Choose VAE …", "VAE dosyasını seç …"); enabled: images.recipe !== "sd"; onTriggered: { imageFile.slotName = "vae"; imageFile.open() } }
    }
    Dialog {
        id: imageDiscover
        objectName: "imageDownloadDialog"
        anchors.centerIn: parent
        width: Math.min(win.width - 36, 680)
        height: Math.min(win.height - 36, 545)
        modal: true
        title: win.loc("Bildmodelle entdecken", "Discover image models", "Görsel modelleri keşfet")
        background: Glass { color: "#f51b2639" }
        footer: DialogButtonBox {
            background: Item {}
            Chip { text: win.loc("Schließen", "Close", "Kapat"); onClicked: imageDiscover.close() }
        }
        ColumnLayout {
            anchors.fill: parent; spacing: 8
            RowLayout {
                Layout.fillWidth: true
                TextField {
                    id: pictureQuery
                    Layout.fillWidth: true
                    color: win.fg
                    placeholderTextColor: win.subdued
                    placeholderText: win.loc("Bildmodelle auf Hugging Face suchen …", "Search image models on Hugging Face …", "Hugging Face'te görsel model ara …")
                    background: Glass { radius: 11; color: "#b2253249" }
                    onAccepted: win.submitPictureSearch()
                }
                Chip { text: win.loc("Suchen", "Search", "Ara"); onClicked: win.submitPictureSearch() }
            }
            ScrollView {
                Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: parent.width; spacing: 5
                    Label {
                        text: win.loc("Direkt installierbar", "Ready to install", "Kurulabilir")
                        color: win.mint; font.bold: true
                    }
                    Repeater {
                        model: win.imagePresets
                        delegate: RowLayout {
                            required property var modelData
                            property var bundle: win.bundleFor(modelData.key)
                            Layout.fillWidth: true
                            visible: win.matchesPicture(modelData, pictureQuery.text)
                            Chip {
                                Layout.fillWidth: true
                                text: parent.modelData.name
                                highlight: win.discoveryRecipe === parent.modelData.key
                                onClicked: win.discoveryRecipe = parent.modelData.key
                            }
                            Label {
                                color: win.subdued
                                text: parent.bundle.installed ? win.loc("Installiert", "Installed", "Yüklü") :
                                      (parent.bundle.total / 1000000000).toLocaleString(Qt.locale(studio.language), "f", 2) + " GB"
                            }
                        }
                    }
                    Label {
                        Layout.topMargin: 8
                        text: win.loc("Hugging Face · Live-Suche", "Hugging Face · live search", "Hugging Face · canlı arama")
                        color: win.mint; font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: pictureSearch.state === "searching" ? win.loc("Suche läuft …", "Searching …", "Aranıyor …") :
                              pictureSearch.state === "error" ? win.loc("Hugging Face ist gerade nicht erreichbar.", "Hugging Face cannot be reached.", "Hugging Face'e ulaşılamıyor.") :
                              pictureSearch.state === "results" && pictureSearch.items.length === 0 ? win.loc("Keine Ergebnisse. Versuch es mit einem kürzeren Namen.", "No results. Try a shorter name.", "Sonuç yok. Daha kısa bir ad dene.") :
                              win.loc("Weitere Modelle findest du über die Suche. Nicht jede Variante läuft mit der lokalen Bildengine.", "Search for more models. Not every variant works with the local image engine.", "Daha fazla model ara. Her varyant yerel görsel motoruyla çalışmaz.")
                        color: win.subdued
                    }
                    Repeater {
                        model: pictureSearch.items
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: parent.modelData.name; color: win.fg; elide: Text.ElideMiddle }
                            Chip {
                                text: parent.modelData.recipe ? win.loc("Auswählen", "Select", "Seç") : "Hugging Face ↗"
                                onClicked: {
                                    if (parent.modelData.recipe) win.discoveryRecipe = parent.modelData.recipe
                                    else Qt.openUrlExternally(parent.modelData.url)
                                }
                            }
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: win.edge }
            Label { text: win.presetFor(win.discoveryRecipe).name; font.bold: true; color: win.fg }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: win.subdued
                visible: win.discoveryRecipe === "flux9"
                text: win.loc("Nur nichtkommerziell. Für 16 GB VRAM ist diese Q4-Variante ein Test, keine Garantie.",
                    "Non-commercial only. Q4 is a candidate for 16 GB VRAM, not a guarantee.", "Yalnız ticari olmayan kullanım. Q4 için 16 GB VRAM garantisi yok.")
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: win.subdued
                text: win.discoveryBundle.running ? (win.discoveryBundle.received / 1000000000).toLocaleString(Qt.locale(studio.language), "f", 2) + " / " + (win.discoveryBundle.total / 1000000000).toLocaleString(Qt.locale(studio.language), "f", 2) + " GB"
                    : win.discoveryBundle.installed ? win.loc("Alle Dateien geprüft und installiert.", "All files are verified and installed.", "Tüm dosyalar doğrulandı ve yüklendi.")
                    : win.discoveryBundle.state === "error" ? win.loc("Download fehlgeschlagen. Fertige Dateien bleiben erhalten.", "Download failed. Completed files are kept.", "İndirme başarısız. Tamamlanan dosyalar tutulur.")
                    : win.discoveryBundle.state === "disk" ? win.loc("Nicht genug Speicher oder Ordner nicht nutzbar.", "Not enough space or folder unavailable.", "Yetersiz alan veya klasör kullanılamıyor.")
                    : (win.discoveryBundle.total / 1000000000).toLocaleString(Qt.locale(studio.language), "f", 2) + " GB"
            }
            ProgressBar { Layout.fillWidth: true; visible: win.discoveryBundle.running; from: 0; to: win.discoveryBundle.total; value: win.discoveryBundle.received }
            DownloadStats { transfer: win.discoveryBundle; active: win.discoveryBundle.running }
            RowLayout {
                Chip {
                    text: win.discoveryBundle.running ? win.loc("Abbrechen", "Cancel", "İptal et") :
                        win.discoveryBundle.installed ? win.loc("Modell nutzen", "Use model", "Modeli kullan") : win.loc("Herunterladen", "Download", "İndir")
                    enabled: !images.running && (!win.anyPictureDownload || win.discoveryBundle.running || win.discoveryBundle.installed)
                    highlight: true
                    onClicked: {
                        if (win.discoveryBundle.running) win.discoveryBundle.cancel()
                        else if (win.discoveryBundle.installed) { win.choosePicture(win.discoveryRecipe); imageDiscover.close() }
                        else win.discoveryBundle.install()
                    }
                }
                Chip {
                    visible: win.discoveryBundle.installed && !win.discoveryBundle.running
                    text: win.loc("Löschen", "Delete", "Sil"); enabled: !images.running
                    onClicked: { deletePicture.recipeToRemove = win.discoveryRecipe; deletePicture.open() }
                }
            }
        }
    }
    Dialog {
        id: deletePicture
        property string recipeToRemove
        anchors.centerIn: parent
        modal: true
        title: win.loc("Modell-Dateien endgültig löschen?", "Permanently delete model files?", "Model dosyaları kalıcı olarak silinsin mi?")
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: if (!images.running) win.bundleFor(recipeToRemove).remove()
    }
    FileDialog {
        id: imageFile
        options:FileDialog.DontUseNativeDialog
        property string slotName
        nameFilters: ["Model weights (*.gguf *.safetensors)"]
        onAccepted: images.select(slotName, selectedFile)
    }
    FileDialog {
        id: referenceFile
        options: FileDialog.DontUseNativeDialog
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp)"]
        onAccepted: images.selectReference(selectedFile)
    }
    FileDialog {
        id: printPdf
        options: FileDialog.DontUseNativeDialog
        fileMode: FileDialog.SaveFile
        nameFilters: ["PDF (*.pdf)"]
        defaultSuffix: "pdf"
        onAccepted: if (!(printAI.currentIndex===2 ? images.savePrint(selectedFile,true) : images.startAIPrint(selectedFile,true,printAI.currentIndex===0?"illustration":"photo"))) printError.open()
    }
    FileDialog {
        id: printPng
        options: FileDialog.DontUseNativeDialog
        fileMode: FileDialog.SaveFile
        nameFilters: ["PNG (*.png)"]
        defaultSuffix: "png"
        onAccepted: if (!(printAI.currentIndex===2 ? images.savePrint(selectedFile,false) : images.startAIPrint(selectedFile,false,printAI.currentIndex===0?"illustration":"photo"))) printError.open()
    }
    Dialog {
        id: printError
        title: win.loc("Druckexport fehlgeschlagen", "Print export failed", "Yazdırma dışa aktarma başarısız")
        modal: true; standardButtons: Dialog.Ok
    }
    FileDialog {
        id: saveImage
        options:FileDialog.DontUseNativeDialog
        fileMode: FileDialog.SaveFile
        nameFilters: ["PNG image (*.png)"]
        defaultSuffix: "png"
        onAccepted: images.save(selectedFile)
    }
    function architectureKind(data) {
        return data.topology || (data.topologyHint ? win.loc("MoE-Hinweis", "MoE hint", "MoE işareti")
            : data.architecture ? data.architecture : win.loc("Architektur offen", "Architecture unconfirmed", "Mimari belirsiz"))
    }
    function architectureTone(data) {
        return data.topology === "MoE" ? "#70e8f4" : data.topology === "Dense" ? "#c4a4ff" : "#f1ca79"
    }
    function architectureLabel(data) {
        let label = architectureKind(data)
        if (data.experts > 0) label += " · " + (data.activeExperts > 0 ? data.activeExperts + "/" : "") + data.experts + " " +
            (data.activeExperts > 0 ? win.loc("aktive Experten", "active experts", "etkin uzman") : win.loc("Experten", "experts", "uzman"))
        if (data.declaredParameters > 0 && data.declaredActiveParameters > 0)
            label += " · " + (data.declaredParameters/1e9).toLocaleString(Qt.locale(studio.language),"f",1) + "B / " +
                (data.declaredActiveParameters/1e9).toLocaleString(Qt.locale(studio.language),"f",1) + "B " +
                win.loc("aktiv (Name)", "active (name)", "etkin (ad)")
        else if (data.topologyHint && !data.topology)
            label += " · " + win.loc("laut Modellname", "from model name", "model adına göre")
        return label
    }
    component ArchitectureBadge: Rectangle {
        objectName:"architectureBadge"
        required property var metadata
        property color tint: win.architectureTone(metadata)
        implicitWidth: badgeLabel.implicitWidth+14
        implicitHeight: badgeLabel.implicitHeight+8
        radius:5
        color:Qt.rgba(tint.r,tint.g,tint.b,0.12)
        border.color:Qt.rgba(tint.r,tint.g,tint.b,0.65)
        border.width:1
        Label {
            id:badgeLabel
            anchors.centerIn:parent
            text:win.architectureKind(parent.metadata)
            color:parent.tint; font.pixelSize:11; font.bold:true
        }
    }
    function fitLabel(fit) {
        switch(fit) {
        case "optimal": return win.loc("Optimal","Optimal","Uygun")
        case "light": return win.loc("Leicht","Light","Hafif")
        case "tight": return win.loc("Knapp","Tight","Sınırlı")
        case "oversized": return win.loc("Zu groß","Too large","Çok büyük")
        default: return win.loc("Unbekannt","Unknown","Bilinmiyor")
        }
    }
    function fitTone(fit) {
        return fit==="optimal" || fit==="light" ? "#85efad" : fit==="tight" ? "#f1ca79" :
               fit==="oversized" ? "#ff969e" : "#b0bacb"
    }
    component FitBadge: Rectangle {
        objectName:"ramFitBadge"
        property string fit: ""
        property color tint:win.fitTone(fit)
        implicitWidth:fitText.implicitWidth+14
        implicitHeight:fitText.implicitHeight+8
        radius:5
        color:Qt.rgba(tint.r,tint.g,tint.b,0.12)
        border.color:Qt.rgba(tint.r,tint.g,tint.b,0.65)
        border.width:1
        Label {
            id:fitText
            anchors.centerIn:parent
            text:"RAM: "+win.fitLabel(parent.fit)
            color:parent.tint; font.pixelSize:11; font.bold:true
        }
        Accessible.name:win.loc("RAM-Schätzung: ","RAM estimate: ","RAM tahmini: ")+win.fitLabel(fit)
    }
    function adviceNumber(value) { return Number(value).toLocaleString(Qt.locale(studio.language),"f",value < 3 ? 1 : 0) }
    function adviceGib(value) { return Number(value).toLocaleString(Qt.locale(studio.language),"f",1) }
    function adviceWord(level) {
        return level===1 ? loc("flüssig","smooth","akıcı") : level===2 ? loc("brauchbar","usable","kullanılabilir")
             : level===3 ? loc("langsam","slow","yavaş") : level===4 ? loc("passt voraussichtlich nicht","probably does not fit","muhtemelen sığmaz") : ""
    }
    function adviceTone(level) { return ["#b0bacb","#85efad","#f1ca79","#ffa866","#ff969e"][level] || "#b0bacb" }
    function adviceVerdict(a) {
        const mark=["?","●","◐","◔","✕"][a.level] || "?"
        return mark+" "+(a.level>0 ? loc("Auf deinem Gerät: ","On your device: ","Cihazında: ")+adviceWord(a.level)
            : loc("Noch keine verlässliche Schätzung","No reliable estimate yet","Henüz güvenilir tahmin yok"))
    }
    function adviceSpeed(a) {
        if (!(a.high>0)) return ""
        const low=adviceNumber(a.low), high=adviceNumber(a.high)
        return loc("ca. ","approx. ","yaklaşık ")+(low===high?low:low+"–"+high)+loc(" Tok/s"," tok/s"," tok/sn")
    }
    function adviceBasis(a) {
        if (a.level===4) return loc("Zu wenig Speicher; keine Geschwindigkeit berechnet.","Not enough memory; no speed calculated.","Bellek yetersiz; hız hesaplanmadı.")
        if (a.basis===1) return loc("Genau dieses Modell wurde auf gleicher Hardware gemessen: ","This exact model was measured on the same hardware: ","Tam olarak bu model aynı donanımda ölçüldü: ")+adviceGib(a.measured)+loc(" Tok/s."," tok/s."," tok/sn.")
        if (!(a.high>0)) return a.coarse>0 ? loc("Keine passende Messung. Grobe Einordnung: eher ","No matching measurement. Rough category: probably ","Uygun ölçüm yok. Kaba değerlendirme: muhtemelen ")+adviceWord(a.coarse)+"."
            : loc("Keine passende Messung für diese Kombination.","No matching measurement for this combination.","Bu kombinasyon için uygun ölçüm yok.")
        return (a.basis===2 ? loc("Hochrechnung aus Messungen mit gleicher Grafikkarte","Estimate from measurements with the same graphics card","Aynı ekran kartındaki ölçümlerden tahmin")
            : loc("Hochrechnung aus Messungen auf ähnlicher Hardware","Estimate from measurements on similar hardware","Benzer donanımdaki ölçümlerden tahmin"))
            +" · "+(a.confidence===2 ? loc("mittlere Sicherheit","medium confidence","orta güven") : loc("geringe Sicherheit","low confidence","düşük güven"))
    }
    function adviceMemory(a) {
        if (!(a.need>0)) return ""
        const kind=a.mode===2 ? "VRAM" : a.mode===3 ? "RAM + VRAM" : "RAM", k=Math.round(a.context/1024)+"k"
        let text=loc("Speicher: ca. ","Memory: approx. ","Bellek: yaklaşık ")+adviceGib(a.need)
            +(a.available>0 ? " / "+adviceGib(a.available)+" GiB "+kind : " GiB")
            +" · "+loc("davon Kontext ","including context ","bağlam payı ")+"("+k+") "+adviceGib(a.kv)+" GiB"
        const where=a.mode===1 ? "CPU" : a.mode===2 ? "GPU" : a.mode===4 ? loc("integrierte GPU","integrated GPU","tümleşik GPU")
            : a.mode===3 ? "GPU + CPU ("+loc("ca. ","approx. ","yaklaşık ")+Math.round(a.gpuShare*100)+" % GPU)" : ""
        return text+(where && a.level!==4 ? "\n"+loc("Läuft voraussichtlich auf: ","Expected to run on: ","Beklenen çalışma: ")+where : "")
    }
    function adviceNotes(a) {
        const out=[], add=function(bit,text) { if (a.notes & bit) out.push("• "+text) }
        add(1,loc("Noch keine Variante gewählt; gerechnet mit Q4_K_M.","No variant selected yet; calculated for Q4_K_M.","Henüz varyant seçilmedi; Q4_K_M ile hesaplandı."))
        add(2,loc("Architektur unbekannt; als Dense gerechnet. Ein MoE-Modell wäre schneller.","Architecture unknown; calculated as dense. A MoE model would be faster.","Mimari bilinmiyor; Dense olarak hesaplandı. MoE modeli daha hızlı olur."))
        add(4,loc("Modellgröße aus Dateigröße und Quantisierung abgeleitet.","Model size derived from file size and quantization.","Model boyutu, dosya boyutu ve nicemlemeden türetildi."))
        add(8,loc("Name und Dateigröße widersprechen sich; die Dateigröße zählt.","Name and file size disagree; the file size is used.","Ad ve dosya boyutu çelişiyor; dosya boyutu esas alındı."))
        add(16,loc("MoE ohne Angabe der aktiven Gewichte; deshalb keine Tok/s.","MoE without a stated number of active weights, so no tok/s.","Etkin ağırlık sayısı belirtilmeyen MoE; bu yüzden tok/sn yok."))
        if (a.moe && a.active>0) out.push("• "+loc("MoE: alle Gewichte belegen Speicher (","MoE: all weights occupy memory (","MoE: tüm ağırlıklar bellek kullanır (")+adviceGib(a.params)+"B); "
            +loc("je Token aktiv: ","active per token: ","token başına etkin: ")+adviceGib(a.active)+"B.")
        add(32,loc("Speicher wird knapp; andere Apps können das Modell ausbremsen.","Memory will be tight; other apps can slow the model down.","Bellek sınırda; diğer uygulamalar modeli yavaşlatabilir."))
        add(64,loc("Die Engine hat noch keine GPU bestätigt; ohne GPU-Engine läuft das Modell auf der CPU.","The engine has not confirmed a GPU yet; without a GPU engine the model runs on the CPU.","Motor henüz GPU doğrulamadı; GPU motoru olmadan model CPU üzerinde çalışır."))
        add(128,loc("Für diese Hardware liegt keine Vergleichsmessung vor.","There is no comparison measurement for this hardware.","Bu donanım için karşılaştırma ölçümü yok."))
        add(256,loc("RAM-Takt und Kanäle sind nicht bekannt und ändern das Tempo stark.","RAM speed and channels are unknown and change the speed considerably.","RAM hızı ve kanal sayısı bilinmiyor; hızı önemli ölçüde değiştirir."))
        add(512,loc("Je voller der Kontext, desto langsamer. Der untere Wert gilt für vollen Kontext.","The fuller the context, the slower. The lower value applies to a full context.","Bağlam doldukça yavaşlar. Alt değer dolu bağlam içindir."))
        out.push("• "+loc("Kontextbedarf aus der Modellgröße geschätzt. Hitze, Akkubetrieb und andere Apps sind nicht eingerechnet.","Context memory estimated from model size. Heat, battery mode and other apps are not included.","Bağlam belleği model boyutundan tahmin edildi. Isı, pil modu ve diğer uygulamalar dâhil değildir."))
        return out.join("\n")
    }
    function adviceTested(t) { return t.device+" · "+t.model+" · "+adviceGib(t.tps)+loc(" Tok/s"," tok/s"," tok/sn") }
    component AdvisorCard: Rectangle {
        id:advisorCard
        objectName:"advisorCard"
        required property var metadata
        property bool compact:false
        property bool expanded:false
        property var accel:presentation.acceleration
        property int engineState:accel.state==="enumerated" ? (accel.gpu ? 1 : 2) : 0
        // gpuName: re-evaluate when the local GPU query finishes.
        property var advice:(catalog.gpuName, catalog.advice(metadata,studio.contextSize,engineState))
        property color tint:win.adviceTone(advice.level)
        implicitHeight:advisorColumn.implicitHeight+16
        radius:8
        color:Qt.rgba(tint.r,tint.g,tint.b,0.08)
        border.color:Qt.rgba(tint.r,tint.g,tint.b,0.4); border.width:1
        Accessible.name:win.adviceVerdict(advice)+" "+win.adviceSpeed(advice)
        ColumnLayout {
            id:advisorColumn
            anchors { left:parent.left; right:parent.right; top:parent.top; margins:8 }
            spacing:3
            RowLayout {
                Layout.fillWidth:true
                Label { objectName:"adviceVerdict"; Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true; color:advisorCard.tint; text:win.adviceVerdict(advisorCard.advice) }
                Label { objectName:"adviceSpeed"; font.bold:true; color:win.fg; text:win.adviceSpeed(advisorCard.advice); visible:text.length>0 }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:11; color:win.subdued; text:win.adviceBasis(advisorCard.advice) }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:11; color:win.subdued; visible:!advisorCard.compact && text.length>0; text:win.adviceMemory(advisorCard.advice) }
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:11; color:win.subdued
                visible:!advisorCard.compact && !advisorCard.expanded && advisorCard.advice.level!==4 && advisorCard.advice.tested.length>0
                text:visible ? win.loc("Zum Vergleich gemessen: ","Measured for comparison: ","Karşılaştırma için ölçülen: ")+win.adviceTested(advisorCard.advice.tested[0]) : ""
            }
            Chip {
                objectName:"adviceDetails"; quiet:true; visible:!advisorCard.compact
                text:advisorCard.expanded ? win.loc("Weniger anzeigen","Show less","Daha az göster") : win.loc("Vergleichsmessungen und Annahmen","Comparison measurements and assumptions","Karşılaştırma ölçümleri ve varsayımlar")
                onClicked:advisorCard.expanded=!advisorCard.expanded
            }
            Repeater {
                model:advisorCard.expanded ? advisorCard.advice.tested : []
                delegate: ColumnLayout {
                    id:testedRow
                    required property var modelData
                    Layout.fillWidth:true; spacing:1
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:11; color:win.fg; text:win.adviceTested(testedRow.modelData) }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:10; color:win.subdued; textFormat:Text.PlainText
                        text:testedRow.modelData.backend+" · "+win.loc("128 Tokens erzeugt, kurzer Kontext","128 tokens generated, short context","128 token üretildi, kısa bağlam")
                            +(testedRow.modelData.build ? " · llama.cpp "+testedRow.modelData.build : "")+" · "
                            +(testedRow.modelData.sourceState ? win.loc("Quelle, Stand ","source as of ","kaynak tarihi ") : "")+testedRow.modelData.date
                    }
                    Chip { quiet:true; text:win.loc("Quelle öffnen ↗","Open source ↗","Kaynağı aç ↗"); onClicked:Qt.openUrlExternally(testedRow.modelData.url) }
                }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:11; color:win.subdued; visible:advisorCard.expanded; text:visible ? win.adviceNotes(advisorCard.advice) : "" }
        }
    }
    Menu {
        id: modelMenu
        objectName:"textModelMenu"
        width: Math.min(540,win.width-36)
        Instantiator {
            model: catalog.installed
            delegate: MenuItem {
                required property var modelData
                id: modelChoice
                text: modelData.name
                indicator: Item { implicitWidth:0; implicitHeight:0 }
                contentItem:ColumnLayout {
                    spacing:4
                    RowLayout {
                        Layout.fillWidth:true
                        Label {
                            objectName:"installedModelName"
                            Layout.fillWidth:true; color:win.fg; font.bold:true
                            wrapMode:Text.WrapAnywhere; maximumLineCount:2; elide:Text.ElideRight
                            text:modelData.name
                        }
                        Label { text:"✓"; visible:modelChoice.checked; color:win.mint; font.bold:true }
                    }
                    RowLayout {
                        Layout.fillWidth:true; spacing:7
                        ArchitectureBadge { metadata:modelData }
                        FitBadge { fit:modelData.fit || "" }
                        Label {
                            Layout.fillWidth:true; elide:Text.ElideRight; color:win.subdued
                            text:modelData.architecture && (modelData.topology || modelData.topologyHint) ? modelData.architecture : ""
                        }
                    }
                }

                checkable: true
                checked: studio.modelPath === modelData.localPath
                enabled: !studio.busy && !studio.modelTransition
                onTriggered: catalog.use(modelData.localPath)
            }
            onObjectAdded: (index, item) => modelMenu.insertItem(index, item)
            onObjectRemoved: (index, item) => modelMenu.removeItem(item)
        }
        MenuSeparator { visible: catalog.installed.length > 0 }
        MenuItem {
            text: win.loc("Modelle entdecken", "Discover models", "Modelleri keşfet")
            onTriggered: { discovery.open(); discovery.openTab(studio.area === "coding" ? 1 : 0) }
        }
        MenuItem {
            text: win.loc("Modellspeicher …", "Model storage …", "Model depolama …")
            onTriggered: Qt.callLater(function(){ modelStorageDialog.open() })
        }
        MenuItem {
            objectName:"openLocalFileAction"
            text: win.loc("Lokale GGUF-Datei öffnen …", "Open local GGUF …", "Yerel GGUF aç …")
            enabled: !studio.modelTransition && !studio.busy
            onTriggered: Qt.callLater(function(){ modelFile.open() })
        }
        MenuItem {
            objectName: "runtimeEngineAction"
            text: win.loc("llama.cpp Engine …","llama.cpp engine …","llama.cpp motoru …")
            onTriggered: Qt.callLater(function(){ runtimeDialog.open() })
        }
        MenuItem {
            objectName:"checkLocalServerAction"
            text:win.loc("Lokalen Server prüfen","Check local server","Yerel sunucuyu denetle")
            enabled:!studio.busy && !studio.modelTransition
            onTriggered:Qt.callLater(function(){ serverCheck.open(); studio.probe() })
        }
    }
    FileDialog {
        id: runtimeFile
        title: win.loc("Vorhandenen llama-server wählen","Choose existing llama-server","Mevcut llama-server seç")
        options: FileDialog.DontUseNativeDialog | FileDialog.ReadOnly
        onAccepted: runtimeDialog.notice=studio.selectRuntime(selectedFile)?"":win.loc("Bitte eine ausführbare llama-server-Datei wählen.","Choose an executable llama-server file.","Çalıştırılabilir llama-server dosyası seçin.")
    }
    Dialog {
        id: runtimeDialog
        objectName: "runtimeEngineDialog"
        anchors.centerIn: parent
        width: Math.min(540,win.width-24); height: Math.min(win.height-32, runtimeContent.implicitHeight+76)
        title: win.loc("Lokale llama.cpp Engine","Local llama.cpp engine","Yerel llama.cpp motoru")
        modal: true; standardButtons: Dialog.Close
        property string notice: ""
        ScrollView {
            anchors.fill: parent; clip:true; contentWidth:availableWidth
            ColumnLayout {
                id: runtimeContent; width:parent.width; spacing: 10
                Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:studio.runtimePath.length?win.mint:win.subdued; text:studio.runtimePath.length?win.loc("Engine gefunden","Engine detected","Motor bulundu"):win.loc("Keine llama.cpp Engine gefunden. Wähle eine vorhandene Engine oder installiere die offizielle CPU-Version.","No llama.cpp engine found. Select an existing engine or install the official CPU version.","llama.cpp motoru bulunamadı. Mevcut motoru seçin veya resmi CPU sürümünü kurun.") }
                Label { objectName: "runtimeConfigError"; Layout.fillWidth:true; visible:studio.runtimeConfigError.length>0; wrapMode:Text.WrapAnywhere; color:"#ffb676"; textFormat:Text.PlainText; text:win.loc("HIKMETGAH_LLAMA_SERVER zeigt auf keine ausführbare Datei: ","HIKMETGAH_LLAMA_SERVER is not an executable file: ","HIKMETGAH_LLAMA_SERVER çalıştırılabilir bir dosya değil: ")+studio.runtimeConfigError }
                Label { objectName: "runtimeDetectedPath"; Layout.fillWidth:true; visible:studio.runtimePath.length>0; wrapMode:Text.WrapAnywhere; color:win.subdued; text:studio.runtimePath }
                Button { objectName:"runtimeSelectButton"; Layout.fillWidth:true; enabled:!studio.ownsServer&&!studio.busy&&!studio.modelTransition&&!studio.runtimeInstalling; text:win.loc("Vorhandene Engine auswählen","Choose existing engine","Mevcut motoru seç");onClicked:runtimeFile.open() }
                Button { objectName:"runtimeResetButton"; Layout.fillWidth:true; enabled:!studio.ownsServer&&!studio.busy&&!studio.modelTransition&&!studio.runtimeInstalling; text:win.loc("Automatisch erkennen","Detect automatically","Otomatik algıla");onClicked:studio.resetRuntime() }
                Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:win.loc("Die Installation lädt nur die geprüfte llama.cpp CPU-Engine von GitHub. Modelle und Chats bleiben unverändert. Eine vorhandene GPU-Engine wird nicht ersetzt.","Installation downloads only the verified llama.cpp CPU engine from GitHub. Models and chats remain untouched. Existing GPU engines are not replaced.","Kurulum yalnızca doğrulanmış llama.cpp CPU motorunu GitHub'dan indirir. Modeller ve sohbetler korunur; mevcut GPU motoru değiştirilmez.") }
                Button { objectName:"runtimeInstallButton"; Layout.fillWidth:true; visible:studio.runtimePath.length===0&&studio.runtimeConfigError.length===0; enabled:!studio.runtimeInstalling&&!studio.ownsServer&&!studio.busy&&!studio.modelTransition; text:win.loc("CPU-Engine herunterladen und installieren","Download and install CPU engine","CPU motorunu indir ve kur");onClicked:studio.installRuntime() }
                ProgressBar { Layout.fillWidth:true; visible:studio.runtimeInstalling; indeterminate:true }
                Button { visible:studio.runtimeInstalling; Layout.fillWidth:true; text:win.loc("Abbrechen","Cancel","İptal");onClicked:studio.cancelRuntimeInstall() }
                Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:studio.runtimeInstallStatus==="installing"?win.loc("Engine wird installiert …","Installing engine …","Motor kuruluyor …"):studio.runtimeInstallStatus==="ready"?win.loc("Engine bereit. Du kannst dein Modell starten.","Engine ready. You can start your model.","Motor hazır. Modelinizi başlatabilirsiniz."):studio.runtimeInstallStatus==="failed"?win.loc("Installation fehlgeschlagen. Prüfe die Meldung.","Installation failed. Check the message.","Kurulum başarısız. Mesajı kontrol edin."):studio.runtimeInstallStatus==="cancelled"?win.loc("Abgebrochen","Cancelled","İptal edildi"):"" }
                Label { Layout.fillWidth:true; visible:studio.runtimeInstallLog.length>0; wrapMode:Text.WrapAnywhere; color:win.subdued; font.pixelSize:11; text:studio.runtimeInstallLog }
                Label { Layout.fillWidth:true; visible:runtimeDialog.notice.length>0; wrapMode:Text.Wrap; color:"#ffb676"; text:runtimeDialog.notice }
            }
        }
    }
    FolderDialog {
        id: textModelFolder
        title: win.loc("Ordner für Sprachmodelle wählen","Choose language-model folder","Dil modeli klasörünü seç")
        onAccepted: modelStorageDialog.notice = catalog.setDownloadDirectory(selectedFolder) ? "" : win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.")
    }
    FolderDialog {
        id: audioModelFolder
        title: win.loc("Ordner für Audiomodelle wählen","Choose audio-model folder","Ses modeli klasörünü seç")
        onAccepted: modelStorageDialog.notice = audioEngine.setDownloadDirectory(selectedFolder) ? "" : win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.")
    }
    FolderDialog {
        id: imageModelFolder
        title: win.loc("Ordner für die lokale Bildengine wählen","Choose folder for local image engine","Yerel görsel motoru klasörünü seç")
        onAccepted: imageModelsDialog.notice = chatImages.setDownloadDirectory(selectedFolder) ? "" : win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.")
    }
    Dialog {
        id: modelStorageDialog
        objectName: "modelStorageDialog"
        anchors.centerIn: parent
        width: Math.min(620,win.width-40)
        height: Math.min(win.height-32, modelStorageContent.implicitHeight+100)
        modal: true
        title: win.loc("Modellspeicher","Model storage","Model depolama")
        standardButtons: Dialog.Close
        property string notice: ""
        ScrollView {
            id: modelStorageScroll
            anchors.fill:parent; clip:true; contentWidth:availableWidth
            ColumnLayout {
                id:modelStorageContent
                width:modelStorageScroll.availableWidth
                 spacing: 10
            Label { text: win.loc("Sprachmodelle","Language models","Dil modelleri"); font.bold:true }
            Label { Layout.fillWidth:true; wrapMode:Text.WrapAnywhere; text:catalog.downloadDirectory; color:win.fg }
            RowLayout {
                Button { text:win.loc("Ordner wählen","Choose folder","Klasör seç"); enabled:catalog.state!=="downloading"; onClicked:textModelFolder.open() }
                Button { text:win.loc("Standard","Default","Varsayılan"); enabled:catalog.state!=="downloading"; onClicked:if(!catalog.resetDownloadDirectory()) modelStorageDialog.notice=win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.") }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:win.loc("Vorhandene Sprachmodelle bleiben am bisherigen Ort verfügbar. Neue Downloads verwenden den gewählten Ordner.","Existing language models stay available in their old locations. New downloads use the selected folder.","Mevcut dil modelleri eski konumlarında kalır. Yeni indirmeler seçili klasörü kullanır.") }
            Label { text:win.loc("Audiomodelle","Audio models","Ses modelleri"); font.bold:true }
            Label { Layout.fillWidth:true; wrapMode:Text.WrapAnywhere; text:audioEngine.downloadDirectory; color:win.fg }
            RowLayout {
                Button { text:win.loc("Ordner wählen","Choose folder","Klasör seç"); enabled:!audioEngine.busy; onClicked:audioModelFolder.open() }
                Button { text:win.loc("Standard","Default","Varsayılan"); enabled:!audioEngine.busy; onClicked:if(!audioEngine.resetDownloadDirectory()) modelStorageDialog.notice=win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.") }
            }
            Button { text:win.loc("Bildmodelle und Speicherort","Image models and storage","Görsel modelleri ve depolama"); onClicked:{modelStorageDialog.close();imageModelsDialog.open()} }
            Label { visible:modelStorageDialog.notice.length>0; Layout.fillWidth:true; wrapMode:Text.Wrap; text:modelStorageDialog.notice; color:"#ffb676" }
            }
        }
    }
    Dialog {
        id: imageModelsDialog
        objectName: "imageModelsDialog"
        anchors.centerIn: parent
        width: Math.min(660,win.width-40)
        height: Math.min(win.height-32, imageModelsContent.implicitHeight+100)
        modal:true
        title:win.loc("Bildmodelle","Image models","Görsel modelleri")
        standardButtons:Dialog.Close
        property string notice:""
        onOpened:chatImages.refresh()
        ScrollView {
            id: imageModelsScroll
            anchors.fill:parent; clip:true; contentWidth:availableWidth
            ColumnLayout {
                id:imageModelsContent
                width:imageModelsScroll.availableWidth
                spacing:9
            Label { text:"FLUX.2 Klein 4B · Q4"; font.bold:true; font.pixelSize:18; color:win.fg }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:win.loc("Erstellen, Bearbeiten, Multi-Reference und Style Transfer · 5,29 GB Modellpaket + ComfyUI/Python/PyTorch.","Create, edit, multi-reference and style transfer · 5.29 GB model bundle + ComfyUI/Python/PyTorch.","Oluşturma, düzenleme, çoklu referans ve stil aktarımı · 5,29 GB model paketi + ComfyUI/Python/PyTorch.") }
            Label { text:chatImages.available ? win.loc("✓ Installiert","✓ Installed","✓ Yüklü") : win.loc("Nicht installiert","Not installed","Yüklü değil"); color:chatImages.available?win.mint:win.subdued }
            Label { Layout.fillWidth:true; wrapMode:Text.WrapAnywhere; text:chatImages.root; color:win.fg }
            RowLayout {
                Chip { text:win.loc("Ordner wählen","Choose folder","Klasör seç"); enabled:!chatImages.installing&&!chatImages.running; onClicked:imageModelFolder.open() }
                Chip { text:win.loc("Standard","Default","Varsayılan"); enabled:!chatImages.installing&&!chatImages.running; onClicked:if(!chatImages.resetDownloadDirectory()) imageModelsDialog.notice=win.loc("Ordner konnte nicht übernommen werden.","Could not use folder.","Klasör kullanılamadı.") }
                Chip { text:win.loc("Prüfen","Check","Kontrol et"); onClicked:chatImages.refresh() }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:win.loc("Der gewählte Ordner enthält die Bildmodelle und lokale Engine im Unterordner ComfyUI. Bestehende Daten bleiben unverändert.","The chosen folder contains the image models and local engine in a ComfyUI subfolder. Existing data remains unchanged.","Seçilen klasör ComfyUI alt klasöründe modelleri ve yerel motoru içerir. Mevcut veriler korunur.") }
            ComboBox { id:imageBackend; visible:!chatImages.available; enabled:!chatImages.installing; Layout.fillWidth:true; model:[win.loc("CPU (langsam, kompatibel)","CPU (slow, compatible)","CPU (yavaş, uyumlu)"),win.loc("GPU (passender PyTorch-Index nötig)","GPU (matching PyTorch index required)","GPU (uygun PyTorch dizini gerekli)")] }
            TextField { id:torchIndex; visible:imageBackend.visible&&imageBackend.currentIndex===1; enabled:!chatImages.installing; Layout.fillWidth:true; placeholderText:"https://download.pytorch.org/whl/…"; selectByMouse:true }
            Label { visible:!chatImages.available; Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; text:win.loc("Mindestens 12 GB freier Speicher nötig; CPU-Bilder können sehr langsam sein. Download erfolgt nur nach deinem Klick.","At least 12 GB free space required; CPU images can be very slow. Download starts only after you click.","En az 12 GB boş alan önerilir; CPU görselleri çok yavaş olabilir. İndirme tıklamadan başlamaz.") }
            RowLayout {
                Chip { objectName:"imageSetupDownloadButton";highlight:true;text:win.loc("Herunterladen und einrichten","Download and set up","İndir ve kur"); visible:!chatImages.available&&!chatImages.installing; enabled:!chatImages.running; onClicked:chatImages.install(imageBackend.currentIndex===0?"cpu":"gpu",torchIndex.text.trim()) }
                Chip { text:win.loc("Abbrechen","Cancel","İptal"); visible:chatImages.installing; onClicked:chatImages.cancelInstall() }
                Chip { text:win.loc("Zurück zum Chat","Back to chat","Sohbete dön"); visible:chatImages.available; onClicked:imageModelsDialog.close() }
            }
            ProgressBar { Layout.fillWidth:true; visible:chatImages.installing; indeterminate:true }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:chatImages.setupStatus.length>0; color:chatImages.setupStatus==="failed"?"#ffb676":win.subdued
                text:chatImages.setupStatus==="downloading"?win.loc("Einrichtung läuft. Details unten.","Setup running. Details below.","Kurulum sürüyor. Ayrıntılar aşağıda.")
                    :chatImages.setupStatus==="ready"?win.loc("Bildmodell ist bereit.","Image model ready.","Görsel modeli hazır.")
                    :chatImages.setupStatus==="cancelled"?win.loc("Abgebrochen","Cancelled","İptal edildi")
                    :win.loc("Einrichtung fehlgeschlagen. Details unten.","Setup failed. Details below.","Kurulum başarısız. Ayrıntılar aşağıda.")
            }
            ScrollView {
                Layout.fillWidth:true; Layout.preferredHeight:100; visible:chatImages.setupLog.length>0
                TextArea { text:chatImages.setupLog; readOnly:true; wrapMode:TextEdit.Wrap; font.pixelSize:11; selectByMouse:true; onTextChanged:cursorPosition=length }
            }
            Label { visible:imageModelsDialog.notice.length>0; Layout.fillWidth:true; wrapMode:Text.Wrap; text:imageModelsDialog.notice; color:"#ffb676" }
            }
        }
    }
    Dialog {
        id: discovery
        onOpened: presentation.probeAcceleration()
        objectName: "modelDiscovery"
        property int activeTab: 0
        property bool localTab: activeTab === 3
        function openTab(index) {
            activeTab = index
            deleteNotice.text = ""
            if (index < 2) catalog.recommend(index === 1)
            else if (index === 2) catalog.search(searchField.text, false)
        }
        anchors.centerIn: parent
        width: Math.min(win.width - 36, 670)
        height: Math.min(win.height - 36, 520)
        modal: true
        title: win.loc("Modelle entdecken", "Discover models", "Modelleri keşfet")
        background: Glass { color: "#f51b2639" }
        footer: DialogButtonBox {
            background: Item {}
            Chip { text: win.loc("Schließen", "Close", "Kapat"); onClicked: discovery.close() }
        }
        ColumnLayout {
            anchors.fill: parent
            Label {
                Layout.fillWidth: true; color: win.subdued; wrapMode: Text.Wrap
                text: catalog.cpuName + " · " + catalog.cpuThreads + " " + win.loc("logische CPUs", "logical CPUs", "mantıksal CPU") + "\n" + catalog.ramGiB.toLocaleString(Qt.locale(studio.language), "f", 1) + " GiB RAM · "
                      + win.loc("Einschätzung für ", "Estimates for ", "Tahmin bağlamı: ") + Math.round(studio.contextSize/1024) + "k "
                      + win.loc("Kontext, nur auf diesem Gerät berechnet.", "context, calculated only on this device.", "yalnızca bu cihazda hesaplanır.") + "\nGPU: " + (catalog.gpuName || catalog.gpuInfo || win.loc("Nicht erkannt", "Not detected", "Algılanmadı"))
            }
            RowLayout {
                Layout.fillWidth:true
                Label {
                    objectName:"accelerationStatus"
                    Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; font.pixelSize:11
                    property var a:presentation.acceleration
                    text:"NPU: " + (a.hardwareNpu || win.loc("Nicht erkannt","Not detected","Algılanmadı"))
                         + "\n" + win.loc("Engine-Geräte: ","Engine devices: ","Motor aygıtları: ")
                         + (a.state==="checking" ? win.loc("Prüfe …","Checking …","Kontrol ediliyor …")
                            : a.state==="missing" ? win.loc("llama-server fehlt","llama-server missing","llama-server bulunamadı")
                            : a.state==="enumerated" ? (a.gpu || a.npu ? ((a.gpu?"GPU ":"")+(a.npu?"NPU":"")) :
                                a.listed ? win.loc("Andere Geräte gemeldet","Other devices reported","Diğer aygıtlar bildirildi") :
                                win.loc("Keine Beschleuniger gemeldet","No accelerators reported","Hızlandırıcı bildirilmedi"))
                            : win.loc("Nicht bestätigt","Not confirmed","Doğrulanmadı"))
                         + " · " + win.loc("Kein Modell-Rechentest","No model compute test","Model hesaplama testi yok")
                         + (a.lastChecked ? "\n" + win.loc("Zuletzt geprüft", "Last checked", "Son kontrol") + " " +
                                Qt.formatDateTime(new Date(a.lastChecked),"HH:mm:ss") + " · #" + a.checkNumber : "")
                }
                Chip { quiet:true; text:presentation.acceleration.state==="checking" ? win.loc("Prüft …","Checking …","Kontrol ediliyor …") : win.loc("Erneut prüfen","Check again","Tekrar kontrol et")
                    enabled:presentation.acceleration.state!=="checking"; onClicked:presentation.probeAcceleration() }
            }
            RowLayout {
                objectName: "modelDiscoveryTabs"
                Layout.fillWidth: true
                Chip { text: win.loc("Empfohlen", "Recommended", "Önerilen"); highlight: discovery.activeTab === 0; onClicked: discovery.openTab(0) }
                Chip { text: "Coding"; highlight: discovery.activeTab === 1; onClicked: discovery.openTab(1) }
                Chip { text: "Hugging Face"; highlight: discovery.activeTab === 2; onClicked: discovery.openTab(2) }
                Chip { text: win.loc("Installiert", "Installed", "Yüklü"); highlight: discovery.localTab; onClicked: discovery.openTab(3) }
                Item { Layout.fillWidth: true }
                Chip { text:win.loc("Speicherort","Storage","Depolama"); enabled:catalog.state!=="downloading"; onClicked:{discovery.close();modelStorageDialog.open()} }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: discovery.activeTab === 2
                TextField {
                    id: searchField
                    persistentSelection: true
                    selectByMouse: true
                    Layout.fillWidth: true
                    placeholderText: win.loc("Hugging Face durchsuchen …", "Search Hugging Face …", "Hugging Face'te ara …")
                    color: win.fg
                    placeholderTextColor: win.subdued
                    background: Glass { radius: 11; color: "#b2253249" }
                    onAccepted: catalog.search(text, false)
                    TextActions { id: searchActions; editor: searchField; writable: true }
                    RightClickMenu { target: searchField; menu: searchActions }
                }
                Chip { text: win.loc("Suchen", "Search", "Ara"); onClicked: catalog.search(searchField.text, false) }

            }
            RowLayout {
                visible: discovery.activeTab < 2
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true; color: win.subdued; wrapMode: Text.Wrap
                    text: discovery.activeTab === 1 ? win.loc("Passende Modelle für Code, Skripte und Fehlersuche.", "Compatible models for code, scripts and debugging.", "Kod, betik ve hata ayıklamaya uygun modeller.")
                        : win.loc("Live-Empfehlungen verschiedener Anbieter für deinen RAM.", "Live recommendations from different publishers based on your RAM.", "RAM’e göre farklı yayıncılardan canlı öneriler.")
                }
                Chip { text: win.loc("Aktualisieren", "Refresh", "Yenile"); enabled: catalog.state !== "searching" && catalog.state !== "downloading"; onClicked: catalog.recommend(discovery.activeTab === 1) }
            }
            Label { id: deleteNotice; visible: text.length > 0; color: win.subdued; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label {
                visible: discovery.localTab && catalog.installed.length === 0
                text: win.loc("Keine lokal installierten Modelle gefunden.", "No installed models found.", "Yerel model bulunamadı.")
                color: win.subdued; Layout.fillWidth: true
            }
            ProgressBar { Layout.fillWidth: true; visible: catalog.state === "downloading"; from: 0; to: catalog.total; value: catalog.received }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                visible: ["downloading", "error", "disk", "already", "saved"].indexOf(catalog.state) >= 0
                text: catalog.state === "downloading" ? (catalog.received / 1000000000).toFixed(2) + " / " + (catalog.total / 1000000000).toFixed(2) + " GB"
                    : catalog.state === "disk" ? win.loc("Ordner nicht erreichbar oder zu wenig freier Speicher.", "Folder unavailable or not enough disk space.", "Klasör kullanılamıyor veya yeterli boş alan yok.")
                    : catalog.state === "error" ? win.loc("Hugging Face-Anfrage oder Download fehlgeschlagen.", "Hugging Face request or download failed.", "Hugging Face isteği veya indirme başarısız.")
                    : win.loc("Das Modell ist lokal verfügbar.", "The model is available locally.", "Model yerelde kullanılabilir.")
            }
            Label {
                Layout.fillWidth: true
                color: win.subdued
                visible: !discovery.localTab && (catalog.state === "searching" || ((catalog.state === "results" || catalog.state === "files") && catalog.items.length === 0))
                text: catalog.state === "searching" ? win.loc("Suche läuft …", "Searching …", "Aranıyor …") :
                    (discovery.activeTab < 2
                        ? win.loc("Keine passenden Empfehlungen für die RAM-Schätzung gefunden. Suche manuell über Hugging Face.", "No recommendations fit the RAM estimate. Search Hugging Face manually.", "RAM tahminine uygun öneri yok. Hugging Face üzerinden arayın.")
                        : win.loc("Keine vollständigen Textmodelle gefunden.", "No complete text models found.", "Tam metin modeli bulunamadı."))
            }
            DownloadStats { transfer: catalog; active: catalog.state === "downloading" }
            Chip { visible: catalog.state === "downloading"; text: win.loc("Download abbrechen", "Cancel download", "İndirmeyi iptal et"); onClicked: catalog.cancel() }
            ListView {
                Layout.fillHeight: true; Layout.fillWidth: true; clip: true
                model: discovery.localTab ? catalog.installed : catalog.items
                spacing: 6
                delegate: ColumnLayout {
                    id: discovered
                    required property var modelData
                    required property int index
                    width: ListView.view.width; spacing: 5
                    RowLayout {
                    Layout.fillWidth: true; spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        Label { Layout.fillWidth: true; elide: Text.ElideMiddle; text: discovered.modelData.name; color: win.fg }
                        RowLayout {
                            Layout.fillWidth:true; spacing:6
                            ArchitectureBadge { metadata:discovered.modelData; Layout.alignment:Qt.AlignTop }
                            Label {
                                Layout.fillWidth:true; wrapMode:Text.Wrap; color:win.subdued; font.pixelSize:11
                                property string kind:win.architectureKind(discovered.modelData)
                                property string details:win.architectureLabel(discovered.modelData).substring(kind.length).replace(/^ · /,"")
                                text:details + (discovered.modelData.architecture ? (details ? " · " : "") + discovered.modelData.architecture : "")
                                visible:text.length>0
                            }
                        }
                        Label {
                            Layout.fillWidth:true; wrapMode:Text.Wrap; font.pixelSize:10; color:win.subdued
                            visible:!!presentation.acceleration.hardwareNpu
                            property string evidence:presentation.npuEvidence(discovered.modelData)
                            text:evidence==="validated" ? win.loc("NPU: Upstream getestet · lokal ungeprüft","NPU: upstream tested · locally untested","NPU: üst projede test edildi · yerelde test edilmedi")
                                 : evidence==="repo" ? win.loc("NPU: Q4_K_M im Upstream-Test · Variante wählen","NPU: Q4_K_M tested upstream · choose variant","NPU: Q4_K_M üst projede test edildi · varyant seç")
                                 : win.loc("NPU: Modell nicht bestätigt","NPU: model unconfirmed","NPU: model doğrulanmadı")
                        }
                    }
                    ColumnLayout {
                        spacing:3; Layout.alignment:Qt.AlignVCenter
                        Label {
                            color:win.subdued; font.pixelSize:11
                            Layout.alignment:Qt.AlignRight
                            text:discovered.modelData.bytes ? (discovered.modelData.bytes/1000000000).toLocaleString(Qt.locale(studio.language),"f",2)+" GB"
                                + (discovered.modelData.count>1?" · "+discovered.modelData.count+" "+win.loc("Dateien","files","dosya"):"")
                                + (discovery.localTab && !discovered.modelData.removable?" · "+win.loc("Extern","External","Harici"):"") : ""
                            visible:text.length>0
                        }
                        FitBadge {
                            Layout.alignment:Qt.AlignRight
                            fit:discovered.modelData.fit || ""
                            visible:discovery.localTab
                        }
                    }
                    Chip {
                        text: discovered.modelData.localPath ? win.loc("Lokal nutzen", "Use local", "Yerelden kullan") : discovered.modelData.file ?
                              win.loc("Laden", "Download", "İndir") : win.loc("Varianten", "Variants", "Varyantlar")
                        enabled: catalog.state !== "downloading" && (!discovered.modelData.localPath || (!studio.modelTransition && !studio.busy))
                        onClicked: discovered.modelData.localPath ? catalog.use(discovered.modelData.localPath)
                            : discovered.modelData.file ? catalog.download(discovered.index)
                            : catalog.files(discovered.modelData.repo, discovered.modelData.revision)
                    }
                    Chip {
                        visible: discovery.localTab && !!discovered.modelData.removable
                        enabled: !studio.ownsServer && !studio.busy && catalog.state !== "downloading"
                        text: win.loc("Löschen", "Delete", "Sil")
                        onClicked: { removeModel.modelPath = discovered.modelData.localPath; removeModel.modelLabel = discovered.modelData.name; removeModel.open() }
                    }
                    }
                    AdvisorCard {
                        Layout.fillWidth: true; Layout.bottomMargin: 8
                        visible: !discovery.localTab
                        metadata: discovered.modelData
                        compact: !discovered.modelData.file
                    }
                }
            }
        }
    }
    Dialog {
        id: removeModel
        property string modelPath
        property string modelLabel
        anchors.centerIn: parent
        modal: true
        title: win.loc("Modell endgültig löschen?", "Permanently delete this model?", "Model kalıcı olarak silinsin mi?")
        standardButtons: Dialog.Yes | Dialog.No
        Label {
            width: 310; wrapMode: Text.Wrap
            text: removeModel.modelLabel + "\n" + win.loc("Alle Modellteile werden ohne Papierkorb gelöscht. Chats bleiben erhalten.",
                          "All model parts are permanently deleted. Chats are kept.",
                          "Tüm model parçaları kalıcı olarak silinir. Sohbetler kalır.")
        }
        onAccepted: {
            if (catalog.remove(modelPath)) {
                studio.forgetModel(modelPath)
                deleteNotice.text = win.loc("Modell gelöscht.", "Model deleted.", "Model silindi.")
            } else deleteNotice.text = win.loc("Modell konnte nicht vollständig gelöscht werden.", "The model could not be fully deleted.", "Model tamamen silinemedi.")
        }
    }
    property string previewText: ""
    property string previewLanguage: ""
    function staticPreview() {
        previewDialog.source = presentation.preview(previewText,previewLanguage)
        previewDialog.open()
    }
    Connections {
        target:presentation
        function onWebPreviewFailed() { win.staticPreview() }
    }
    Dialog {
        id: previewDialog
        property url source
        anchors.centerIn:parent; modal:true
        width:Math.min(win.width-40,900); height:Math.min(win.height-40,650)
        title:win.loc("Offline-Vorschau · statisch","Offline preview · static","Çevrimdışı önizleme · statik")
        standardButtons:Dialog.Close
        ColumnLayout {
            anchors.fill:parent
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:win.loc("Animierte Vorschau nicht verfügbar. Statische Offline-Vorschau ohne JavaScript oder externe Ressourcen.","Animated preview unavailable. Static offline preview with no JavaScript or external resources.","Animasyonlu önizleme kullanılamıyor. JavaScript veya harici kaynak içermeyen statik çevrimdışı önizleme.") }
            ScrollView {
                Layout.fillWidth:true; Layout.fillHeight:true
                Image { source:previewDialog.source; cache:false; fillMode:Image.PreserveAspectFit }
            }
            Label { visible:previewDialog.source.toString()===""; text:win.loc("Vorschau nicht verfügbar","Preview unavailable","Önizleme kullanılamıyor") }
        }
    }
    Dialog {
        id: hardwareDialog
        property var sample: ({})
        anchors.centerIn:parent; modal:true
        title:win.loc("Hardware-Monitor","Hardware monitor","Donanım izleme")
        standardButtons:Dialog.Close
        onOpened:sample=presentation.hardware()
        Timer { interval:2000; repeat:true; running:hardwareDialog.opened; onTriggered:hardwareDialog.sample=presentation.hardware() }
        ColumnLayout {
            Label { text:win.loc("Arbeitsspeicher (ca.)","Memory (approx.)","Bellek (yaklaşık)") + ": " + (hardwareDialog.sample.ramTotal===undefined ? "—" : hardwareDialog.sample.ramUsed.toFixed(1)+" / "+hardwareDialog.sample.ramTotal.toFixed(1)+" GiB") }
            ProgressBar { Layout.fillWidth:true; from:0; to:hardwareDialog.sample.ramTotal || 1; value:hardwareDialog.sample.ramUsed || 0 }
            Label { text:"GPU: " + (hardwareDialog.sample.gpu===undefined ? win.loc("Nicht verfügbar","Unavailable","Kullanılamıyor") : hardwareDialog.sample.gpu+" %") }
            Label { text:"CPU: " + (hardwareDialog.sample.cpuTemp===undefined ? win.loc("Temperatur nicht verfügbar","Temperature unavailable","Sıcaklık kullanılamıyor") : hardwareDialog.sample.cpuTemp.toFixed(1)+" °C") }
        }
    }
    FileDialog {
        id:exportReply; options:FileDialog.DontUseNativeDialog; property string replyText
        title:win.loc("Antwort exportieren","Export reply","Yanıtı dışa aktar")
        fileMode:FileDialog.SaveFile
        nameFilters:["Markdown (*.md)","Text (*.txt)"]; defaultSuffix:"md"
        onAccepted:studio.exportReply(selectedFile,replyText)
    }
    Dialog {
        id:serverCheck
        objectName:"serverCheckDialog"
        anchors.centerIn:parent; modal:true
        width:Math.min(win.width-40,390)
        title:win.loc("Lokalen Server prüfen","Check local server","Yerel sunucuyu denetle")
        standardButtons:Dialog.Close
        ColumnLayout {
            anchors.fill:parent
            Label { text: "127.0.0.1:" + studio.port; color:win.subdued }
            Label {
                objectName:"serverCheckStatus"
                Layout.fillWidth:true; wrapMode:Text.Wrap
                color:studio.ready ? win.mint : win.fg
                text:studio.checkingServer ? win.loc("Verbindung wird geprüft …","Checking connection …","Bağlantı denetleniyor …") :
                    studio.ready ? win.loc("Lokaler Server ist erreichbar.","Local server is reachable.","Yerel sunucu erişilebilir.") :
                    win.loc("Kein erreichbarer lokaler Modellserver.","No reachable local model server.","Erişilebilir yerel model sunucusu yok.")
            }
            Chip { text:win.loc("Erneut prüfen","Check again","Tekrar denetle"); enabled:!studio.checkingServer; onClicked:studio.probe() }
        }
    }
    FileDialog {
        id: modelFile
        objectName:"localModelFileDialog"
        options:FileDialog.DontUseNativeDialog | FileDialog.ReadOnly
        title: win.loc("GGUF-Modell auswählen", "Choose a GGUF model", "GGUF modelini seç")
        nameFilters: ["GGUF (*.gguf)"]
        onAccepted: studio.useModel(selectedFile)
    }
    FileDialog {
        id: attachmentFile
        options:FileDialog.DontUseNativeDialog
        title: win.loc("Datei anhängen", "Attach a file", "Dosya ekle")
        fileMode: FileDialog.OpenFiles
        onAccepted: studio.attachFiles(selectedFiles)
    }
    Dialog {
        id: removeChat
        anchors.centerIn: parent
        property string chatId
        modal: true
        title: win.loc("Chat endgültig löschen?", "Permanently delete this chat?", "Sohbet kalıcı olarak silinsin mi?")
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: studio.deleteChat(chatId)
    }
    Connections {
        target: nativeUpdater
        function onChanged() {
            if (nativeUpdater.state === "available" && !updateDialog.visible)
                updateDialog.open()
        }
    }
    Dialog {
        id: updateDialog
        objectName: "updateDialog"
        anchors.centerIn: parent
        modal: true
        width: Math.min(420, win.width - 32)
        title: win.loc("Hikmetgâh-Updates", "Hikmetgâh updates", "Hikmetgâh güncellemeleri")
        closePolicy: Popup.NoAutoClose
        ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: win.fg
                text: {
                    switch (nativeUpdater.state) {
                    case "checking": return win.loc("Suche nach Updates …", "Checking for updates …", "Güncellemeler aranıyor …")
                    case "current": return win.loc("Du hast die neueste verfügbare Linux-Version.", "You have the latest available Linux version.", "En güncel Linux sürümüne sahipsin.")
                    case "available": return win.loc("Neue Version verfügbar: ", "New version available: ", "Yeni sürüm mevcut: ") + nativeUpdater.version
                    case "download": return win.loc("Lade das geprüfte GitHub-Paket herunter …", "Downloading the GitHub release …", "GitHub paketi indiriliyor …")
                    case "verify": return win.loc("Prüfe das Update …", "Verifying update …", "Güncelleme doğrulanıyor …")
                    case "installing": return win.loc("Baue und prüfe das Update. Bitte warte.", "Building and testing the update. Please wait.", "Güncelleme derleniyor ve test ediliyor. Lütfen bekle.")
                    case "installed": return win.loc("Update installiert. Starte die App neu.", "Update installed. Restart the app.", "Güncelleme yüklendi. Uygulamayı yeniden başlat.")
                    case "pythonMissing": return win.loc("Zum sicheren Entpacken wird Python 3 benötigt.", "Python 3 is required for safe extraction.", "Güvenli açma için Python 3 gerekli.")
                    case "checksumError":
                    case "archiveError": return win.loc("Prüfung fehlgeschlagen. Nichts wurde installiert.", "Verification failed. Nothing was installed.", "Doğrulama başarısız. Hiçbir şey yüklenmedi.")
                    case "installError": return win.loc("Installation fehlgeschlagen. Die bisherige App bleibt erhalten.", "Installation failed. The existing app is retained.", "Kurulum başarısız. Mevcut uygulama korundu.")
                    case "networkError": return win.loc("Keine Verbindung zu GitHub oder ungültige Release-Daten.", "Unable to contact GitHub or invalid release data.", "GitHub bağlantısı kurulamadı veya sürüm verileri geçersiz.")
                    default: return win.loc("Nach Updates suchen", "Check for updates", "Güncellemeleri denetle")
                    }
                }
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; color: win.subdued
                visible: nativeUpdater.state === "available"
                text: nativeUpdater.nativeInstalled
                      ? win.loc("Modelle, Chats und Einstellungen bleiben erhalten.", "Models, chats and settings are retained.", "Modeller, sohbetler ve ayarlar korunur.")
                      : win.loc("Nur native Installationen können direkt aktualisiert werden.", "Only native installations can be updated directly.", "Yalnızca yerel kurulumlar doğrudan güncellenebilir.")
            }
            ProgressBar {
                Layout.fillWidth: true; indeterminate: true
                visible: ["checking", "download", "verify", "installing"].indexOf(nativeUpdater.state) >= 0
            }
            RowLayout {
                Button {
                    text: win.loc("Installieren", "Install", "Yükle")
                    visible: nativeUpdater.state === "available" && nativeUpdater.nativeInstalled
                    onClicked: nativeUpdater.install()
                }
                Button {
                    text: win.loc("Jetzt neu starten", "Restart now", "Şimdi yeniden başlat")
                    visible: nativeUpdater.state === "installed"
                    enabled: !studio.busy && !images.running && !audioEngine.busy
                    onClicked: nativeUpdater.restart()
                }
                Button {
                    text: win.loc("Schließen", "Close", "Kapat")
                    enabled: ["download", "verify", "installing"].indexOf(nativeUpdater.state) < 0
                    onClicked: updateDialog.close()
                }
            }
        }
    }
    Dialog {
        id: settings
        anchors.centerIn: parent
        modal: true
        title: win.loc("Modelleinstellungen", "Model settings", "Model ayarları")
        standardButtons: Dialog.Close
        ColumnLayout {
            spacing: 10
            GridLayout {
                columns: 2
                Label { text: win.loc("Lokaler Server-Port", "Local server port", "Yerel sunucu bağlantı noktası") }
                SpinBox { from: 1024; to: 65535; value: studio.port; editable: true; enabled: !studio.ownsServer && !studio.busy; onValueModified: studio.port = value }
                Label { text: win.loc("Kontextgröße beim Modellstart", "Context size at model startup", "Başlangıç bağlamı") }
                SpinBox { from: 1024; to: 131072; stepSize: 1024; value: studio.contextSize; editable: true; enabled: !studio.ownsServer && !studio.busy; onValueModified: studio.contextSize = value }
                Label { text: win.loc("Maximale Antwortlänge", "Maximum output tokens", "En fazla yanıt jetonu") }
                ComboBox {
                    property var limits:[0,512,1024,2048,4096,8192,16384,32768]
                    model:limits.map(function(n){return n===0 ? win.loc("Automatisch","Automatic","Otomatik") : String(n)})
                    currentIndex:Math.max(0,limits.indexOf(studio.maxOutput))
                    enabled:!studio.busy
                    onActivated:studio.maxOutput=limits[currentIndex]
                }
            }
            CheckBox {
                objectName: "automaticUpdateCheck"
                text: win.loc("Beim Start nach Updates suchen", "Check for updates at startup", "Başlangıçta güncellemeleri denetle")
                checked: nativeUpdater.automatic
                onClicked: nativeUpdater.automatic = checked
            }
            Button {
                objectName: "manualUpdateCheck"
                text: win.loc("Nach Updates suchen", "Check for updates", "Güncellemeleri denetle")
                onClicked: { settings.close(); updateDialog.open(); nativeUpdater.check() }
            }
            CheckBox { text: win.loc("Bewegung reduzieren", "Reduce motion", "Hareketi azalt"); checked: win.reducedMotion; onToggled: win.reducedMotion = checked }
        }
    }
}
