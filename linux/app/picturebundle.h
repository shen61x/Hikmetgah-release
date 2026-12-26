#pragma once
#include <QObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QSaveFile>
#include <QCryptographicHash>
#include <QVariantList>
#include <QVector>
#include <QElapsedTimer>
#include <QFutureWatcher>
#include <QTimer>
#include <atomic>
#include <memory>

class PictureBundle : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool installed READ installed NOTIFY changed)
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(double received READ received NOTIFY changed)
    Q_PROPERTY(double total READ total NOTIFY changed)
    Q_PROPERTY(double transferred READ transferred NOTIFY changed)
    Q_PROPERTY(double remaining READ remaining NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
public:
    explicit PictureBundle(const QString &kind = "flux", QObject *parent = nullptr);
    bool installed() const;
    bool running() const { return bool(reply_) || importActive_; }
    double received() const { return double(processed_ + partBytes_); }
    double total() const;
    QString state() const { return state_; }
    Q_INVOKABLE void install();
    double transferred() const { return double(transferred_); }
    double remaining() const { return double(qMax(qint64(0), missing_ - transferred_)); }
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void apply();
    Q_INVOKABLE bool remove();
    Q_INVOKABLE bool importPart(const QString &slot,const QUrl &path);
signals:
    void changed();
    void selected(const QString &slot, const QUrl &path);
    void removed();
private:
    struct Part { const char *slot, *repo, *revision, *path, *filename, *sha; qint64 size; };
    QVector<Part> parts_;
    QString pathFor(const Part &) const;
    bool available(const Part &) const;
    void next();
    void read();
    QNetworkAccessManager manager_;
    QPointer<QNetworkReply> reply_;
    std::unique_ptr<QSaveFile> file_;
    std::unique_ptr<QCryptographicHash> sha_;
    QString root_, state_ = "idle";
    qint64 processed_ = 0, partBytes_ = 0;
    int index_ = 0;
    qint64 transferred_ = 0, missing_ = 0;
    QElapsedTimer transferUiClock_;
    bool cancelled_ = false, writeError_ = false;
    bool wan_ = false, importActive_ = false;
    QFutureWatcher<bool> importWatcher_;
    QTimer importTimer_;
    std::shared_ptr<std::atomic_bool> importCancelled_;
    std::shared_ptr<std::atomic<qint64>> importBytes_;
};

class PictureSearch final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantList items READ items NOTIFY changed)
    Q_PROPERTY(QString state READ state NOTIFY changed)
public:
    using QObject::QObject;
    QVariantList items() const { return items_; }
    QString state() const { return state_; }
    Q_INVOKABLE void search(const QString &term);
signals:
    void changed();
private:
    QNetworkAccessManager net_;
    QPointer<QNetworkReply> reply_;
    QVariantList items_;
    QString state_ = "idle";
};
