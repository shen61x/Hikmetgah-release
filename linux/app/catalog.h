#pragma once
#include <QObject>
#include <QUrl>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QNetworkReply>
#include <QSaveFile>
#include <QCryptographicHash>
#include <QVariantList>
#include <QJsonArray>
#include <QJsonObject>
#include <QHash>
#include <QElapsedTimer>
#include <QProcess>
#include <memory>
#include "advisor.h"

class Catalog final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString downloadDirectory READ downloadDirectory NOTIFY changed)
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)
    Q_PROPERTY(QVariantList installed READ installed NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(double received READ received NOTIFY changed)
    Q_PROPERTY(double total READ total NOTIFY changed)
    Q_PROPERTY(double transferred READ transferred NOTIFY changed)
    Q_PROPERTY(double remaining READ remaining NOTIFY changed)
    Q_PROPERTY(double ramGiB READ ramGiB CONSTANT)
    Q_PROPERTY(QString cpuName READ cpuName CONSTANT)
    Q_PROPERTY(int cpuThreads READ cpuThreads CONSTANT)
    Q_PROPERTY(QString gpuInfo READ gpuInfo CONSTANT)
public:
    explicit Catalog(QObject *parent = nullptr);
    QString downloadDirectory() const { return directory_; }
    Q_INVOKABLE bool setDownloadDirectory(const QUrl &folder);
    Q_INVOKABLE bool resetDownloadDirectory();
    QVariantList items() const { return items_; }
    QVariantList installed() const;
    double ramGiB() const { return double(ramBytes_) / 1073741824.0; }
    QString cpuName() const;
    int cpuThreads() const;
    QString gpuInfo() const;
    // Estimate before the download. engine: 0 unknown, 1 reports a GPU, 2 CPU only.
    Q_INVOKABLE QVariantMap advice(const QVariantMap &row, int context, int engine) const;
    Q_PROPERTY(QString gpuName READ gpuName NOTIFY changed)
    QString gpuName() const { return gpu_.name; }
    static QVariantMap hubMetadata(const QJsonObject &row);
    static QString ramFit(qint64 bytes, qint64 ram);
    static bool codingModel(const QString &name, const QJsonArray &tags);
    static QVariantList variants(const QJsonArray &, const QString &repo, const QString &rev);
    QString state() const { return state_; }
    double received() const { return double(received_); }
    double total() const { return double(total_); }
    Q_INVOKABLE void recommend(bool coding);
    Q_INVOKABLE void search(const QString &, bool coding);
    Q_INVOKABLE void files(const QString &repo, const QString &revision);
    Q_INVOKABLE void download(int index);
    double transferred() const { return double(transferred_); }
    double remaining() const { return double(qMax(qint64(0), missing_ - transferred_)); }
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void use(const QString &path);
    Q_INVOKABLE bool remove(const QString &path);
signals:
    void changed();
    void saved(const QUrl &path);
    void useRequested(const QUrl &path);
private:
    void readNvidiaMemory();
    Advisor::Gpu gpu_;
    QProcess nvidia_;
    QNetworkReply *get(const QUrl &, bool redirect = false);
    void reset();
    struct RecommendationRun;
    void checkCandidates(const std::shared_ptr<RecommendationRun> &run);
    void fetchTree(const QUrl &, const QString &repo, const QString &rev, QJsonArray rows = {}, int depth = 0);
    QVariantList modelDirectories() const;
    QString bundleDirectory(const QVariantMap &) const;
    QString localFile(const QVariantMap &) const;
    void refreshLocal();
    void downloadPart();
    bool downloading() const { return bool(transfer_); }
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> lookup_, transfer_;
    std::unique_ptr<QSaveFile> file_;
    std::unique_ptr<QCryptographicHash> hash_;
    QVariantList items_;
    QHash<QString,QVariantMap> metadata_;
    mutable QHash<QString,QVariantMap> localMetadata_;
    QVariantMap localMetadata(const QString &path) const;
    int generation_ = 0;
    qint64 ramBytes_ = 0;
    QString directory_, defaultDirectory_, external_, state_ = "idle", target_, groupDir_, groupRepo_, groupRevision_;
    QStringList previousDirectories_;
    bool changeDirectory(const QString &path);
    QVariantList queue_;
    QVariantMap activeVariant_;
    int partIndex_ = 0;
    qint64 partReceived_ = 0, expectedSize_ = 0;
    QByteArray expectedHash_, magic_;
    qint64 received_ = 0, total_ = 0;
    qint64 transferred_ = 0, missing_ = 0;
    QElapsedTimer transferUiClock_;
    bool aborted_ = false, writeError_ = false;
};
