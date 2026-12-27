#pragma once
#include <QObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QTemporaryDir>
#include <QVersionNumber>
#include <memory>

struct NativeRelease {
    QString version, tag, digest;
    QUrl url;
    qint64 size = 0;
    bool valid() const { return size > 0; }
};
NativeRelease newestNativeRelease(const QByteArray &json, const QString &current, bool *validJson);
bool verifyNativeAsset(const NativeRelease &release, const QByteArray &bytes);
class NativeUpdater : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool automatic READ automatic WRITE setAutomatic NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString version READ version NOTIFY changed)
    Q_PROPERTY(bool nativeInstalled READ nativeInstalled CONSTANT)
public:
    explicit NativeUpdater(QObject *parent = nullptr);
    bool automatic() const;
    void setAutomatic(bool value);
    QString state() const { return state_; }
    QString version() const { return release_.version; }
    bool nativeInstalled() const;
    Q_INVOKABLE void check();
    Q_INVOKABLE void install();
    Q_INVOKABLE void restart();
signals:
    void changed();
private:
    void setState(const QString &state);
    void fetch(const QUrl &url, bool asset, int redirects = 0);
    void verified(const QByteArray &bytes);
    QString installedPath() const;
    NativeRelease release_;
    QString state_ = "idle";
    QNetworkAccessManager network_;
    QProcess process_;
    std::unique_ptr<QTemporaryDir> work_;
};
