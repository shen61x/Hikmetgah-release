#pragma once
#include <QObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QProcess>
#include <QJsonArray>
#include <QJsonObject>
#include <QVariantList>
#include <QVariantMap>
#include <QElapsedTimer>
#include <QUrl>
#include <functional>
#include <memory>
#include <QTemporaryDir>
#include <QFile>
#include "executionmode.h"

class QNetworkReply;

class Desktop final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString area READ area WRITE setArea NOTIFY changed)
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY changed)
    Q_PROPERTY(QString draft READ draft WRITE setDraft NOTIFY changed)
    Q_PROPERTY(QString reasoning READ reasoning WRITE setReasoning NOTIFY changed)
    Q_PROPERTY(QString activeId READ activeId NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString modelName READ modelName NOTIFY changed)
    Q_PROPERTY(QString metrics READ metrics NOTIFY changed)
    Q_PROPERTY(QVariantMap tokenMetrics READ tokenMetrics NOTIFY changed)
    Q_PROPERTY(QString modelPath READ modelPath NOTIFY changed)
    Q_PROPERTY(QVariantList attachments READ attachments NOTIFY changed)
    Q_PROPERTY(bool importing READ importing NOTIFY changed)
    Q_PROPERTY(QVariantList chats READ chats NOTIFY changed)
    Q_PROPERTY(QVariantList turns READ turns NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool checkingServer READ checkingServer NOTIFY probeChanged)
    Q_PROPERTY(bool ownsServer READ ownsServer NOTIFY changed)
    Q_PROPERTY(bool modelTransition READ modelTransition NOTIFY changed)
    Q_PROPERTY(bool mtpActive READ mtpActive NOTIFY changed)
    Q_PROPERTY(QString runtimePath READ runtimePath NOTIFY changed)
    Q_PROPERTY(QString runtimeConfigError READ runtimeConfigError NOTIFY changed)
    Q_PROPERTY(QString executionMode READ executionMode NOTIFY changed)
    Q_PROPERTY(QString serverErrorDetails READ serverErrorDetails NOTIFY changed)
    Q_PROPERTY(bool serverLogAvailable READ serverLogAvailable NOTIFY changed)
    Q_PROPERTY(QString runtimeInstallStatus READ runtimeInstallStatus NOTIFY changed)
    Q_PROPERTY(QString runtimeInstallLog READ runtimeInstallLog NOTIFY changed)
    Q_PROPERTY(bool runtimeInstalling READ runtimeInstalling NOTIFY changed)
    Q_PROPERTY(int port READ port WRITE setPort NOTIFY changed)
    Q_PROPERTY(int contextSize READ contextSize WRITE setContextSize NOTIFY changed)
    Q_PROPERTY(int maxOutput READ maxOutput WRITE setMaxOutput NOTIFY changed)
