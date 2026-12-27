#include "updater.h"
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <unistd.h>

namespace {
constexpr qint64 MaxAsset = 32 * 1024 * 1024;
constexpr qint64 MaxApi = 4 * 1024 * 1024;
const QString Repository = "https://github.com/shen61x/Hikmetgah-release/releases/download/";
const QRegularExpression TagPattern(R"(^v([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6})(?:-(?:linux-|macos-|mac-|pantherlake-)?preview)?$)");
bool trusted(const QUrl &url, bool asset) {
    if (url.scheme() != "https" || !url.userInfo().isEmpty() || (url.port() != -1 && url.port() != 443))
        return false;
    const auto host = url.host();
    return asset ? host == "github.com" || host == "release-assets.githubusercontent.com" || host == "objects.githubusercontent.com" : host == "api.github.com";
}
}
NativeRelease newestNativeRelease(const QByteArray &json, const QString &current, bool *validJson) {
    QJsonParseError err;
    auto doc = QJsonDocument::fromJson(json, &err);
    *validJson = err.error == QJsonParseError::NoError && doc.isArray();
    NativeRelease best;
    if (!*validJson) return best;
    const auto currentVersion = QVersionNumber::fromString(current);
    auto bestVersion = currentVersion;
    for (const auto &row : doc.array()) {
        auto release = row.toObject();
        auto tag = release.value("tag_name").toString();
        auto match = TagPattern.match(tag);
        if (!match.hasMatch() || !release.value("draft").isBool() || release.value("draft").toBool()) continue;
        auto version = match.captured(1);
        auto parsed = QVersionNumber::fromString(version);
        if (parsed <= currentVersion || parsed < bestVersion) continue;
        // A Linux-specific asset is mandatory even for combined releases.
        for (const auto &element : release.value("assets").toArray()) {
            auto a = element.toObject();
            auto name = a.value("name").toString();
            if (name != "Hikmetgah-Linux-" + version + "-Native-source.tar.gz") continue;
            auto digest = a.value("digest").toString();
            if (!QRegularExpression("^sha256:[a-f0-9]{64}$").match(digest).hasMatch()) continue;
            auto size = a.value("size").toInteger();
            if (size <= 0 || size > MaxAsset || a.value("state").toString() != "uploaded") continue;
            auto expected = Repository + tag + "/" + name;
            if (a.value("browser_download_url").toString() != expected) continue;
            // Do not prefer a preview over a stable release of the same version.
            if (parsed == bestVersion && best.valid() && !best.tag.endsWith("preview")) continue;
            best = {version, tag, digest.mid(7), QUrl(expected), size};
            bestVersion = parsed;
        }
    }
    return best;
}
bool verifyNativeAsset(const NativeRelease &release, const QByteArray &bytes) {
    return release.valid() && bytes.size() == release.size &&
        QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex() == release.digest.toLatin1();
}
NativeUpdater::NativeUpdater(QObject *parent) : QObject(parent) {
    connect(&process_, &QProcess::readyReadStandardOutput, this, [this]{ process_.readAllStandardOutput(); });
    connect(&process_, &QProcess::readyReadStandardError, this, [this]{ process_.readAllStandardError(); });
    connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e){
        if (e == QProcess::FailedToStart) { work_.reset(); setState("installError"); }
    });
    connect(&process_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this,
        [this](int code, QProcess::ExitStatus status) {
            if (state_ == "verify") {
                if (code != 0 || status != QProcess::NormalExit) { work_.reset(); setState("archiveError"); return; }
                auto script = work_->filePath("source/install-linux.sh");
                if (!nativeInstalled() || !QFileInfo(script).isFile()) { work_.reset(); setState("installError"); return; }
                setState("installing");
                process_.setWorkingDirectory(work_->filePath("source"));
                process_.start("/bin/bash", {script, "--update"});
                return;
            }
            work_.reset();
            setState(code == 0 && status == QProcess::NormalExit ? "installed" : "installError");
        });
}
bool NativeUpdater::automatic() const {
    return QSettings().value("updates/checkAtStartup", true).toBool();
}
void NativeUpdater::setAutomatic(bool value) {
    QSettings().setValue("updates/checkAtStartup", value);
    emit changed();
}
QString NativeUpdater::installedPath() const {
    QString data = qEnvironmentVariable("XDG_DATA_HOME");
    if (data.isEmpty()) data = QDir::homePath() + "/.local/share";
    return QDir(data).filePath("hikmetgah-native/bin/hikmetgah");
}
bool NativeUpdater::nativeInstalled() const {
#if defined(Q_PROCESSOR_X86_64)
    const auto path = installedPath();
    return geteuid() != 0 && !QFileInfo(path).isSymLink() &&
        QFileInfo(path).canonicalFilePath() == QCoreApplication::applicationFilePath() &&
        QFileInfo(QDir(QFileInfo(path).absolutePath()).filePath("../.hikmetgah-native")).isFile();
#else
    return false;
#endif
}
void NativeUpdater::setState(const QString &state) { state_ = state; emit changed(); }
void NativeUpdater::check() {
    if (state_ == "checking" || state_ == "download" || state_ == "verify" || state_ == "installing" || state_ == "installed") return;
    release_ = {};
    setState("checking");
    fetch(QUrl("https://api.github.com/repos/shen61x/Hikmetgah-release/releases?per_page=50"),false);
}
void NativeUpdater::install() {
    if (state_ != "available" || !release_.valid() || !nativeInstalled()) return;
    if (QStandardPaths::findExecutable("python3").isEmpty()) { setState("pythonMissing"); return; }
    setState("download");
    fetch(release_.url, true);
}
void NativeUpdater::fetch(const QUrl &url, bool asset, int redirects) {
    if (!trusted(url, asset) || redirects > 4) { setState("networkError"); return; }
    QNetworkRequest req(url);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    req.setRawHeader("User-Agent","Hikmetgah");
    if (!asset) req.setRawHeader("Accept","application/vnd.github+json");
    req.setTransferTimeout(30000);
    auto *reply = network_.get(req);
    reply->setReadBufferSize(64 * 1024);
    auto bytes = std::make_shared<QByteArray>();
    auto oversized = std::make_shared<bool>(false);
    auto read = [reply,bytes,oversized,limit=asset?release_.size:MaxApi]{
        if (reply->bytesAvailable() > limit - bytes->size()) { *oversized = true; reply->abort(); return; }
        bytes->append(reply->readAll());
    };
    connect(reply,&QNetworkReply::readyRead,this,read);
    connect(reply,&QNetworkReply::finished,this,[=,this]{
        const auto status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto redirect = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
        if (!*oversized && redirect.isValid() && status >= 300 && status < 400) {
            const auto next = url.resolved(redirect); reply->deleteLater(); fetch(next,asset,redirects+1); return;
        }
        read();
        const bool ok = !*oversized && reply->error() == QNetworkReply::NoError && status == 200;
        reply->deleteLater();
        if (!ok) { setState("networkError"); return; }
        if (asset) { verified(*bytes); return; }
        bool jsonOk = false;
        release_ = newestNativeRelease(*bytes, QCoreApplication::applicationVersion(), &jsonOk);
        setState(!jsonOk ? "networkError" : release_.valid() ? "available" : "current");
    });
}
void NativeUpdater::verified(const QByteArray &bytes) {
    if (!verifyNativeAsset(release_, bytes)) { setState("checksumError"); return; }
    work_ = std::make_unique<QTemporaryDir>();
    QFile archive(work_->filePath("update.tar.gz"));
    QFile helper(":/packaging/extract-update.py");
    QFile output(work_->filePath("extract.py"));
    if (!work_->isValid() || !archive.open(QIODevice::WriteOnly) || archive.write(bytes) != bytes.size() ||
        !helper.open(QIODevice::ReadOnly) || !output.open(QIODevice::WriteOnly)) {
        work_.reset(); setState("archiveError"); return;
    }
    archive.close();
    QByteArray script = helper.readAll();
    if (output.write(script) != script.size()) { work_.reset(); setState("archiveError"); return; }
    output.close();
    setState("verify");
    process_.setWorkingDirectory(work_->path());
    process_.start(QStandardPaths::findExecutable("python3"), {"-I", output.fileName(), archive.fileName(), work_->filePath("source"), release_.version});
}
void NativeUpdater::restart() {
    if (state_ == "installed" && nativeInstalled() && QProcess::startDetached(installedPath(), {}))
        QCoreApplication::quit();
}
