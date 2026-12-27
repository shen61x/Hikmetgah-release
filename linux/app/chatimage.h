#pragma once
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <QJsonObject>
#include <QFutureWatcher>
#include <QProcess>
#include <atomic>
#include <memory>

class ChatImage final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString root READ root NOTIFY changed)
    Q_PROPERTY(bool installing READ installing NOTIFY changed)
    Q_PROPERTY(QString setupLog READ setupLog NOTIFY changed)
    Q_PROPERTY(QString setupStatus READ setupStatus NOTIFY changed)
    Q_PROPERTY(QVariantList references READ references NOTIFY changed)
public:
    explicit ChatImage(QObject *parent=nullptr);
    ~ChatImage() override;
    bool running() const{return running_;}
    bool available() const;
    QString status() const{return status_;}
    QString root() const{return root_;}
    bool installing() const{return installing_;}
    QString setupLog() const{return setupLog_;}
    QString setupStatus() const{return setupStatus_;}
    Q_INVOKABLE bool setDownloadDirectory(const QUrl &folder);
    Q_INVOKABLE bool resetDownloadDirectory();
    Q_INVOKABLE bool install(const QString &mode, const QString &torchIndex);
    Q_INVOKABLE void cancelInstall();
    QVariantList references() const{return refs_;}
    Q_INVOKABLE bool addReference(const QUrl &);
    Q_INVOKABLE bool useResult(const QString &id);
    Q_INVOKABLE void removeReference(int);
    Q_INVOKABLE void clearReferences();
    Q_INVOKABLE void refresh(){emit changed();}
    Q_INVOKABLE bool shouldGenerate(const QString &prompt,const QString &mode) const;
    Q_INVOKABLE bool start(const QString &prompt,const QString &mode);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE QUrl imageUrl(const QString &id) const;
    Q_INVOKABLE bool copy(const QString &id) const;
    Q_INVOKABLE bool save(const QString &id,const QUrl &destination) const;
    static QJsonObject graph(const QString &prompt,const QStringList &references,quint64 seed,const QString &model="flux-2-klein-4b-Q4_0.gguf");
signals:
    void changed();
    void completed(QString prompt,QString id,int width,int height,double seconds);
private:
    struct Result { QString id,error;int w=0,h=0;double seconds=0; };
    static Result work(QString root,QString storage,QString prompt,QString mode,QVariantList references,std::shared_ptr<std::atomic_bool> cancelled,std::function<void(QString)> update);
    QString root_,storage_,status_,prompt_,defaultRoot_,setupLog_,setupStatus_;
    QProcess setup_;
    bool installing_=false,setupCancelled_=false;
    bool changeRoot(const QString &path);
    void readSetupLog();
    QVariantList refs_;
    bool running_=false;
    std::shared_ptr<std::atomic_bool> cancelled_;
    QFutureWatcher<Result> watcher_;
};
