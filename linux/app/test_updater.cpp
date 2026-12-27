#include "updater.h"
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QDebug>
#include <QSettings>
#include <QTemporaryDir>
#include <QCryptographicHash>
#define CHECK(x) if (!(x)) { qCritical() << "Failed:" << #x << __LINE__; return 1; }
static QJsonObject make(const QString &version, const QString &suffix = "-preview") {
    const QString tag = "v" + version + suffix;
    const QString filename = "Hikmetgah-Linux-" + version + "-Native-source.tar.gz";
    return {{"tag_name",tag},{"draft",false},{"assets",QJsonArray{QJsonObject{
        {"name",filename},{"state","uploaded"},{"size",1000},{"digest","sha256:"+QString(64,'a')},
        {"browser_download_url","https://github.com/shen61x/Hikmetgah-release/releases/download/"+tag+"/"+filename}
    }}}};
}
static QByteArray mock(QJsonArray list) { return QJsonDocument(list).toJson(); }
int main(int argc,char **argv) {
    QCoreApplication app(argc,argv);
    bool ok;
    auto latest = newestNativeRelease(mock({make("1.3.11"),make("1.3.13","-linux-preview"),make("1.3.12"),make("1.3.13","")}), "1.3.11", &ok);
    CHECK(ok && latest.version=="1.3.13" && latest.tag=="v1.3.13");
    CHECK(!newestNativeRelease(mock({make("1.3.11"),make("1.3.10")}),"1.3.11",&ok).valid() && ok);
    CHECK(!newestNativeRelease("{}", "1.3.11",&ok).valid() && !ok);
    for (const QString &field : {"digest","size","browser_download_url","name","state"}) {
        auto release = make("1.3.12");
        auto a=release["assets"].toArray().at(0).toObject();
        a[field] = field=="size" ? QJsonValue(400000000) : QJsonValue("invalid");
        release["assets"] = QJsonArray{a};
        CHECK(!newestNativeRelease(mock({release}),"1.3.11",&ok).valid() && ok);
    }
    auto draft = make("1.3.12");
    draft["draft"] = true;
    CHECK(!newestNativeRelease(mock({draft}),"1.3.11",&ok).valid());
    CHECK(!newestNativeRelease(mock({make("1.3.12","-bad")}),"1.3.11",&ok).valid());
    auto asset = latest;
    asset.size = 3;
    asset.digest = QCryptographicHash::hash("abc",QCryptographicHash::Sha256).toHex();
    CHECK(verifyNativeAsset(asset,"abc") && !verifyNativeAsset(asset,"abd") && !verifyNativeAsset(asset,"abcd"));
    QTemporaryDir settings;
    CHECK(settings.isValid());
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat,QSettings::UserScope,settings.path());
    app.setOrganizationName("Hikmetgah-updater-test");
    app.setApplicationName("fixture");
    NativeUpdater first;
    CHECK(first.automatic());
    first.setAutomatic(false);
    NativeUpdater second;
    CHECK(!second.automatic());
    second.setAutomatic(true);
    CHECK(first.automatic());
    return 0;
}
