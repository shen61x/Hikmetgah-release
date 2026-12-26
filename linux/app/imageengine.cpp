#include "imageengine.h"
#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QPainter>
#include <QPdfWriter>
#include <QProcessEnvironment>
#include <QPageSize>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <sys/prctl.h>
#include <signal.h>
#include <unistd.h>

ImageEngine::ImageEngine(QObject *parent) : QObject(parent) {
    process_.setProcessChannelMode(QProcess::MergedChannels);
    const pid_t parentId = getpid();
    process_.setChildProcessModifier([parentId] {
        if (prctl(PR_SET_PDEATHSIG, SIGTERM) != 0 || getppid() != parentId) _exit(125);
    });
    printProcess_.setProcessChannelMode(QProcess::MergedChannels);
    printProcess_.setChildProcessModifier([parentId] {
        if (prctl(PR_SET_PDEATHSIG, SIGTERM) != 0 || getppid() != parentId) _exit(125);
    });
    printTimeout_.setSingleShot(true);
    connect(&printTimeout_, &QTimer::timeout, this, [this] {
        if (printing()) { printStatus_="timeout"; printProcess_.kill(); emit changed(); }
    });
    connect(&printProcess_, &QProcess::readyRead, this, &ImageEngine::readPrintProgress);
    connect(&printProcess_, &QProcess::started, this, [this]{ emit changed(); });
    connect(&printProcess_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error){
        if (error == QProcess::FailedToStart) printFinished(false);
    });
    connect(&printProcess_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,
        [this](int code,QProcess::ExitStatus exit){ printFinished(code==0 && exit==QProcess::NormalExit); });
    ticker_.setInterval(500);
    connect(&ticker_, &QTimer::timeout, this, [this] {
        if (clock_.isValid()) { seconds_ = double(clock_.elapsed()) / 1000; emit changed(); }
    });
    connect(&process_, &QProcess::readyRead, this, &ImageEngine::readProgress);
    connect(&process_, &QProcess::started, this, [this] { notify("running"); });
    connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) { ticker_.stop(); notify("error"); }
    });
    connect(&process_, qOverload<int, QProcess::ExitStatus>(&QProcess::finished),
            this, [this](int code, QProcess::ExitStatus outcome) {
        readProgress(); ticker_.stop();
        seconds_ = double(clock_.elapsed()) / 1000;
        QImageReader reader(output_, "png");
        const auto dimensions = reader.size();
        if (!cancelled_ && code == 0 && outcome == QProcess::NormalExit && dimensions.isValid() &&
            dimensions.width() <= 2048 && dimensions.height() <= 2048 && !reader.read().isNull()) {
            result_ = QUrl::fromLocalFile(output_); notify("done");
        } else { notify(cancelled_ ? "cancelled" : "error"); }
    });
}
ImageEngine::~ImageEngine() {
    disconnect(&process_, nullptr, this, nullptr);
    disconnect(&printProcess_, nullptr, this, nullptr);
    if (printing()) { printProcess_.kill(); printProcess_.waitForFinished(700); }
    if (process_.state()!=QProcess::NotRunning) { process_.terminate(); if (!process_.waitForFinished(700)) { process_.kill(); process_.waitForFinished(700); } }
}
void ImageEngine::notify(const QString &v) { status_ = v; emit changed(); }
void ImageEngine::setRecipe(const QString &v) {
    if (running() || recipe_ == v || (v != "flux" && v != "flux9" && v != "zimage" && v != "sd")) return;
    clearReference(); recipe_ = v; checkpoint_.clear(); encoder_.clear(); vae_.clear(); notify("idle");
}
void ImageEngine::clearSelection() { if (running()) return; checkpoint_.clear(); encoder_.clear(); vae_.clear(); notify("idle"); }
void ImageEngine::select(const QString &slot, const QUrl &url) {
    if (running() || !url.isLocalFile()) return;
    const QFileInfo f(url.toLocalFile());
    if (!f.isFile() || !f.isReadable() ||
        (f.suffix().compare("safetensors", Qt::CaseInsensitive) && f.suffix().compare("gguf", Qt::CaseInsensitive))) return;
    if (slot == "model") checkpoint_ = f.absoluteFilePath();
    if (slot == "encoder") encoder_ = f.absoluteFilePath();
    if (slot == "vae") vae_ = f.absoluteFilePath();
    notify("idle");
}
bool ImageEngine::selectReference(const QUrl &url) {
    if (running() || !referenceSupported() || !url.isLocalFile()) return false;
    const QFileInfo file(url.toLocalFile());
    if (!file.isFile() || !file.isReadable() || file.size() <= 0 || file.size() > 20*1024*1024) {
        notify("referenceError"); return false;
    }
    QImageReader reader(file.absoluteFilePath());
    reader.setAutoTransform(true);
    const auto fmt = reader.format().toLower();
    const auto size = reader.size();
    if (!(fmt == "png" || fmt == "jpeg" || fmt == "jpg" || fmt == "webp") || !size.isValid() ||
        size.width() > 4096 || size.height() > 4096 || reader.imageCount() > 1) {
        notify("referenceError"); return false;
    }
    const QImage decoded = reader.read();
    if (decoded.isNull() || decoded.width()>4096 || decoded.height()>4096) { notify("referenceError"); return false; }
    auto snapshot = std::make_unique<QTemporaryDir>();
    if (!snapshot->isValid()) { notify("referenceError"); return false; }
    const auto thumb = snapshot->filePath("preview.png");
    if (!decoded.scaled(512,512,Qt::KeepAspectRatio,Qt::SmoothTransformation).save(thumb,"PNG")) {
        notify("referenceError"); return false;
    }
    referenceImage_ = decoded; referenceJob_ = std::move(snapshot);
    reference_ = QUrl::fromLocalFile(thumb); originalReference_ = file.canonicalFilePath();
    notify("idle"); return true;
}
void ImageEngine::clearReference() {
    if (running()) return;
    reference_.clear(); referenceImage_ = QImage(); referenceJob_.reset();
    // Keep originalReference_ for output save protection until replaced.
    notify("idle");
}
void ImageEngine::readProgress() {
    logTail_ += process_.readAll();
    const auto text = QString::fromUtf8(logTail_);
    // Device enumeration only reports availability; the engine's active
    // attention probe reports the backend used by the diffusion runner.
    static const QRegularExpression usedBackend(
        R"(flash attention[^\r\n]*?:\s*[^\r\n]*\((Vulkan|CPU|CUDA|Metal|SYCL|HIP)\))",
        QRegularExpression::CaseInsensitiveOption);
    const auto device = usedBackend.match(text);
    const auto previous = backend_;
    if (device.hasMatch() && backend_.isEmpty()) backend_ = device.captured(1);
    const auto samplingAt = text.lastIndexOf("sampling started:", -1, Qt::CaseInsensitive);
    const auto progressText = samplingAt >= 0 ? text.mid(samplingAt) : sampling_ ? text : QString();
    sampling_ = sampling_ || samplingAt >= 0;

    if (logTail_.size() > 32768) logTail_ = logTail_.right(32768);
    static const QRegularExpression ratio("(?:^|[^0-9])([0-9]{1,3}) */ *([0-9]{1,3})(?=[^0-9]|$)");
    auto matches = ratio.globalMatch(progressText);
    int found = step_;
    while (matches.hasNext()) {
        const auto m = matches.next();
        if (m.captured(2).toInt() == expectedSteps_)
            found = qMax(found, qMin(expectedSteps_, m.captured(1).toInt()));
    }
    if (found != step_ || previous != backend_) { step_ = found; emit changed(); }
}
bool ImageEngine::hasWeights() const {
    const auto readable = [](const QString &path) {
        const QFileInfo f(path);
        return f.isFile() && f.isReadable();
    };
    return readable(checkpoint_) && (recipe_ == "sd" || (readable(encoder_) && readable(vae_)));
}
QString ImageEngine::runtimePath() const {
    auto runtime = qEnvironmentVariable("HIKMETGAH_SD_CLI");
    if (runtime.isEmpty()) {
        const auto appdir = qEnvironmentVariable("APPDIR");
        if (QDir::isAbsolutePath(appdir)) {
            const auto candidate = QDir(appdir).filePath("usr/bin/sd-cli");
            if (QFileInfo(candidate).isExecutable()) runtime = candidate;
        }
    }
    if (runtime.isEmpty()) runtime = QStandardPaths::findExecutable("sd-cli");
    const QFileInfo f(runtime);
    return QDir::isAbsolutePath(runtime) && f.isFile() && f.isExecutable() ? runtime : QString{};
}
bool ImageEngine::runtimeAvailable() const { return !runtimePath().isEmpty(); }
void ImageEngine::generate(const QString &prompt, int width, int height, int steps) {
    if (running() || prompt.trimmed().isEmpty()) return;
    if (!hasWeights()) { notify("weights"); return; }
    const auto runtime = runtimePath();
    if (runtime.isEmpty()) { notify("runtime"); return; }
    if (width < 256 || height < 256 || width > 1536 || height > 1536 || width % 64 || height % 64 || steps < 1 || steps > 50) return;
    printStatus_="idle"; result_.clear(); resultSourceReference_ = referenceImage_.isNull() ? QString{} : originalReference_;
    job_ = std::make_unique<QTemporaryDir>();
    if (!job_->isValid()) { notify("error"); return; }
    output_ = job_->filePath("result.png");
    QStringList args{ "-p", prompt.left(4000), "-W", QString::number(width), "-H", QString::number(height),
                     "--steps", QString::number(steps), "-o", output_ };
    if (recipe_ == "sd") {
        args << "-m" << checkpoint_;
        if (!referenceImage_.isNull()) {
            // Keep the entire reference; pad the output canvas rather than crop.
            const auto scaled = referenceImage_.scaled(width,height,Qt::KeepAspectRatio,Qt::SmoothTransformation);
            QImage cropped(width,height,QImage::Format_RGB888);
            cropped.fill(Qt::gray);
            { QPainter painter(&cropped); painter.drawImage((width-scaled.width())/2,(height-scaled.height())/2,scaled); }
            const auto input = job_->filePath("reference.png");
            if (!cropped.save(input,"PNG")) { notify("referenceError"); return; }
            args << "--init-img" << input << "--strength" << "0.65";
        }
    }
    else args << "--diffusion-model" << checkpoint_ << "--llm" << encoder_ << "--vae" << vae_
              << "--cfg-scale" << "1.0" << "--sampling-method" << "euler" << "--offload-to-cpu";
    step_ = 0; expectedSteps_ = steps; seconds_ = 0; logTail_.clear(); backend_.clear(); sampling_ = false; cancelled_ = false;
    clock_.start(); ticker_.start();
    process_.start(runtime, args, QIODevice::ReadOnly);
    notify("starting");
}
void ImageEngine::cancel() {
    if (printing()) { cancelPrint(); return; }
    if (!running()) return;
    cancelled_ = true;
    process_.terminate();
    QTimer::singleShot(900, this, [this] { if (running() && cancelled_) process_.kill(); });
}
bool ImageEngine::allowedSave(const QUrl &path) const {
    if (result_.isEmpty() || !path.isLocalFile()) return false;
    const QFileInfo targetInfo(path.toLocalFile());
    if (targetInfo.isSymLink() || (!originalReference_.isEmpty() && targetInfo.canonicalFilePath() == originalReference_) || (!resultSourceReference_.isEmpty() && targetInfo.canonicalFilePath() == resultSourceReference_)) return false;
    return targetInfo.absoluteFilePath() != QFileInfo(result_.toLocalFile()).absoluteFilePath();
}
bool ImageEngine::save(const QUrl &path) {
    if (!allowedSave(path)) return false;
    QFile source(result_.toLocalFile());
    QSaveFile target(path.toLocalFile());
    return source.open(QIODevice::ReadOnly) && target.open(QIODevice::WriteOnly) &&
           target.write(source.readAll()) == source.size() && target.commit();
}
bool ImageEngine::savePrint(const QUrl &path, bool pdf) {
    if (!allowedSave(path) || running()) return false;
    QImageReader reader(result_.toLocalFile(),"png");
    const auto size = reader.size();
    if (!size.isValid() || size.width()>2048 || size.height()>2048) return false;
    const auto source = reader.read();
    if (source.isNull()) return false;
    const bool saved=writePrint(source,path,pdf);
    printStatus_=saved ? "plainDone" : "idle"; emit changed(); return saved;
}
bool ImageEngine::writePrint(const QImage &source, const QUrl &path, bool pdf) {
    if (!allowedSave(path) || source.isNull()) return false;
    // A4 portrait at 300 dpi; 10 mm margins rounded up to 119 pixels.
    QImage page(2480,3508,QImage::Format_RGB32);
    if (page.isNull()) return false;
    page.setDotsPerMeterX(11811); page.setDotsPerMeterY(11811); page.fill(Qt::white);
    const auto scaled = source.scaled(2480-238,3508-238,Qt::KeepAspectRatio,Qt::SmoothTransformation);
    { QPainter painter(&page); painter.drawImage((2480-scaled.width())/2,(3508-scaled.height())/2,scaled); }
    QSaveFile target(path.toLocalFile()); target.setDirectWriteFallback(false);
    if (!target.open(QIODevice::WriteOnly)) return false;
    if (pdf) {
        {
            QPdfWriter writer(&target);
            writer.setResolution(300);
            writer.setPageSize(QPageSize(QPageSize::A4));
            writer.setPageMargins(QMarginsF(0,0,0,0),QPageLayout::Millimeter);
            QPainter painter(&writer);
            if (!painter.isActive()) return false;
            painter.drawImage(QRect(0,0,writer.width(),writer.height()),page);
            if (!painter.end()) return false;
        }
    } else if (!page.save(&target,"PNG")) return false;
    return target.commit();
}
bool ImageEngine::startAIPrint(const QUrl &path, bool pdf, const QString &mode) {
    if (running() || !allowedSave(path) || (mode!="illustration" && mode!="photo")) return false;
    const auto appdir = qEnvironmentVariable("APPDIR");
    const auto configured = qEnvironmentVariable("HIKMETGAH_REALESRGAN_DIR");
    const auto base = configured.isEmpty() ? QDir(appdir).filePath("usr/lib/hikmetgah/realesrgan") : configured;
    const auto executable = QDir(base).filePath("realesrgan-ncnn-vulkan");
    const auto models = QDir(base).filePath("models");
    const QString model = mode=="photo" ? "realesrgan-x4plus" : "realesrgan-x4plus-anime";
    if (!QDir::isAbsolutePath(base) || !QFileInfo(executable).isExecutable() ||
        !QFileInfo(QDir(models).filePath(model+".bin")).isFile() || !QFileInfo(QDir(models).filePath(model+".param")).isFile()) {
        printStatus_="missing"; emit changed(); return false;
    }
    QImageReader reader(result_.toLocalFile(),"png");
    const auto size = reader.size();
    if (!size.isValid() || size.width()>1536 || size.height()>1536) {
        printStatus_="size"; emit changed(); return false;
    }
    const auto source = reader.read();
    if (source.isNull()) return false;
    printJob_ = std::make_unique<QTemporaryDir>();
    if (!printJob_->isValid()) { printStatus_="error"; emit changed(); return false; }
    // A paper export is opaque white. Composite alpha before AI, avoiding black halos.
    QImage input(source.size(),QImage::Format_RGB888); input.fill(Qt::white);
    { QPainter painter(&input); painter.drawImage(0,0,source); }
    const auto inputPath = printJob_->filePath("input.png");
    if (!input.save(inputPath,"PNG")) { printJob_.reset(); printStatus_="error"; emit changed(); return false; }
    printInputSize_=input.size(); printPdf_=pdf; printDestination_=path;
    printLog_.clear(); printProgress_=-1; printCancelled_=false; printStatus_="running";
    const QStringList args{"-i",inputPath,"-o",printJob_->filePath("upscaled.png"),"-m",models,
        "-n",model,"-s","4","-t","128","-j","1:1:1","-f","png"};
    // The portable worker uses the host Vulkan loader, not AppImage Qt libraries.
    auto environment=QProcessEnvironment::systemEnvironment();
    environment.remove("LD_LIBRARY_PATH");
    printProcess_.setProcessEnvironment(environment);
    printProcess_.start(executable,args,QIODevice::ReadOnly);
    printTimeout_.start(15*60*1000); emit changed(); return true;
}
void ImageEngine::readPrintProgress() {
    printLog_ += printProcess_.readAll();
    if (printLog_.size()>16384) printLog_=printLog_.right(16384);
    static const QRegularExpression ratio(R"(([0-9]{1,3}(?:[.][0-9]+)?)%)");
    auto matches=ratio.globalMatch(QString::fromUtf8(printLog_));
    while (matches.hasNext()) printProgress_=qMax(printProgress_,qBound(0.,matches.next().captured(1).toDouble()/100.,1.));
    emit changed();
}
void ImageEngine::cancelPrint() {
    if (!printing()) return;
    printCancelled_=true; printProcess_.kill();
}
void ImageEngine::printFinished(bool success) {
    printTimeout_.stop(); readPrintProgress();
    if (printCancelled_) printStatus_="cancelled";
    else if (printStatus_=="timeout") {}
    else if (!success || !printJob_) printStatus_="error";
    else {
        const auto output=printJob_->filePath("upscaled.png");
        QImageReader reader(output,"png");
        const auto expected=printInputSize_*4;
        const auto outputSize=reader.size();
        if (outputSize!=expected || QFileInfo(output).size()>200LL*1024*1024) printStatus_="error";
        else {
            const auto upscaled=reader.read();
            printStatus_=!upscaled.isNull() && writePrint(upscaled,printDestination_,printPdf_) ? "done" : "error";
            if (printStatus_=="done") printProgress_=1;
        }
    }
    printJob_.reset(); printDestination_.clear(); emit changed();
}
bool ImageEngine::copy() {
    if (result_.isEmpty()) return false;
    const QImage image(result_.toLocalFile());
    if (image.isNull()) return false;
    QGuiApplication::clipboard()->setImage(image);
    return true;
}
