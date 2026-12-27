#include "chatimage.h"
#include "updater.h"
#include "desktop.h"
#include "catalog.h"
#include "imageengine.h"
#include "picturebundle.h"
#include "audioengine.h"
#include "videoengine.h"
#include "wanengine.h"
#include "presentation.h"
#include <QClipboard>
#include <QDataStream>
#include <QDir>
#include <QColor>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QStorageInfo>
#include <QFileInfo>
#include <QtTest>
#include <iostream>

#define CHECK(expr) do { if (!(expr)) { std::cerr << "Input test failed at line " << __LINE__ << ": " #expr << '\n'; return 1; } } while (false)

static bool waitUntil(const std::function<bool()> &condition) {
    for (int i = 0; i < 180 && !condition(); ++i) QTest::qWait(10);
    return condition();
}
static QPoint centerOf(QQuickItem *item) {
    return item->mapToScene(QPointF(item->width()/2, item->height()/2)).toPoint();
}

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    QTemporaryDir tmp;
    CHECK(tmp.isValid());
    qputenv("HIKMETGAH_LINUX_DATA_DIR", tmp.path().toUtf8());
    if (app.arguments().contains("--acceleration-ui")) {
        CHECK(QDir().mkpath(tmp.filePath("models")));
        for (const auto &entry: QList<QPair<QString,QByteArray>>{{"DeepSeek-V4-Pro-Qwen3.5-4B-Long-Model-Name-Q4_K_M.gguf","qwen35"},{"fixture-moe.gguf","qwen3moe"},{"fixture-30B-A3B.gguf","generic"}}) {
            QFile f(tmp.filePath("models/"+entry.first)); CHECK(f.open(QIODevice::WriteOnly));
            QDataStream d(&f); d.setByteOrder(QDataStream::LittleEndian);
            d.writeRawData("GGUF",4); d<<quint32(3)<<quint64(0)<<quint64(1);
            const QByteArray key("general.architecture");
            d<<quint64(key.size()); d.writeRawData(key.constData(),key.size());
            d<<quint32(8)<<quint64(entry.second.size()); d.writeRawData(entry.second.constData(),entry.second.size());
            CHECK(d.status()==QDataStream::Ok);
        }
    }
    QTcpServer server;
    CHECK(server.listen(QHostAddress::LocalHost));
    int completions = 0;
    QObject::connect(&server, &QTcpServer::newConnection, &app, [&] {
        auto *socket = server.nextPendingConnection();
        auto request = std::make_shared<QByteArray>();
        socket->setParent(&server);
        QObject::connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [socket, request, &completions] {
            *request += socket->readAll();
            const auto idx = request->indexOf("\r\n\r\n");
            if (idx < 0) return;
            QByteArray body = "{}";
            QByteArray type = "application/json";
            if (request->startsWith("GET /v1/models ")) body = R"({"data":[{"id":"fixture"}]})";
            else if (request->startsWith("POST /v1/chat/completions ")) {
                int bytes = -1;
                for (auto line : request->left(idx).split('\n'))
                    if (line.toLower().startsWith("content-length:")) bytes = line.mid(15).trimmed().toInt();
                if (bytes < 0 || request->size() < idx + 4 + bytes) return;
                ++completions;
                body = "data: {\"choices\":[{\"delta\":{\"content\":\"OK\"}}]}\n\ndata: [DONE]\n\n";
                type = "text/event-stream";
            }
            auto finish = [socket, body, type] {
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: " + type
                    + "\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            };
            if (type=="text/event-stream" && QCoreApplication::arguments().contains("--animation-ui"))
                QTimer::singleShot(650,socket,finish);
            else finish();
        });
    });
    Desktop studio; ChatImage chatImages; QObject::connect(&chatImages,&ChatImage::completed,&studio,&Desktop::appendImageResult); Catalog catalog; ImageEngine images; AudioEngine audio; VideoEngine video; WanEngine wan; PictureBundle wanBundle("wan");
    QObject::connect(&wanBundle,&PictureBundle::selected,&wan,&WanEngine::selectWeight);
    QObject::connect(&wanBundle,&PictureBundle::removed,&wan,&WanEngine::clearWeights); Presentation presentation;
    studio.setMaxOutput(4096);
    PictureBundle flux("flux"), flux9("flux9"), z("zimage"), sdxl("sd");
    PictureSearch pictureSearch;
    studio.setPort(server.serverPort());
    NativeUpdater updater;
    QQmlApplicationEngine ui;
    ui.rootContext()->setContextProperty("nativeUpdater", &updater);
    ui.rootContext()->setContextProperty("studio", &studio);
    ui.rootContext()->setContextProperty("chatImages",&chatImages);
    ui.rootContext()->setContextProperty("audioEngine", &audio);
    ui.rootContext()->setContextProperty("videoEngine", &video);
    ui.rootContext()->setContextProperty("wanGenerator",&wan);ui.rootContext()->setContextProperty("wanModels",&wanBundle);
    ui.rootContext()->setContextProperty("presentation", &presentation);
    ui.rootContext()->setContextProperty("catalog", &catalog);
    ui.rootContext()->setContextProperty("images", &images);
    ui.rootContext()->setContextProperty("fluxBundle", &flux);
    ui.rootContext()->setContextProperty("flux9Bundle", &flux9);
    ui.rootContext()->setContextProperty("zBundle", &z);
    ui.rootContext()->setContextProperty("sdxlBundle", &sdxl);
    ui.rootContext()->setContextProperty("pictureSearch", &pictureSearch);
    ui.load(QUrl("qrc:/app/Main.qml"));
    CHECK(ui.rootObjects().size() == 1);
    auto *win = qobject_cast<QQuickWindow *>(ui.rootObjects().first());
    CHECK(win && QTest::qWaitForWindowExposed(win));
    auto *menu = win->findChild<QObject *>("composerTextMenu");
    CHECK(menu);
    auto *editor = qobject_cast<QQuickItem *>(menu->property("editor").value<QObject *>());
    CHECK(editor && editor->width() > 0 && editor->height() > 0);
    CHECK(waitUntil([&]{return studio.ready();}));
    if(app.arguments().contains("--tiling-ui")) {
        auto item = [&](const char *name){return win->findChild<QQuickItem *>(name);};
        auto *panel = item("sidebarPanel"), *main = item("mainColumn"), *toggle = item("sidebarToggleButton"), *close = item("sidebarCloseButton"), *tabs = item("workspaceTabs"), *chat = item("chatWorkspace"), *coding = item("codingWorkspace"), *audioTab = item("audioWorkspace");
        auto *select = item("textModelMenuButton"), *imageButton = item("imageModelsButton"), *power=item("modelPowerButton"), *send=item("sendButton");
        CHECK(panel&&main&&toggle&&close&&tabs&&chat&&coding&&audioTab&&select&&imageButton&&power&&send);
        auto fits = [&](QQuickItem *x){const auto r=x->mapRectToScene(QRectF(0,0,x->width(),x->height())); return x->isVisible() && r.left()>=-1 && r.right()<=win->width()+1 && r.top()>=-1 && r.bottom()<=win->height()+1 && r.width()>0 && r.height()>0;};
        CHECK(panel->isVisible());
        CHECK(fits(chat)&&fits(coding)&&fits(audioTab));
        CHECK(chat->width()<90&&coding->width()<90&&audioTab->width()<90);
        QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(close));
        CHECK(waitUntil([&]{return !panel->isVisible();}));
        QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(toggle));
        CHECK(waitUntil([&]{return panel->isVisible();}));
        for (int w : {621,450}) {
            win->resize(w,750);
            CHECK(waitUntil([&]{return win->width()==w&&!panel->isVisible();}));
            QTest::qWait(100);
            CHECK(fits(toggle)&&fits(select)&&fits(imageButton)&&fits(power)&&fits(editor)&&fits(send));
            const auto before=main->width();
            QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(toggle));
            CHECK(waitUntil([&]{return panel->isVisible();}));
            CHECK(qAbs(main->width()-before)<1&&fits(close)&&fits(chat)&&fits(coding)&&fits(audioTab));
            QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(close));
            CHECK(waitUntil([&]{return !panel->isVisible();}));
        }
        win->resize(1000,700);
        CHECK(waitUntil([&]{return panel->isVisible();}));
        return 0;
    }
    if(app.arguments().contains("--runtime-ui")) {
        auto *action=win->findChild<QObject *>("runtimeEngineAction"), *dialog=win->findChild<QObject *>("runtimeEngineDialog");
        CHECK(action&&dialog);
        CHECK(QFile::exists(":/install-engines.sh")&&QFile::exists(":/packaging/build-llama-runtime.sh"));
        CHECK(QMetaObject::invokeMethod(action,"triggered"));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        QFile local(tmp.filePath("llama-server"));CHECK(local.open(QIODevice::WriteOnly));local.write("#!/bin/sh\nexit 0\n");local.close();
        CHECK(local.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
        CHECK(studio.selectRuntime(QUrl::fromLocalFile(local.fileName())));
        CHECK(studio.runtimePath()==local.fileName());
        auto *label=win->findChild<QObject *>("runtimeDetectedPath");CHECK(label&&label->property("text").toString()==local.fileName());
        CHECK(!studio.selectRuntime(QUrl("https://example.invalid/llama-server")));
        Desktop restored;CHECK(restored.runtimePath()==local.fileName());
        auto *install=win->findChild<QObject *>("runtimeInstallButton");CHECK(install&&!install->property("visible").toBool());
        studio.resetRuntime();CHECK(studio.runtimePath()!=local.fileName());
        return 0;
    }
    if(app.arguments().contains("--model-storage-ui")){
        auto *button=win->findChild<QQuickItem *>("imageModelsButton");
        auto *dialog=win->findChild<QObject *>("imageModelsDialog");
        CHECK(button&&button->isVisible()&&dialog);
        QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(button));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        CHECK(!chatImages.available()&&!chatImages.installing());
        CHECK(QMetaObject::invokeMethod(dialog,"close"));
        studio.setDraft("Erstelle ein Bild eines Tigers");
        CHECK(QMetaObject::invokeMethod(win,"submit"));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        CHECK(studio.draft()=="Erstelle ein Bild eines Tigers"&&completions==0&&!chatImages.installing());
        CHECK(QMetaObject::invokeMethod(dialog,"close"));
        CHECK(QDir().mkpath(tmp.filePath("custom text")));
        CHECK(QDir().mkpath(tmp.filePath("custom audio")));
        CHECK(QDir().mkpath(tmp.filePath("custom image")));
        CHECK(QDir().mkpath(tmp.filePath("models")));
        QFile old(tmp.filePath("models/keep.gguf"));CHECK(old.open(QIODevice::WriteOnly));CHECK(old.write("GGUFfixture")==11);old.close();
        CHECK(catalog.setDownloadDirectory(QUrl::fromLocalFile(tmp.filePath("custom text"))));
        CHECK(audio.setDownloadDirectory(QUrl::fromLocalFile(tmp.filePath("custom audio"))));
        CHECK(chatImages.setDownloadDirectory(QUrl::fromLocalFile(tmp.filePath("custom image"))));
        CHECK(catalog.installed().size()==1&&QFileInfo(old).exists());
        CHECK(!catalog.setDownloadDirectory(QUrl("https://example.invalid")));
        CHECK(!chatImages.setDownloadDirectory(QUrl::fromLocalFile(tmp.filePath("not-mounted"))));
        Catalog reloadedCatalog;AudioEngine reloadedAudio;ChatImage reloadedImage;
        CHECK(reloadedCatalog.downloadDirectory()==tmp.filePath("custom text"));
        CHECK(reloadedAudio.downloadDirectory()==tmp.filePath("custom audio"));
        CHECK(reloadedImage.root()==tmp.filePath("custom image/ComfyUI"));
        CHECK(QDir().mkpath(reloadedImage.root()));
        CHECK(!reloadedImage.install("cpu","")&&reloadedImage.setupStatus()=="failed");
        CHECK(QFileInfo(reloadedImage.root()).isDir());
        CHECK(reloadedCatalog.resetDownloadDirectory()&&reloadedAudio.resetDownloadDirectory()&&reloadedImage.resetDownloadDirectory());
        CHECK(reloadedCatalog.downloadDirectory()==tmp.filePath("models")&&reloadedAudio.downloadDirectory()==tmp.filePath("audio-models")&&reloadedImage.root()==tmp.filePath("ComfyUI"));
        QFile setupScript(":/packaging/setup-comfyui.sh");CHECK(setupScript.open(QIODevice::ReadOnly));CHECK(setupScript.readAll().contains("sha256sum --strict -c"));
        CHECK(QMetaObject::invokeMethod(dialog,"open"));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        const auto screenshot=qEnvironmentVariable("HIKMETGAH_TEST_SCREENSHOT");
        if(!screenshot.isEmpty()) {QTest::qWait(300);CHECK(win->grabWindow().save(screenshot));}
        return 0;
    }
    if(app.arguments().contains("--setup-cancel-ui")){
        const auto fixtureRoot=qEnvironmentVariable("HIKMETGAH_SETUP_TEST_ROOT");
        CHECK(!fixtureRoot.isEmpty());
        QTemporaryDir downloadRoot(QDir(fixtureRoot).filePath("comfy-test-XXXXXX"));
        CHECK(downloadRoot.isValid());
        CHECK(QStorageInfo(downloadRoot.path()).bytesAvailable()>=12LL*1000*1000*1000);
        const auto bin=downloadRoot.filePath("bin");CHECK(QDir().mkpath(bin));
        QFile gitFixture(QDir(bin).filePath("git"));CHECK(gitFixture.open(QIODevice::WriteOnly));
        gitFixture.write("#!/bin/sh\necho 'fixture-git-started'\nsleep 30\n");gitFixture.close();
        CHECK(gitFixture.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
        qputenv("PATH",bin.toUtf8()+":"+qgetenv("PATH"));
        CHECK(chatImages.setDownloadDirectory(QUrl::fromLocalFile(downloadRoot.path())));
        auto *dialog=win->findChild<QObject *>("imageModelsDialog");CHECK(dialog&&QMetaObject::invokeMethod(dialog,"open"));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        auto *download=win->findChild<QQuickItem *>("imageSetupDownloadButton");CHECK(download&&download->isEnabled());
        QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(download));
        CHECK(waitUntil([&]{return chatImages.installing()&&chatImages.setupLog().contains("fixture-git-started");}));
        chatImages.cancelInstall();
        CHECK(waitUntil([&]{return !chatImages.installing();}));
        CHECK(chatImages.setupStatus()=="cancelled");
        CHECK(!QFileInfo(chatImages.root()).exists());
        CHECK(QDir(downloadRoot.path()).entryList({".comfy-setup.*"},QDir::Dirs|QDir::Hidden).isEmpty());
        return 0;
    }
    if (app.arguments().contains("--acceleration-ui")) {
        const auto runtime=tmp.filePath("device-fixture");
        QFile f(runtime);
        CHECK(f.open(QIODevice::WriteOnly));
        f.write("#!/bin/sh\n[ \"$1\" = --list-devices ] || exit 7\nprintf 'Available devices:\\n  (none)\\n'\n");
        f.close();
        CHECK(f.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
        qputenv("HIKMETGAH_LLAMA_SERVER",runtime.toUtf8());
        auto *dialog=win->findChild<QObject *>("modelDiscovery");
        auto *label=win->findChild<QObject *>("accelerationStatus");
        CHECK(dialog && label);
        CHECK(QMetaObject::invokeMethod(dialog,"open"));
        CHECK(waitUntil([&]{return presentation.acceleration().value("state")=="enumerated";}));
        CHECK(label->property("text").toString().contains("Keine Beschleuniger gemeldet"));
        CHECK(!presentation.acceleration().value("gpu").toBool());
        CHECK(!presentation.acceleration().value("npu").toBool());
        CHECK(label->property("text").toString().contains("Zuletzt geprüft"));
        const auto firstCheck=presentation.acceleration().value("checkNumber").toULongLong();
        presentation.probeAcceleration();
        CHECK(waitUntil([&]{return presentation.acceleration().value("checkNumber").toULongLong()>firstCheck;}));
        CHECK(label->property("text").toString().contains("#2"));

        // User-facing execution labels must preserve the exact offload fraction.
        for (const auto &entry: QList<QPair<QString,QString>>{
                 {"gpu-vulkan:6/6", "GPU · Vulkan · 6/6"}, {"gpu-cuda:14/14", "GPU · CUDA · 14/14"},
                 {"gpu-rocm:14/14", "GPU · ROCm · 14/14"}, {"gpu-sycl:14/14", "GPU · SYCL · 14/14"},
                 {"gpu-opencl:14/14", "GPU · OpenCL · 14/14"}, {"gpu:2/2", "GPU · 2/2"},
                 {"hybrid:3/6", "GPU + CPU · 3/6"}, {"hybrid:6/6", "GPU + CPU · 6/6 · Gewichte teils auf CPU"}, {"cpu", "CPU"},
                 {"gpu-active", "GPU aktiv · Layer unbekannt"}, {"unknown", "CPU/GPU · noch nicht nachgewiesen"}}) {
            QVariant result;
            const QVariant input(entry.first);
            CHECK(QMetaObject::invokeMethod(win,"executionModeText",Q_RETURN_ARG(QVariant,result),Q_ARG(QVariant,input)));
            CHECK(result.toString()==entry.second);
        }
        QVariant labelResult;
        const QVariant known(QVariantMap{{"topology","MoE"},{"experts",32},{"activeExperts",4}});
        CHECK(QMetaObject::invokeMethod(win,"architectureLabel",Q_RETURN_ARG(QVariant,labelResult),Q_ARG(QVariant,known)));
        CHECK(labelResult.toString().startsWith("MoE") && labelResult.toString().contains("4/32"));
        const QVariant hint(QVariantMap{{"topologyHint","MoE"},{"declaredParameters",30.0e9},{"declaredActiveParameters",3.0e9}});
        CHECK(QMetaObject::invokeMethod(win,"architectureLabel",Q_RETURN_ARG(QVariant,labelResult),Q_ARG(QVariant,hint)));
        CHECK(labelResult.toString().contains("MoE-Hinweis") && labelResult.toString().contains("(Name)"));
        QVariant moeTone,denseTone,unknownTone;
        const QVariant dense(QVariantMap{{"topology","Dense"}});
        CHECK(QMetaObject::invokeMethod(win,"architectureTone",Q_RETURN_ARG(QVariant,moeTone),Q_ARG(QVariant,known)));
        CHECK(QMetaObject::invokeMethod(win,"architectureTone",Q_RETURN_ARG(QVariant,denseTone),Q_ARG(QVariant,dense)));
        CHECK(QMetaObject::invokeMethod(win,"architectureTone",Q_RETURN_ARG(QVariant,unknownTone),Q_ARG(QVariant,hint)));
        CHECK(moeTone!=denseTone && moeTone!=unknownTone && denseTone!=unknownTone);
        auto *modelMenu=win->findChild<QObject *>("textModelMenu"); CHECK(modelMenu);
        // Card texts: estimate, measurement and unknown must stay distinguishable.
        const auto text=[&](const char *function,const QVariantMap &advice) {
            QVariant out; const QVariant in(advice);
            return QMetaObject::invokeMethod(win,function,Q_RETURN_ARG(QVariant,out),Q_ARG(QVariant,in)) ? out.toString() : QString{};
        };
        const QVariantMap estimate{{"level",1},{"basis",2},{"confidence",2},{"low",10},{"high",20},{"measured",0}};
        CHECK(text("adviceVerdict",estimate).contains("Auf deinem Gerät: flüssig") && text("adviceSpeed",estimate).contains(QString::fromUtf8("10–20 Tok/s")));
        CHECK(text("adviceBasis",estimate).startsWith("Hochrechnung") && !text("adviceBasis",estimate).contains("gemessen"));
        CHECK(text("adviceBasis",{{"level",1},{"basis",1},{"low",20},{"high",25},{"measured",24.1}}).contains("gemessen: 24,1"));
        const QVariantMap none{{"level",0},{"coarse",0},{"basis",0},{"low",0},{"high",0}};
        CHECK(text("adviceVerdict",none).contains("Noch keine verlässliche Schätzung") && text("adviceSpeed",none).isEmpty());
        CHECK(QMetaObject::invokeMethod(dialog,"close"));
        auto *modelButton=win->findChild<QQuickItem *>("textModelMenuButton");CHECK(modelButton);
        QTest::mouseClick(win,Qt::LeftButton,Qt::NoModifier,centerOf(modelButton));
        CHECK(waitUntil([&]{return modelMenu->property("visible").toBool()&&modelMenu->findChildren<QObject *>("architectureBadge").size()>=3;}));
        QSet<QString> colors;
        for (auto *badge:modelMenu->findChildren<QObject *>("architectureBadge"))
            colors.insert(badge->property("tint").value<QColor>().name());
        CHECK(colors.size()==3);
        CHECK(modelMenu->findChildren<QObject *>("ramFitBadge").size()>=3);
        bool readFullName=false;
        for(auto *name:modelMenu->findChildren<QQuickItem *>("installedModelName")){
            if(name->property("text").toString().contains("DeepSeek-V4-Pro-Qwen3.5-4B")){
                CHECK(name->width()>250);readFullName=true;
            }
        }
        CHECK(readFullName);
        if(const auto screenshot=qEnvironmentVariable("HIKMETGAH_MENU_SCREENSHOT");!screenshot.isEmpty()){
            QTest::qWait(250);CHECK(win->grabWindow().save(screenshot));
        }
        QSet<QString> fitColors;
        for (const auto &fit:QStringList{"optimal","tight","oversized","unknown"}) {
            QVariant out;
            const QVariant input(fit);
            CHECK(QMetaObject::invokeMethod(win,"fitTone",Q_RETURN_ARG(QVariant,out),Q_ARG(QVariant,input)));
            fitColors.insert(out.toString());
        }
        CHECK(fitColors.size()==4);
        for (auto *badge:modelMenu->findChildren<QObject *>("ramFitBadge"))
            CHECK(badge->property("tint").value<QColor>().name()=="#85efad");




        return 0;
    }
    if (app.arguments().contains("--host-preview-launch")) {
        bool failed=false;
        QObject::connect(&presentation,&Presentation::webPreviewFailed,&app,[&]{failed=true;});
        CHECK(presentation.showAnimatedPreview("<style>div{background:teal;width:100px;height:100px;animation:a 1s linear infinite alternate}@keyframes a{to{transform:translateX(300px)}}</style><div></div>"));
        QTest::qWait(2500);
        CHECK(!failed);
        std::cout << "Host WebKit preview started from app resources without failure.\n";
        return 0;
    }
    if (app.arguments().contains("--animation-ui")) {
        auto *orb=win->findChild<QQuickItem *>("workspaceOrb");
        CHECK(orb && orb->isVisible());
        CHECK(!orb->property("coding").toBool());
        const auto angle=orb->property("angle").toDouble();
        CHECK(waitUntil([&]{return orb->property("angle").toDouble()!=angle;}));
        studio.setArea("coding");
        CHECK(orb->property("coding").toBool());
        win->setProperty("reducedMotion",true);
        QTest::qWait(100);
        const auto still=orb->property("angle").toDouble();
        QTest::qWait(160);
        CHECK(orb->property("angle").toDouble()==still);
        win->setProperty("reducedMotion",false);
        studio.setDraft("Animation fixture");
        studio.send();
        CHECK(waitUntil([&]{return studio.busy() && win->findChild<QObject *>("responseActivity");}));
        auto *activity=win->findChild<QObject *>("responseActivity");
        CHECK(activity->property("running").toBool());
        CHECK(waitUntil([&]{return completions==1 && !studio.busy();}));
        CHECK(!activity->property("running").toBool());
        CHECK(studio.turns().last().toMap()["content"].toString()=="OK");
        return 0;
    }
    if (app.arguments().contains("--menu-actions")) {
        auto *open = win->findChild<QObject *>("openLocalFileAction");
        auto *check = win->findChild<QObject *>("checkLocalServerAction");
        auto *file = win->findChild<QObject *>("localModelFileDialog");
        auto *dialog = win->findChild<QObject *>("serverCheckDialog");
        CHECK(open && check && file && dialog);
        CHECK(QMetaObject::invokeMethod(open,"triggered"));
        CHECK(waitUntil([&]{return file->property("visible").toBool();}));
        CHECK(QMetaObject::invokeMethod(file,"close"));
        CHECK(QMetaObject::invokeMethod(check,"triggered"));
        CHECK(waitUntil([&]{return dialog->property("visible").toBool();}));
        CHECK(waitUntil([&]{return !studio.checkingServer() && studio.ready();}));
        auto *label = win->findChild<QObject *>("serverCheckStatus");
        CHECK(label && label->property("text").toString().contains("erreichbar"));
        return 0;
    }
    studio.setArea("coding");
    QGuiApplication::clipboard()->setText("Clipboard fixture");
    QTest::mouseClick(win, Qt::LeftButton, Qt::NoModifier, centerOf(editor));
    CHECK(editor->hasActiveFocus());
    if (app.arguments().contains("--right-click")) {
        QTest::mouseClick(win, Qt::RightButton, Qt::NoModifier, centerOf(editor));
        CHECK(waitUntil([&]{ return menu->property("visible").toBool(); }));
        auto *paste = menu->findChild<QQuickItem *>("pasteTextMenuItem");
        CHECK(paste && paste->isVisible() && paste->isEnabled());
        QTest::mouseClick(win, Qt::LeftButton, Qt::NoModifier, centerOf(paste));
        CHECK(waitUntil([&]{ return studio.draft()=="Clipboard fixture"; }));
    } else {
        studio.setDraft("First line");
        QTest::keyClick(win, Qt::Key_Return, Qt::ShiftModifier);
        CHECK(studio.draft().contains('\n') && completions == 0);
        QTest::keyClick(win, Qt::Key_Return);
        CHECK(waitUntil([&]{ return completions == 1 && !studio.busy(); }));
        CHECK(studio.turns().last().toMap()["content"].toString() == "OK");
        QTest::mouseClick(win, Qt::LeftButton, Qt::NoModifier, centerOf(editor));
        studio.setDraft("Second prompt");
        QTest::keyClick(win, Qt::Key_Enter, Qt::KeypadModifier);
        CHECK(waitUntil([&]{ return completions == 2 && !studio.busy(); }));
        CHECK(studio.draft().isEmpty());
    }
    return 0;
}
