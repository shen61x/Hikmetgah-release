#pragma once
#include <QObject>
#include <QUrl>
#include <QVariantList>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QNetworkReply>
#include <QCryptographicHash>
#include <QTemporaryFile>
#include <QTemporaryDir>
#include <QElapsedTimer>
#include <QTimer>
#include <QProcess>
#include <QFutureWatcher>
#include <memory>
#include <atomic>

class AudioEngine final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString downloadDirectory READ downloadDirectory NOTIFY changed)
    Q_PROPERTY(QVariantList models READ models NOTIFY changed)
    Q_PROPERTY(int selected READ selected WRITE select NOTIFY changed)
    Q_PROPERTY(QString modelName READ modelName NOTIFY changed)
    Q_PROPERTY(QString modelDetail READ modelDetail NOTIFY changed)
    Q_PROPERTY(bool installed READ installed NOTIFY changed)
    Q_PROPERTY(bool present READ present NOTIFY changed)
    Q_PROPERTY(bool runtimeAvailable READ runtimeAvailable NOTIFY changed)
    Q_PROPERTY(QString missingRuntime READ missingRuntime NOTIFY changed)
    Q_PROPERTY(QString speechLanguage READ speechLanguage WRITE setSpeechLanguage NOTIFY changed)
    Q_PROPERTY(QUrl input READ input NOTIFY changed)
    Q_PROPERTY(QString inputName READ inputName NOTIFY changed)
    Q_PROPERTY(QString transcript READ transcript NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(double progress READ progress NOTIFY changed)
    Q_PROPERTY(double transferred READ transferred NOTIFY changed)
    Q_PROPERTY(double total READ total NOTIFY changed)
    Q_PROPERTY(double rate READ rate NOTIFY changed)
public:
    explicit AudioEngine(QObject *parent = nullptr);
    ~AudioEngine() override;
    QVariantList models() const;
    QString downloadDirectory() const { return root_; }
    Q_INVOKABLE bool setDownloadDirectory(const QUrl &folder);
    Q_INVOKABLE bool resetDownloadDirectory();
    int selected() const { return selected_; }
    void select(int n);
    QString modelName() const;
    QString modelDetail() const;
    bool installed() const;
    bool present() const;
    bool runtimeAvailable() const;
    QString missingRuntime() const;
    QString speechLanguage() const { return speechLanguage_; }
    void setSpeechLanguage(const QString &language);
    QUrl input() const { return input_; }
    QString inputName() const;
    QString transcript() const { return transcript_; }
    QString status() const { return status_; }
    QString error() const { return error_; }
    bool busy() const { return busy_; }
    double progress() const { return progress_; }
    double transferred() const { return double(transferred_); }
    double total() const;
    double rate() const;
    Q_INVOKABLE void chooseMedia(const QUrl &path);
    Q_INVOKABLE void download();
    Q_INVOKABLE void importModel(const QUrl &path);
    Q_INVOKABLE bool removeModel();
    Q_INVOKABLE void transcribe();
    Q_INVOKABLE void cancel();
    Q_INVOKABLE bool save(const QUrl &path, bool srt);
    Q_INVOKABLE void copy();
signals:
    void changed();
private:
    struct ImportResult { QString file; QString error; };
    enum class Operation { Idle, Download, Import, Decode, Whisper };
    QString modelPath(int index) const;
    bool available(int index) const;
    bool prepare();
    bool commit(const QString &temporaryFile);
    void begin(Operation op, const QString &status);
    void finish(const QString &state, const QString &error = {});
    void consumeDownload();
    void startProcess(const QString &program, const QStringList &args);
    void processDone(int code, QProcess::ExitStatus exit);
    void readProcess();
    QString whisperPath() const;
    QString ffmpegPath() const;
    QString root_, defaultRoot_;
    QStringList previousRoots_;
    bool changeDirectory(const QString &path);
    int selected_ = 1;
    QString speechLanguage_ = "auto";
    QString status_ = "idle", error_, transcript_, subtitles_;
    QUrl input_;
    bool busy_ = false, cancelled_ = false, failedWrite_ = false;
    Operation op_ = Operation::Idle;
    double progress_ = -1;
    qint64 transferred_ = 0;
    QElapsedTimer clock_;
    QTimer ticker_;
    QNetworkAccessManager network_;
    QPointer<QNetworkReply> reply_;
    std::unique_ptr<QTemporaryFile> file_;
    std::unique_ptr<QCryptographicHash> sha_;
    QFutureWatcher<ImportResult> importer_;
    std::shared_ptr<std::atomic_bool> importCancelled_;
    std::shared_ptr<std::atomic<qint64>> importBytes_;
    std::unique_ptr<QTemporaryDir> job_;
    QProcess process_;
    QByteArray processTail_;
};

