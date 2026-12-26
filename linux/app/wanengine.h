#pragma once
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QElapsedTimer>
#include <QTemporaryDir>
#include <QImage>
#include <QFutureWatcher>
#include <QUrl>
#include <atomic>
#include <memory>

class WanEngine final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QUrl reference READ reference NOTIFY changed)
    Q_PROPERTY(QUrl result READ result NOTIFY changed)
    Q_PROPERTY(int step READ step NOTIFY changed)
    Q_PROPERTY(int totalSteps READ totalSteps NOTIFY changed)
    Q_PROPERTY(double seconds READ seconds NOTIFY changed)
    Q_PROPERTY(QString device READ device NOTIFY changed)
public:
    explicit WanEngine(QObject *p=nullptr);
    ~WanEngine() override;
    bool running()const{return active_;}
    QString status()const{return status_;}
    QUrl reference()const{return refUrl_;}
    QUrl result()const{return result_;}
    int step()const{return step_;}
    int totalSteps()const{return steps_;}
    double seconds()const{return seconds_;}
    QString device()const{return device_;}
    QString diagnostic()const{return QString::fromUtf8(log_.right(6000));}
    void selectWeight(const QString &slot,const QUrl &path);
    void clearWeights();
    Q_INVOKABLE bool selectReference(const QUrl &);
    Q_INVOKABLE void clearReference();
    Q_INVOKABLE bool checkDevice();
    Q_INVOKABLE bool generate(const QString &prompt,int preset);
    Q_INVOKABLE void cancel();
signals:
    void changed();
    void completed(const QUrl &);
private:
    void finish(bool ok);
    void read();
    void startWorker();
    void startEncode();
    void reset(const QString &status);
    QString runtime()const;
    QProcess process_;
    QTimer timer_;
    QElapsedTimer clock_;
    QFutureWatcher<bool> verify_;
    std::shared_ptr<std::atomic_bool> cancelled_;
    std::unique_ptr<QTemporaryDir> job_,referenceJob_,resultJob_;
    QString diffusion_,encoder_,vae_,status_="idle",device_,prompt_;
    QImage ref_;
    QUrl refUrl_,result_;
    QByteArray log_,probeLog_;
    bool active_=false,encoding_=false,probing_=false,sampling_=false,probeOnly_=false;
    int width_=0,height_=0,frames_=0,steps_=0,step_=0;
    double seconds_=0;
};
