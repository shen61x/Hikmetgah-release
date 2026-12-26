#pragma once
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QUrl>
#include <QTemporaryDir>
#include <QDateTime>
#include <memory>

class VideoEngine final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QUrl source READ source NOTIFY changed)
    Q_PROPERTY(QString name READ name NOTIFY changed)
    Q_PROPERTY(qint64 duration READ duration NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool toolsAvailable READ toolsAvailable NOTIFY changed)
    Q_PROPERTY(double progress READ progress NOTIFY changed)
public:
    explicit VideoEngine(QObject *parent=nullptr);
    ~VideoEngine() override;
    QUrl source() const { return source_; }
    QString name() const { return name_; }
    qint64 duration() const { return duration_; }
    QString status() const { return status_; }
    bool busy() const { return process_.state()!=QProcess::NotRunning; }
    bool toolsAvailable() const;
    double progress() const { return progress_; }
    Q_INVOKABLE bool select(const QUrl &);
    Q_INVOKABLE bool exportClip(qint64 startMs,qint64 endMs,const QUrl &);
    Q_INVOKABLE bool exportGif(qint64 startMs,qint64 endMs,const QUrl &);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void clear();
signals:
    void changed();
private:
    void consume();
    void finished(bool ok);
    bool sourceUnchanged() const;
    bool safeTarget(const QString &,const QString &format) const;
    bool exportSegment(qint64 startMs,qint64 endMs,const QUrl &,bool gif);
    void state(const QString &status) { status_=status; emit changed(); }
    QProcess process_;
    QTimer watchdog_;
    QUrl source_;
    QString name_,status_="idle",candidate_,destination_;
    qint64 duration_=0, sourceBytes_=0, clipMs_=0, deadline_=0;
    QDateTime sourceModified_;
    QByteArray stdout_,stderr_;
    std::unique_ptr<QTemporaryDir> job_;
    bool exporting_=false,gif_=false,cancelled_=false,timedOut_=false;
    double progress_=0;
};
