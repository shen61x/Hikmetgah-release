#pragma once
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <QJsonObject>
#include <QFutureWatcher>
#include <atomic>
#include <memory>

class ChatImage final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString root READ root CONSTANT)
    Q_PROPERTY(QVariantList references READ references NOTIFY changed)
public:
    explicit ChatImage(QObject *parent=nullptr);
    ~ChatImage() override;
    bool running() const{return running_;}
    bool available() const;
    QString status() const{return status_;}
    QString root() const{return root_;}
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
    QString root_,storage_,status_,prompt_;
    QVariantList refs_;
    bool running_=false;
    std::shared_ptr<std::atomic_bool> cancelled_;
    QFutureWatcher<Result> watcher_;
};
