#include "audioengine.h"
#include "modelpaths.h"
#include <QCoreApplication>
#include <QGuiApplication>
#include <QClipboard>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QSettings>
#include <QStorageInfo>
#include <QStandardPaths>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QProcessEnvironment>
#include <QThread>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
namespace {
struct Model { const char *name; const char *file; const char *description; qint64 bytes; const char *sha; };
constexpr Model specs[] = {
    {"Whisper Base", "ggml-base.bin", "base", 147951465, "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"},
    {"Whisper Small", "ggml-small.bin", "small", 487601967, "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"},
    {"Whisper Large-v3 Turbo", "ggml-large-v3-turbo.bin", "turbo", 1624555275, "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"},
    {"Whisper Large-v3", "ggml-large-v3.bin", "large", 3095033483LL, "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"}
};
constexpr int modelCount = int(sizeof(specs)/sizeof(specs[0]));
constexpr char revision[] = "5359861c739e955e79d9a303bcbc70fb988958b1";
bool plainFile(const QString &s) {
    const QFileInfo f(s);
    return f.isFile() && !f.isSymLink();
}
QString executable(const QString &env, const QString &name, const QString &bundled) {
    auto explicitPath = qEnvironmentVariable(env.toLatin1().constData());
    if (QDir::isAbsolutePath(explicitPath) && QFileInfo(explicitPath).isExecutable()) return explicitPath;
    const auto appdir = qEnvironmentVariable("APPDIR");
    QStringList candidates;
    if (!appdir.isEmpty()) candidates << QDir(appdir).filePath(bundled);
    // Installed package layout: usr/bin/hikmetgah adjacent to usr/lib/hikmetgah.
    candidates << QDir(QCoreApplication::applicationDirPath()).filePath("../" + bundled.section('/',1));
    for (const auto &candidate : candidates)
        if (QFileInfo(candidate).isFile() && QFileInfo(candidate).isExecutable()) return QDir::cleanPath(candidate);
    return QStandardPaths::findExecutable(name, {"/usr/bin","/usr/local/bin","/bin"});
}
bool safeRedirect(const QUrl &url) {
    const auto host = url.host().toLower();
    return url.scheme() == "https" && url.userInfo().isEmpty() && (url.port() == -1 || url.port() == 443) &&
        (host == "huggingface.co" || host.endsWith(".huggingface.co") ||
         host == "hf.co" || host.endsWith(".hf.co") || host == "xethub.hf.co" || host.endsWith(".xethub.hf.co"));
}
bool writeText(const QString &path, const QByteArray &data) {
    if (QFileInfo(path).isSymLink()) return false;
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    return file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
}
}
AudioEngine::AudioEngine(QObject *parent) : QObject(parent) {
    defaultRoot_ = ModelPaths::dataRoot() + "/audio-models";
    root_ = ModelPaths::chosen("audio", defaultRoot_);
    QSettings paths(ModelPaths::settingFile(), QSettings::IniFormat);
    previousRoots_ = paths.value("previousAudio").toStringList();
    const auto stored = QSettings().value("audio/model",1).toInt();
    selected_ = std::clamp(stored,0,modelCount-1);
    ticker_.setInterval(250);
    connect(&ticker_, &QTimer::timeout, this, [this] {
        if (op_ == Operation::Import && importBytes_) {
            transferred_ = importBytes_->load();
            progress_ = double(transferred_) / total();
        }
        emit changed();
    });
    connect(&process_, &QProcess::readyReadStandardError, this, &AudioEngine::readProcess);
    connect(&process_, &QProcess::readyReadStandardOutput, this, &AudioEngine::readProcess);
    connect(&process_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished),
            this, &AudioEngine::processDone);
    connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
        if (busy_ && e == QProcess::FailedToStart) finish("error","processStart");
    });
    connect(&importer_, &QFutureWatcher<ImportResult>::finished, this, [this] {
        const auto result = importer_.result();
        const bool ok = !cancelled_ && result.error.isEmpty() && commit(result.file);
        if (!result.file.isEmpty()) QFile::remove(result.file); // temporary copy only
        finish(ok ? "saved" : cancelled_ ? "cancelled" : "error",
               ok || cancelled_ ? QString() : (result.error.isEmpty() ? QString("disk") : result.error));
    });
}
AudioEngine::~AudioEngine() {
    if (reply_) { disconnect(reply_,nullptr,this,nullptr); reply_->abort(); }
    if (importCancelled_) importCancelled_->store(true);
    importer_.waitForFinished();
    if (importer_.isFinished() && importBytes_) {
        const auto path = importer_.result().file;
        if (!path.isEmpty()) QFile::remove(path);
    }
    if (process_.state() != QProcess::NotRunning) {
        disconnect(&process_,nullptr,this,nullptr);
        process_.kill(); process_.waitForFinished(3000);
    }
}
bool AudioEngine::changeDirectory(const QString &path){
    if(busy_||path.isEmpty())return false;
    if(path==root_)return true;
    auto previous=previousRoots_;if(!previous.contains(root_))previous.append(root_);previous.removeAll(path);
    if(!QDir().mkpath(ModelPaths::dataRoot()))return false;
    QSettings settings(ModelPaths::settingFile(),QSettings::IniFormat);
    settings.setValue("audio",path);settings.setValue("audioVolume",path==defaultRoot_?QByteArray{}:ModelPaths::volume(path));settings.setValue("previousAudio",previous);settings.sync();
    if(settings.status()!=QSettings::NoError)return false;
    previousRoots_=previous;root_=path;status_="idle";error_.clear();emit changed();return true;
}
bool AudioEngine::setDownloadDirectory(const QUrl &url){return changeDirectory(ModelPaths::folder(url));}
bool AudioEngine::resetDownloadDirectory(){return changeDirectory(defaultRoot_);}
QString AudioEngine::modelPath(int index) const {
    QStringList roots{root_,defaultRoot_}; roots+=previousRoots_; roots.removeDuplicates();
    for(const auto &root:roots){
        if(!QDir::isAbsolutePath(root)||QFileInfo(root).isSymLink()||QFileInfo(QFileInfo(root).absolutePath()).isSymLink())continue;
        const auto candidate=QDir(root).filePath(specs[index].file);
        if(QFileInfo(candidate).exists()||QFileInfo(candidate).isSymLink())return candidate;
    }
    return QDir(root_).filePath(specs[index].file);
}
bool AudioEngine::available(int index) const {
    const auto dest = modelPath(index);
    const auto folder=QFileInfo(dest).absolutePath();
    if (QFileInfo(folder).isSymLink() || QFileInfo(QFileInfo(folder).absolutePath()).isSymLink()) return false;
    QFileInfo f(dest);
    if (!f.isFile() || f.isSymLink() || f.size() != specs[index].bytes ||
        !plainFile(dest + ".snapshot")) return false;
    // The marker is produced only after verifying the complete pinned-model SHA.
    QFile marker(dest + ".snapshot");
    if (!marker.open(QIODevice::ReadOnly)) return false;
    return marker.read(65) == QByteArray(specs[index].sha);
}
QVariantList AudioEngine::models() const {
    QVariantList values;
    for (int i=0;i<modelCount;++i) {
        values << QVariantMap{{"name",QString::fromLatin1(specs[i].name)},{"bytes",double(specs[i].bytes)},
                              {"installed",available(i)},{"filename",QString::fromLatin1(specs[i].file)}};
    }
    return values;
}
void AudioEngine::select(int n) {
    if (busy_ || n < 0 || n >= modelCount || selected_ == n) return;
    selected_ = n; QSettings().setValue("audio/model",n);
    status_ = "idle"; error_.clear(); progress_ = -1; transferred_ = 0; emit changed();
}
QString AudioEngine::modelName() const { return specs[selected_].name; }
QString AudioEngine::modelDetail() const { return specs[selected_].description; }
bool AudioEngine::installed() const { return available(selected_); }
bool AudioEngine::present() const {
    const QFileInfo f(modelPath(selected_));
    return f.exists() || f.isSymLink();
}
QString AudioEngine::whisperPath() const {
    return executable("HIKMETGAH_WHISPER_CLI","whisper-cli","usr/lib/hikmetgah/whisper/bin/whisper-cli");
}
QString AudioEngine::ffmpegPath() const {
    return executable("HIKMETGAH_FFMPEG","ffmpeg","usr/bin/ffmpeg");
}
QString AudioEngine::missingRuntime() const {
    QStringList missing;
    if (ffmpegPath().isEmpty()) missing << "FFmpeg";
    if (whisperPath().isEmpty()) missing << "whisper-cli";
    return missing.join(" + ");
}
bool AudioEngine::runtimeAvailable() const { return missingRuntime().isEmpty(); }
void AudioEngine::setSpeechLanguage(const QString &lang) {
    if (busy_ || !QStringList{"auto","de","tr","en"}.contains(lang)) return;
    speechLanguage_=lang; emit changed();
}
void AudioEngine::chooseMedia(const QUrl &path) {
    if (busy_ || !path.isLocalFile() || !plainFile(path.toLocalFile())) return;
    input_=path; transcript_.clear(); subtitles_.clear(); status_="idle"; error_.clear(); progress_=-1; emit changed();
}
QString AudioEngine::inputName() const { return QFileInfo(input_.toLocalFile()).fileName(); }
double AudioEngine::total() const { return double(specs[selected_].bytes); }
double AudioEngine::rate() const {
    const auto elapsed=clock_.elapsed();
    return op_==Operation::Download && elapsed>0 ? double(transferred_)*1000.0/double(elapsed) : 0;
}
bool AudioEngine::prepare() {
    if (busy_) return false;
    if ((root_!=defaultRoot_&&!ModelPaths::onSelectedVolume("audio",root_)) || QFileInfo(root_).isSymLink() || QFileInfo(QFileInfo(root_).absolutePath()).isSymLink() ||
        !QDir().mkpath(root_) || present()) {
        status_="error"; error_="destination"; emit changed(); return false;
    }
    const QStorageInfo storage(root_);
    if (!storage.isValid() || storage.bytesAvailable() < specs[selected_].bytes + 100000000LL) {
        status_="error"; error_="disk"; emit changed(); return false;
    }
    return true;
}
void AudioEngine::begin(Operation op, const QString &state) {
    busy_=true; cancelled_=false; failedWrite_=false; op_=op; status_=state;
    error_.clear(); progress_=-1; transferred_=0; clock_.restart(); ticker_.start(); emit changed();
}
void AudioEngine::finish(const QString &state, const QString &error) {
    ticker_.stop(); file_.reset(); sha_.reset(); reply_.clear();
    busy_=false; op_=Operation::Idle; status_=state; error_=error; job_.reset();
    progress_=(state=="saved" || state=="done") ? 1 : -1;
    emit changed();
}
bool AudioEngine::commit(const QString &temporaryFile) {
    const auto dest=QDir(root_).filePath(specs[selected_].file);
    if (!plainFile(temporaryFile) || QFileInfo(temporaryFile).size()!=specs[selected_].bytes ||
        QFileInfo(root_).isSymLink() || QFileInfo(QFileInfo(root_).absolutePath()).isSymLink() ||
        present() || QFileInfo(dest+".snapshot").isSymLink() || !QFile::rename(temporaryFile,dest)) return false;
    QFile::setPermissions(dest,QFileDevice::ReadOwner|QFileDevice::WriteOwner);
    if (writeText(dest+".snapshot",specs[selected_].sha)) return true;
    QFile::remove(dest); // only our just-written, verified model
    return false;
}
void AudioEngine::download() {
    if (!prepare()) return;
    begin(Operation::Download,"downloading"); progress_=0;
    file_=std::make_unique<QTemporaryFile>(root_+"/.download-XXXXXX");
    sha_=std::make_unique<QCryptographicHash>(QCryptographicHash::Sha256);
    if (!file_->open()) { finish("error","disk"); return; }
    QUrl url("https://huggingface.co");
    url.setPath(QString("/ggerganov/whisper.cpp/resolve/")+revision+"/"+specs[selected_].file);
    QNetworkRequest req(url); req.setTransferTimeout(60000);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute,false);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::UserVerifiedRedirectPolicy);
    auto *r=network_.get(req); reply_=r; r->setReadBufferSize(1<<20);
    connect(r,&QNetworkReply::redirected,this,[this,r](const QUrl &redirect) {
        if (reply_==r && safeRedirect(redirect)) emit r->redirectAllowed();
        else { failedWrite_=true; r->abort(); }
    });
    connect(r,&QIODevice::readyRead,this,[this,r] { consumeDownload(); if(failedWrite_) r->abort(); });
    connect(r,&QNetworkReply::finished,this,[this,r] {
        consumeDownload();
        bool ok=!cancelled_ && !failedWrite_ && r->error()==QNetworkReply::NoError &&
            r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()==200 &&
            transferred_==specs[selected_].bytes && sha_->result().toHex()==specs[selected_].sha &&
            file_->flush();
        if (ok) { file_->close(); ok=commit(file_->fileName()); }
        r->deleteLater();
        finish(ok ? "saved" : cancelled_ ? "cancelled" : "error",ok||cancelled_ ? "" : "download");
    });
}
void AudioEngine::consumeDownload() {
    if (!reply_ || !file_ || failedWrite_ || cancelled_) return;
    const auto data=reply_->readAll();
    if (data.isEmpty()) return;
    if (transferred_+data.size()>specs[selected_].bytes || file_->write(data)!=data.size()) { failedWrite_=true; return; }
    sha_->addData(data); transferred_+=data.size(); progress_=double(transferred_)/total();
}
void AudioEngine::importModel(const QUrl &url) {
    if (!url.isLocalFile() || !plainFile(url.toLocalFile()) || !prepare()) return;
    const QString source=url.toLocalFile(), folder=root_;
    const Model chosen=specs[selected_];
    if (QFileInfo(source).size()!=chosen.bytes) { status_="error"; error_="checksum"; emit changed(); return; }
    begin(Operation::Import,"verifying"); progress_=0;
    importCancelled_=std::make_shared<std::atomic_bool>(false);
    importBytes_=std::make_shared<std::atomic<qint64>>(0);
    const auto stop=importCancelled_;
    const auto bytes=importBytes_;
    importer_.setFuture(QtConcurrent::run([source,folder,chosen,stop,bytes]() -> ImportResult {
        QFile input(source); QTemporaryFile out(folder+"/.import-XXXXXX");
        if (!input.open(QIODevice::ReadOnly) || !out.open()) return {{}, "disk"};
        QCryptographicHash hash(QCryptographicHash::Sha256);
        for (;;) {
            if (stop->load()) return {{}, "cancelled"};
            const auto part=input.read(1<<20);
            if (part.isEmpty()) break;
            if (bytes->load()+part.size()>chosen.bytes || out.write(part)!=part.size()) return {{}, "disk"};
            hash.addData(part); bytes->fetch_add(part.size());
        }
        if (input.error()!=QFileDevice::NoError || bytes->load()!=chosen.bytes ||
            hash.result().toHex()!=chosen.sha || stop->load()) return {{}, "checksum"};
        if (!out.flush()) return {{}, "disk"};
        out.close(); out.setAutoRemove(false); return {out.fileName(),{}};
    }));
}
bool AudioEngine::removeModel() {
    if (busy_ || !present()) return false;
    const auto dest=modelPath(selected_);
    const auto folder=QFileInfo(dest).absolutePath();
    if (QFileInfo(folder).isSymLink() || QFileInfo(QFileInfo(folder).absolutePath()).isSymLink()) return false;
    if (!plainFile(dest) || !QFile::moveToTrash(dest)) {
        status_="error"; error_="trash"; emit changed(); return false;
    }
    if (plainFile(dest+".snapshot")) QFile::remove(dest+".snapshot");
    status_="idle"; error_.clear(); progress_=-1; emit changed();
    return true;
}
void AudioEngine::transcribe() {
    if (busy_) return;
    if (!installed() || !input_.isLocalFile() || !plainFile(input_.toLocalFile()) || !runtimeAvailable()) {
        status_="error"; error_="notReady"; emit changed(); return;
    }
    job_=std::make_unique<QTemporaryDir>();
    if (!job_->isValid()) { job_.reset(); status_="error"; error_="disk"; emit changed(); return; }
    begin(Operation::Decode,"preparing");
    transcript_.clear(); subtitles_.clear();
    // Only decode the explicitly selected local file. No network protocols or shell command.
    startProcess(ffmpegPath(),{"-nostdin","-hide_banner","-loglevel","error","-protocol_whitelist","file",
                    "-i",input_.toLocalFile(),"-map","0:a:0","-t","7201","-vn","-ac","1","-ar","16000",
                    "-c:a","pcm_s16le","-f","wav",job_->filePath("input.wav")});
}
void AudioEngine::startProcess(const QString &program,const QStringList &args) {
    processTail_.clear();
    auto env=QProcessEnvironment::systemEnvironment();
    // Host FFmpeg must not load AppImage Qt or ggml libraries; bundled Whisper has its own local RPATH.
    env.remove("LD_LIBRARY_PATH"); env.remove("LD_PRELOAD");
    if (program.contains("/hikmetgah/whisper/")) {
        const auto lib=QDir(QFileInfo(program).absolutePath()).filePath("../lib");
        env.insert("LD_LIBRARY_PATH",QDir::cleanPath(lib));
    }
    process_.setProcessEnvironment(env);
    process_.setProgram(program); process_.setArguments(args);
    process_.start(QIODevice::ReadOnly);
}
void AudioEngine::readProcess() {
    processTail_+=process_.readAllStandardError()+process_.readAllStandardOutput();
    if (processTail_.size()>16384) processTail_=processTail_.right(16384);
    if (op_!=Operation::Whisper) return;
    static const QRegularExpression re("progress\\s*=\\s*(\\d{1,3})%",QRegularExpression::CaseInsensitiveOption);
    auto it=re.globalMatch(QString::fromUtf8(processTail_));
    while(it.hasNext()) progress_=std::clamp(it.next().captured(1).toDouble()/100.0,0.0,1.0);
}
void AudioEngine::processDone(int code,QProcess::ExitStatus exit) {
    readProcess();
    if (!busy_ || (op_!=Operation::Decode && op_!=Operation::Whisper)) return;
    if (cancelled_) { finish("cancelled"); return; }
    if (code!=0 || exit!=QProcess::NormalExit) { finish("error",op_==Operation::Decode?"decode":"transcribe"); return; }
    if (op_==Operation::Decode) {
        const auto wav=job_->filePath("input.wav");
        // Maximum two hours of 16 kHz, 16-bit mono plus WAV header.
        const auto size=QFileInfo(wav).size();
        if (size>230400000LL+8192) { finish("error","duration"); return; }
        if (size<=44) { finish("error","decode"); return; }
        op_=Operation::Whisper; status_="transcribing"; progress_=0; emit changed();
        startProcess(whisperPath(),{"-m",modelPath(selected_),"-f",wav,"-l",speechLanguage_,
            "-t",QString::number(std::clamp(QThread::idealThreadCount(),1,6)),
            "-otxt","-osrt","-of",job_->filePath("out"),"-pp"});
        return;
    }
    auto read=[this](const QString &name,QString &output) {
        QFile f(job_->filePath(name));
        if (!plainFile(f.fileName()) || f.size()>16*1024*1024 || !f.open(QIODevice::ReadOnly)) return false;
        output=QString::fromUtf8(f.readAll());
        return f.error()==QFileDevice::NoError;
    };
    if (!read("out.txt",transcript_) || !read("out.srt",subtitles_)) {
        transcript_.clear(); subtitles_.clear(); finish("error","transcribe"); return;
    }
    finish("done");
}
void AudioEngine::cancel() {
    if (!busy_) return;
    cancelled_=true;
    if (reply_) reply_->abort();
    else if (op_==Operation::Import && importCancelled_) importCancelled_->store(true);
    else if (process_.state()!=QProcess::NotRunning) process_.kill();
}
bool AudioEngine::save(const QUrl &path,bool srt) {
    const auto contents=srt ? subtitles_ : transcript_;
    return path.isLocalFile() && !contents.isEmpty() && writeText(path.toLocalFile(),contents.toUtf8());
}
void AudioEngine::copy() {
    if (!transcript_.isEmpty() && QGuiApplication::clipboard()) QGuiApplication::clipboard()->setText(transcript_);
}

