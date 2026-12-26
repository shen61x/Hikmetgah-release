#include "imageengine.h"
#include <QClipboard>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QPainter>
#include <QDir>
#include <QFileInfo>
#include <QTemporaryDir>
#include <QTextStream>
#include <QTimer>
#include <iostream>

#define CHECK(expr) do { if (!(expr)) { std::cerr << "Failed at line " << __LINE__ << ": " #expr << '\n'; return 1; } } while (false)

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    const auto args = app.arguments();
    if (args.contains("-i")) {
        CHECK(args.contains("-s") && args.value(args.indexOf("-s")+1)=="4");
        CHECK(args.value(args.indexOf("-n")+1)=="realesrgan-x4plus-anime");
        QImage source(args.value(args.indexOf("-i")+1));
        CHECK(!source.isNull());
        QTextStream(stdout) << "25.00%\n100.00%\n" << Qt::flush;
        return source.scaled(source.size()*4).save(args.value(args.indexOf("-o")+1),"PNG") ? 0 : 1;
    }
    if (args.contains("-o")) {
        const auto dest = args.value(args.indexOf("-o") + 1);
        if (args.contains("--init-img")) {
            CHECK(args.contains("-m") && !args.contains("--diffusion-model"));
            CHECK(args.value(args.indexOf("--strength")+1)=="0.65");
            QImage init(args.value(args.indexOf("--init-img")+1));
            CHECK(init.size()==QSize(512,512) && init.pixelColor(256,0)==QColor(Qt::gray));
            CHECK(init.pixelColor(256,256)==QColor(Qt::blue));
        } else CHECK(args.contains("--diffusion-model") && args.contains("--llm") && args.contains("--vae"));
        CHECK(args.value(args.indexOf("-p") + 1) == "An integration fixture; not model inference.");
        CHECK(args.value(args.indexOf("--steps") + 1) == "4");
        QTextStream(stdout) << "ggml_vulkan: Found 1 Vulkan devices:\n"
            << "[I] flash attention auto: Vulkan0 -> on (Vulkan) --- flash_attn.cpp:65\n"
            << "[I] sampling started: method=euler, steps=4 --- sampling.cpp:59\n3/4\r4/4\n" << Qt::flush;
        QImage fixture(16, 16, QImage::Format_RGB32);
        fixture.fill(QColor("#819e89"));
        return fixture.save(dest, "PNG") ? 0 : 1;
    }
    const QTemporaryDir tmp;
    CHECK(tmp.isValid());
    const QString bin = QCoreApplication::applicationFilePath();
    qputenv("HIKMETGAH_SD_CLI", bin.toUtf8());
    QFile f(tmp.filePath("fixture.gguf"));
    CHECK(f.open(QIODevice::WriteOnly));
    CHECK(f.write("GGUF") == 4);
    f.close();
    ImageEngine engine;
    engine.generate("An integration fixture; not model inference.", 512, 512, 4);
    CHECK(engine.status() == "weights" && !engine.hasWeights() && engine.runtimeAvailable());
    const auto model = QUrl::fromLocalFile(f.fileName());
    engine.select("model", model); engine.select("encoder", model); engine.select("vae", model);
    bool done = false;
    QObject::connect(&engine, &ImageEngine::changed, &app, [&] {
        if (engine.status() == "done" && engine.printStatus() == "idle") { done = true; app.quit(); }
        if (engine.status() == "error") app.exit(2);
    });
    QTimer::singleShot(0, &engine, [&] { engine.generate("An integration fixture; not model inference.", 512, 512, 4); });
    QTimer::singleShot(5000, &app, [&] { app.exit(3); });
    CHECK(app.exec() == 0 && done && engine.step() == 4 && engine.seconds() >= 0 && engine.backend() == "Vulkan");
    CHECK(engine.copy() && !app.clipboard()->image().isNull());
    const auto copy = tmp.filePath("result.png");
    CHECK(engine.save(QUrl::fromLocalFile(copy)) && QImage(copy).size() == QSize(16, 16));
    const auto source = tmp.filePath("reference.png");
    QImage reference(32,16,QImage::Format_RGB32); reference.fill(Qt::blue); CHECK(reference.save(source));
    const auto refUrl = QUrl::fromLocalFile(source);
    CHECK(!engine.referenceSupported() && !engine.selectReference(refUrl));
    engine.setRecipe("sd");
    CHECK(engine.referenceSupported() && !engine.selectReference(model) && engine.status()=="referenceError");
    CHECK(engine.selectReference(refUrl) && !engine.reference().isEmpty());
    engine.select("model",model);
    done=false;
    QTimer::singleShot(0,&engine,[&]{ engine.generate("An integration fixture; not model inference.",512,512,4); });
    CHECK(app.exec()==0 && done && !engine.save(refUrl) && QImage(source).size()==QSize(32,16));
    const auto png = tmp.filePath("print.png");
    const auto pdf = tmp.filePath("print.pdf");
    CHECK(engine.savePrint(QUrl::fromLocalFile(png),false) && engine.savePrint(QUrl::fromLocalFile(pdf),true));
    const QImage page(png);
    CHECK(page.size()==QSize(2480,3508) && page.dotsPerMeterX()==11811 && page.pixelColor(0,0)==QColor(Qt::white));
    QFile printed(pdf); CHECK(printed.open(QIODevice::ReadOnly) && printed.read(5)=="%PDF-");
    CHECK(!engine.savePrint(refUrl,false));
    const QString realRuntime=qEnvironmentVariable("HIKMETGAH_REAL_TEST_RUNTIME");
    const auto runtimeDir=tmp.filePath("upscale");
    CHECK(QDir().mkpath(runtimeDir+"/models"));
    if (realRuntime.isEmpty()) {
        CHECK(QFile::copy(bin,runtimeDir+"/realesrgan-ncnn-vulkan"));
        CHECK(QFile::setPermissions(runtimeDir+"/realesrgan-ncnn-vulkan",QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
        for (const auto &name : {"realesrgan-x4plus-anime.bin","realesrgan-x4plus-anime.param"}) {
            QFile weights(runtimeDir+"/models/"+name); CHECK(weights.open(QIODevice::WriteOnly)); weights.write("fixture");
        }
    }
    qputenv("HIKMETGAH_REALESRGAN_DIR",(realRuntime.isEmpty()?runtimeDir:realRuntime).toUtf8());
    const auto aiPng=tmp.filePath("ai-print.png");
    QObject::connect(&engine,&ImageEngine::changed,&app,[&]{
        if (engine.printStatus()=="done") app.quit();
        if (engine.printStatus()=="error" || engine.printStatus()=="timeout") app.exit(4);
    });
    QTimer::singleShot(0,&engine,[&]{ if (!engine.startAIPrint(QUrl::fromLocalFile(aiPng),false,"illustration")) app.exit(5); });
    CHECK(app.exec()==0 && engine.printStatus()=="done" && QImage(aiPng).size()==QSize(2480,3508));
    CHECK(!engine.startAIPrint(refUrl,false,"illustration"));
    qputenv("HIKMETGAH_REALESRGAN_DIR",(runtimeDir+"/missing").toUtf8());
    const auto missing=tmp.filePath("no-silent-fallback.png");
    CHECK(!engine.startAIPrint(QUrl::fromLocalFile(missing),false,"illustration") && engine.printStatus()=="missing" && !QFileInfo::exists(missing));
    engine.clearReference(); CHECK(engine.reference().isEmpty());
    CHECK(!engine.save(refUrl));
    engine.setRecipe("flux"); CHECK(!engine.referenceSupported());
    return 0;
}
