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
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QTimer>
#include <QTextStream>
#include <QFileInfo>
#include <QDir>

int main(int argc, char **argv) {
    if (qEnvironmentVariableIsEmpty("QT_QUICK_BACKEND")) qputenv("QT_QUICK_BACKEND", "software");
    const auto appdir=qEnvironmentVariable("APPDIR");
    if (QDir::isAbsolutePath(appdir)) {
        const auto plugins=QDir(appdir).filePath("usr/lib/hikmetgah/gstreamer");
        if(QFileInfo(plugins).isDir()) {
            qputenv("GST_PLUGIN_SYSTEM_PATH_1_0",plugins.toUtf8()); qputenv("GST_PLUGIN_PATH_1_0",QByteArray());
            qputenv("GST_REGISTRY_FORK","no");
        }
    }
    QGuiApplication app(argc, argv);
    app.setApplicationName("Hikmetgâh");
    app.setOrganizationName("Hikmetgah");
    app.setApplicationVersion("1.3.12");
    if(app.arguments().contains("--wan-bundle-smoke")){
        PictureBundle bundle("wan");
        if(!bundle.installed()||bundle.total()!=8180926784.0)return 76;
        QTextStream(stdout)<<"Wan bundle ready: "<<qint64(bundle.total())<<" bytes"<<Qt::endl;
        return 0;
    }
    Catalog catalog;
    if (app.arguments().contains("--recommendations-smoke") || app.arguments().contains("--coding-recommendations-smoke")) {
        const bool coding = app.arguments().contains("--coding-recommendations-smoke");
        QObject::connect(&catalog, &Catalog::changed, &app, [&] {
            if (catalog.state() == "error") { app.exit(25); return; }
            if (catalog.state() != "results") return;
            const auto items = catalog.items();
            QTextStream out(stdout);
            for (const auto &item : items) {
                const auto row = item.toMap();
                if (row["bytes"].toLongLong() <= 4 || row["parts"].toList().isEmpty()) { app.exit(26); return; }
                out << row["name"].toString() << " · " << row["provider"].toString() << " · " << row["bytes"].toLongLong() << " bytes" << Qt::endl;
            }
            out << (coding ? "Coding" : "Recommended") << ": " << items.size() << " providers" << Qt::endl;
            app.exit(items.isEmpty() ? 27 : 0);
        });
        QTimer::singleShot(0, &catalog, [&]{ catalog.recommend(coding); });
        QTimer::singleShot(80000, &app, [&]{ app.exit(28); });
        return app.exec();
    }
    if (app.arguments().contains("--catalog-smoke")) {
        int stage = 0;
        QObject::connect(&catalog, &Catalog::changed, &app, [&] {
            if (catalog.state() == "error") app.exit(3);
            if (stage == 0 && catalog.state() == "results") {
                if (catalog.items().isEmpty()) { app.exit(4); return; }
                stage = 1;
                const auto first = catalog.items().first().toMap();
                catalog.files(first["repo"].toString(), first["revision"].toString());
            } else if (stage == 1 && catalog.state() == "files") {
                QTextStream(stdout) << "Public GGUF variants: " << catalog.items().size() << Qt::endl;
                app.exit(catalog.items().isEmpty() ? 5 : 0);
            }
        });
        QTimer::singleShot(0, &app, [&catalog]{ catalog.search("Qwen2.5-Coder-0.5B-Instruct-GGUF", true); });
        QTimer::singleShot(35000, &app, [&app]{ app.exit(6); });
        return app.exec();
    }
    if (app.arguments().contains("--qwen-catalog-smoke")) {
        QObject::connect(&catalog, &Catalog::changed, &app, [&] {
            if (catalog.state() == "error") app.exit(3);
            if (catalog.state() != "files") return;
            bool found = false;
            const auto items = catalog.items();
            QTextStream out(stdout);
            for (const auto &entry : items) {
                const auto row = entry.toMap();
                const auto name = row["name"].toString();
                if (name.contains("mmproj", Qt::CaseInsensitive) || name.startsWith("mtp-", Qt::CaseInsensitive) ||
                    name.startsWith("dflash", Qt::CaseInsensitive)) { app.exit(4); return; }
                if (name.contains("UD-Q4_K_XL", Qt::CaseInsensitive)) {
                    const auto bytes = row["bytes"].toLongLong();
                    const auto count = row["count"].toInt();
                    out << name << ": " << bytes << " bytes; " << count << " parts" << Qt::endl;
                    found = count >= 2 && bytes >= 15000000000LL && !row["parts"].toList().isEmpty();
                }
            }
            out << "Complete text variants: " << items.size() << Qt::endl;
            app.exit(found ? 0 : 5);
        });
        QTimer::singleShot(0, &catalog, [&catalog]{ catalog.files("unsloth/Qwen4-35B-A3B-GGUF", "main"); });
        QTimer::singleShot(35000, &app, [&app]{ app.exit(6); });
        return app.exec();
    }
    if (app.arguments().contains("--local-models-smoke")) {
        const auto entries = catalog.installed();
        QTextStream out(stdout);
        for (const auto &entry : entries) {
            const auto v = entry.toMap();
            out << v["name"].toString() << " · " << v["bytes"].toLongLong() << " bytes · "
                << v["count"].toInt() << " parts · " << (v["removable"].toBool() ? "managed" : "external, read-only") << Qt::endl;
        }
        return 0;
    }
    Desktop backend;
    const int smokeAt = app.arguments().indexOf("--runtime-smoke");
    if (smokeAt >= 0) {
        if (app.arguments().size() <= smokeAt + 1 || qEnvironmentVariableIsEmpty("HIKMETGAH_LINUX_DATA_DIR")) return 7;
        backend.setPort(18198);
        backend.setMaxOutput(128);
        backend.setModelFile(QUrl::fromLocalFile(app.arguments()[smokeAt+1]));
        int stage = 0;
        QString lastStatus;
        QObject::connect(&backend, &Desktop::changed, &app, [&] {
            if (backend.status()!=lastStatus) {
                lastStatus=backend.status(); QTextStream(stderr) << "Runtime smoke status: " << lastStatus << Qt::endl;
            }
            if (backend.status() == "serverError" || backend.status() == "requestError" ||
                backend.status() == "runtimeMissing" || backend.status() == "modelMissing") {
                QTextStream(stderr) << backend.status() << Qt::endl; app.exit(8); return;
            }
            if (stage == 0 && backend.ready() && backend.ownsServer()) {
                if (app.arguments().contains("--require-mtp")) {
                    if (!backend.mtpActive()) { app.exit(31); return; }
                    backend.setReasoning("off");
                    QTextStream(stdout) << "Embedded MTP active" << Qt::endl;
                }
                stage = 1;
                backend.setDraft("Once upon a time");
                backend.send();
            } else if (stage == 1 && !backend.busy() && (backend.status() == "ready" || backend.status() == "answerLimit") && backend.turns().size() == 2) {
                const auto received = backend.turns().last().toMap()["content"].toString();
                if (received.isEmpty()) { app.exit(9); return; }
                QTextStream(stdout) << "Local server response: " << received.size() << " chars; " << backend.metrics() << Qt::endl;
                stage = 2;
                backend.stopServer();
            } else if (stage == 2 && !backend.ownsServer()) {
                QTextStream(stdout) << "App-owned llama-server stopped." << Qt::endl;
                app.quit();
            }
        });
        QTimer::singleShot(0, &backend, [&backend]{ backend.startServer(); });
        QTimer::singleShot(75000, &app, [&app]{ app.exit(10); });
        return app.exec();
    }
    ImageEngine images;
    ChatImage chatImages;
    QObject::connect(&chatImages,&ChatImage::completed,&backend,&Desktop::appendImageResult);
    AudioEngine audio; VideoEngine video; WanEngine wan; PictureBundle wanBundle("wan");
    QObject::connect(&wanBundle,&PictureBundle::selected,&wan,&WanEngine::selectWeight);
    QObject::connect(&wanBundle,&PictureBundle::removed,&wan,&WanEngine::clearWeights);
    Presentation presentation;
    if (app.arguments().contains("--smoke") && app.arguments().contains("--images")) backend.setArea("images");
    PictureBundle fluxBundle("flux"), flux9Bundle("flux9"), zBundle("zimage"), sdxlBundle("sd");
    PictureSearch pictureSearch;
    const auto bindBundle = [&images](PictureBundle &bundle, const QString &recipe) {
        QObject::connect(&bundle, &PictureBundle::selected, &images, [&images,recipe](const QString &slot, const QUrl &path) {
            if (images.recipe() == recipe) images.select(slot, path);
        });
        QObject::connect(&bundle, &PictureBundle::removed, &images, [&images,recipe] {
            if (images.recipe() == recipe) images.clearSelection();
        });
    };
    bindBundle(fluxBundle, "flux"); bindBundle(flux9Bundle, "flux9");
    bindBundle(zBundle, "zimage"); bindBundle(sdxlBundle, "sd");
    if (app.arguments().contains("--picture-catalog-smoke")) {
        QObject::connect(&pictureSearch, &PictureSearch::changed, &app, [&] {
            if (pictureSearch.state() == "error") app.exit(18);
            if (pictureSearch.state() != "results") return;
            bool found = false;
            for (const auto &entry : pictureSearch.items()) found |= entry.toMap()["recipe"].toString() == "flux9";
            QTextStream(stdout) << "Live image results: " << pictureSearch.items().size()
                << "; FLUX 9B: " << QString::number(flux9Bundle.total(),'f',0) << " bytes" << Qt::endl;
            app.exit(found && flux9Bundle.total() == 10980203836.0 ? 0 : 19);
        });
        QTimer::singleShot(0, &pictureSearch, [&pictureSearch]{ pictureSearch.search("FLUX.2-klein-9B"); });
        QTimer::singleShot(20000, &app, [&app]{ app.exit(20); });
        return app.exec();
    }
    const int flux9Check = app.arguments().indexOf("--flux9-runtime-smoke");
    const int fluxCheck = flux9Check >= 0 ? flux9Check : app.arguments().indexOf("--flux-runtime-smoke");
    if (fluxCheck >= 0) {
        const auto output = app.arguments().value(fluxCheck + 1);
        const bool larger = flux9Check >= 0;
        if (larger) images.setRecipe("flux9");
        auto &bundle = larger ? flux9Bundle : fluxBundle;
        if (!QDir::isAbsolutePath(output) || QFileInfo::exists(output) || !bundle.installed()) return 13;
        bundle.apply();
        if (!images.hasWeights() || !images.runtimeAvailable()) return 14;
        QObject::connect(&images, &ImageEngine::changed, &app, [&] {
            if (images.status() == "done") {
                QTextStream(stdout) << "Backend: " << images.backend() << " · " << images.seconds() << " s" << Qt::endl;
                app.exit(images.save(QUrl::fromLocalFile(output)) && !images.backend().isEmpty() ? 0 : 15);
            } else if (images.status() == "error" || images.status() == "runtime" || images.status() == "weights") {
                QTextStream(stderr) << "Image test failed: " << images.status() << Qt::endl;
                app.exit(16);
            }
        });
        QTimer::singleShot(0, &images, [&images, larger]{
            const int size = larger ? 768 : 512;
            images.generate("ein kleiner roter Roboter in Zeichentrick-Optik", size, size, 4);
        });
        QTimer::singleShot(300000, &app, [&app]{ app.exit(17); });
        return app.exec();
    }
    QObject::connect(&catalog, &Catalog::saved, &backend, &Desktop::setModelFile);
    QObject::connect(&catalog, &Catalog::useRequested, &backend, &Desktop::useModel);
    NativeUpdater updater;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("nativeUpdater", &updater);
    engine.rootContext()->setContextProperty("studio", &backend);
    engine.rootContext()->setContextProperty("chatImages",&chatImages);
    engine.rootContext()->setContextProperty("audioEngine", &audio);
    engine.rootContext()->setContextProperty("videoEngine", &video);
    engine.rootContext()->setContextProperty("wanGenerator",&wan);engine.rootContext()->setContextProperty("wanModels",&wanBundle);
    engine.rootContext()->setContextProperty("presentation", &presentation);
    engine.rootContext()->setContextProperty("catalog", &catalog);
    engine.rootContext()->setContextProperty("images", &images);
    engine.rootContext()->setContextProperty("fluxBundle", &fluxBundle);
    engine.rootContext()->setContextProperty("flux9Bundle", &flux9Bundle);
    engine.rootContext()->setContextProperty("zBundle", &zBundle);
    engine.rootContext()->setContextProperty("sdxlBundle", &sdxlBundle);
    engine.rootContext()->setContextProperty("pictureSearch", &pictureSearch);
    engine.load(QUrl("qrc:/app/Main.qml"));
    if (engine.rootObjects().isEmpty()) return 1;
    const int videoSmoke=app.arguments().indexOf("--video-preview-smoke");
    if (videoSmoke>=0) {
        if (app.arguments().size()<=videoSmoke+1 || qEnvironmentVariableIsEmpty("HIKMETGAH_LINUX_DATA_DIR")) return 70;
        auto *window=engine.rootObjects().first();
        auto *pane=window->findChild<QObject *>("videoPane");
        if (!pane) return 71;
        window->setProperty("videoArea",true);
        if (!video.select(QUrl::fromLocalFile(app.arguments()[videoSmoke+1]))) return 72;
        QTimer poll;poll.setInterval(100);int phase=0;
        QObject::connect(&poll,&QTimer::timeout,&app,[&] {
            if (pane->property("previewFailed").toBool()) {app.exit(73);return;}
            if (video.status()=="error"||video.status()=="invalid") {app.exit(72);return;}
            if (phase==0&&video.status()=="ready"){QMetaObject::invokeMethod(pane,"previewSmokePlay");phase=1;}
            else if (phase==1&&pane->property("previewPosition").toDouble()>300){QMetaObject::invokeMethod(pane,"previewSmokePause");QMetaObject::invokeMethod(pane,"previewSmokeSeek",Q_ARG(QVariant,QVariant(qMin<qint64>(2000,video.duration()*3/5))));phase=2;}
            else if (phase==2&&!pane->property("previewPlaying").toBool()&&qAbs(pane->property("previewPosition").toDouble()-qMin<qint64>(2000,video.duration()*3/5))<=100){app.exit(0);}
        });
        QTimer::singleShot(15000,&app,[&]{app.exit(74);});poll.start();return app.exec();
    }
    if (app.arguments().contains("--smoke")) {
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        if (!window) return 1;
        if (app.arguments().contains("--wan-installed-ui")) {
            window->setProperty("videoArea",true);
            auto *button=window->findChild<QObject *>("wanModelReady");
            if(!wanBundle.installed()||!button||button->property("enabled").toBool()||!button->property("visible").toBool())return 77;
        }
        if (app.arguments().contains("--workspace-parity-ui")) {
            auto *audioPane = window->findChild<QObject *>("audioPane");
            if (!audioPane) return 32;
            window->setProperty("audioArea",true);
            if (!audioPane->property("visible").toBool()) return 33;
            window->setProperty("audioArea",false);
            auto *videoPane=window->findChild<QObject *>("videoPane");
            if (!videoPane) return 36;
            window->setProperty("videoArea",true);
            if (!videoPane->property("visible").toBool() || !videoPane->property("wanEngine").value<QObject*>() || !videoPane->property("wanBundle").value<QObject*>()) return 37;
            window->setProperty("videoArea",false);
            const auto code = presentation.blocks("Title\n```html\n<html>test</html>\n```");
            if (code.size()!=2 || !code[1].toMap()["code"].toBool()) return 34;
            if (presentation.markdown("<img src='http://example.test/x'>").contains("<img")) return 35;

            auto *nav = window->findChild<QObject *>("workspaceNavigation");
            auto *selection = window->findChild<QObject *>("textModelMenuButton");
            auto *power = window->findChild<QObject *>("modelPowerButton");
            auto *tabs = window->findChild<QObject *>("modelDiscoveryTabs");
            auto *textMenu = window->findChild<QObject *>("composerTextMenu");
            if (!nav || !selection || !power || !tabs || !textMenu) return 22;
            backend.setArea("coding");
            if (!selection->property("visible").toBool() || !power->property("visible").toBool()) return 23;
            backend.setArea("images");
            if (selection->property("visible").toBool() || power->property("visible").toBool()) return 24;
            backend.setArea("chat");
        }
        if (app.arguments().contains("--missing-flux")) {
            QObject *dialog = window->findChild<QObject *>("imageDownloadDialog");
            if (!dialog || fluxBundle.installed() || images.hasWeights() ||
                !QMetaObject::invokeMethod(window, "submitImage") ||
                !dialog->property("visible").toBool() || images.running()) return 12;
        }
        if (app.arguments().contains("--picture-search-ui")) {
            QVariant query;
            if (!QMetaObject::invokeMethod(window, "selectPictureMatches", Q_RETURN_ARG(QVariant, query),
                    Q_ARG(QVariant, QString("flux 9b"))) ||
                query.toString() != "FLUX.2-klein-9B" ||
                window->property("discoveryRecipe").toString() != "flux9") return 21;
        }
        QObject::connect(window, &QQuickWindow::frameSwapped, &app, &QCoreApplication::quit);
        QTimer::singleShot(5000, &app, [&app]{ app.exit(2); });
    }
    if (app.arguments().size() == 1 && updater.automatic())
        QTimer::singleShot(0, &updater, &NativeUpdater::check);
    return app.exec();
}