public:
    explicit Desktop(QObject *parent = nullptr);
    ~Desktop() override;
    QString area() const { return area_; }
    QString language() const { return language_; }
    QString draft() const { return drafts_.value(area_); }
    QString reasoning() const { return reasons_.value(area_, "auto"); }
    QString activeId() const { return selected_.value(area_); }
    QString status() const { return status_; }
    QString metrics() const { return metrics_; }
    QVariantMap tokenMetrics() const { return tokenMetrics_; }
    QString modelName() const;
    QString modelPath() const { return modelPath_; }
    QVariantList attachments() const;
    bool importing() const { return importing_; }
    QVariantList chats() const;
    QVariantList turns() const;
    bool busy() const { return bool(reply_) || bool(preflight_); }
    bool ready() const { return ready_; }
    bool checkingServer() const { return bool(probe_); }
    bool modelTransition() const { return stopping_ || status_ == "starting"; }
    bool mtpActive() const { return mtpRequested_ && ready_ && ownsServer(); }
    bool ownsServer() const { return server_.state() != QProcess::NotRunning; }
    QString runtimePath() const;
    // Explicitly configured engine path that cannot be executed; empty if none.
    QString runtimeConfigError() const;
    QString executionMode() const { return ready_ ? (ownsServer() ? executionMode_ : QStringLiteral("external")) : QString{}; }
    QString serverErrorDetails() const;
    bool serverLogAvailable() const;
    Q_INVOKABLE bool openServerLog() const;
    QString runtimeInstallStatus() const { return runtimeInstallStatus_; }
    QString runtimeInstallLog() const { return runtimeInstallLog_; }
    bool runtimeInstalling() const { return runtimeInstalling_; }
    int port() const { return port_; }
    int contextSize() const { return context_; }
    int maxOutput() const { return maxOutput_; }
    void appendImageResult(QString prompt,QString id,int width,int height,double seconds);
    void setArea(const QString &);
    void setLanguage(const QString &);
    void setDraft(const QString &);
    void setReasoning(const QString &);
    void setPort(int);
    void setContextSize(int);
    void setMaxOutput(int);
    Q_INVOKABLE void newChat();
    Q_INVOKABLE void selectChat(const QString &);
    Q_INVOKABLE void deleteChat(const QString &);
    Q_INVOKABLE void copy(const QString &);
    Q_INVOKABLE bool exportReply(const QUrl &file, const QString &text);
    Q_INVOKABLE void regenerate();
    Q_INVOKABLE void setModelFile(const QUrl &);
    Q_INVOKABLE void useModel(const QUrl &);
    Q_INVOKABLE void forgetModel(const QString &);
    Q_INVOKABLE void attachFiles(const QList<QUrl> &);
    Q_INVOKABLE void removeAttachment(int index);
    Q_INVOKABLE void probe();
    Q_INVOKABLE void startServer();
    Q_INVOKABLE bool selectRuntime(const QUrl &file);
    Q_INVOKABLE void resetRuntime();
    Q_INVOKABLE void installRuntime();
    Q_INVOKABLE void cancelRuntimeInstall();
    Q_INVOKABLE void stopServer();
    Q_INVOKABLE void send();
    Q_INVOKABLE void cancel();
signals:
    void changed();
    void probeChanged();
private:
    QNetworkRequest request(const QString &path) const;
    int indexFor(const QString &id) const;
    void append(const QString &role, const QString &text, const QJsonArray &files = {});
    void updateAnswer(const QString &suffix);
    void parseStream();
    void issueCompletion(const QJsonObject &payload);
    void finishCompletion(const QString &note);
    void refreshMetrics();
    void restoreSelectedMetrics();
    QString runningAnswer() const;
    void noteLastTurn(const QString &note);
    void checkInferenceJson(const QString &path, const QJsonObject &body,
                            std::function<void(const QJsonObject &)> done, bool postflight = false);
    void beginCompletion(QJsonObject payload, const QString &userText, const QJsonArray &files);

    void save() const;
    void restore();
    void setStatus(const QString &);
    void stopOwnedProcess();
    void clearProbe();
    void launchModelProcess(bool mtp);
    QString serverLogPath() const;
    bool prepareServerLog();
    void drainServerOutput();
    void writeServerLog(const QByteArray &bytes);
    void closeServerLog();
    void refreshExecutionMode();
    QNetworkAccessManager net_;
    QPointer<QNetworkReply> reply_, probe_, preflight_;
    QProcess server_, runtimeInstaller_;
    QFile serverLog_;
    QByteArray serverLogTail_;
    ExecutionMode::StartupEvidence serverExecutionEvidence_;
    ExecutionMode::StartupLogGate serverLogGate_;
    QString serverLogError_, executionMode_ = "unknown";
    std::unique_ptr<QTemporaryDir> runtimeTemp_;
    QString runtimeOverride_, runtimeInstallStatus_, runtimeInstallLog_;
    bool launchOptionsUnknown_ = false;
    bool runtimeInstalling_ = false, runtimeCancelled_ = false;
    void finishRuntimeInstall(bool ok);
    QJsonArray history_;
    QHash<QString, QString> selected_, drafts_, reasons_, areaModels_;
    QHash<QString, QJsonArray> pendingFiles_;
    QString area_ = "chat", language_ = "de", status_ = "offline", metrics_,
        modelPath_, activeModel_, runningChat_, storage_;
    QByteArray buffer_;
    QString finishReason_, queuedModel_, launchRuntime_;
    QStringList launchArguments_;
    bool stopping_ = false, mtpRequested_ = false;
    quint64 serverGeneration_ = 0;
    QVariantMap tokenMetrics_;
    QElapsedTimer responseTimer_;
    bool sawThinking_ = false;
    int port_ = 8080, context_ = 4096, maxOutput_ = 0;
    bool importing_ = false, ready_ = false, cancelled_ = false, sawPayload_ = false;
};
