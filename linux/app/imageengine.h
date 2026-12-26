#pragma once
#include <QObject>
#include <QProcess>
#include <QTemporaryDir>
#include <QElapsedTimer>
#include <QTimer>
#include <QUrl>
#include <QImage>
#include <memory>

class ImageEngine final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString recipe READ recipe WRITE setRecipe NOTIFY changed)
    Q_PROPERTY(QString checkpoint READ checkpoint NOTIFY changed)
    Q_PROPERTY(QString encoder READ encoder NOTIFY changed)
    Q_PROPERTY(QString vae READ vae NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString backend READ backend NOTIFY changed)
    Q_PROPERTY(bool hasWeights READ hasWeights NOTIFY changed)
    Q_PROPERTY(bool runtimeAvailable READ runtimeAvailable NOTIFY changed)
    Q_PROPERTY(bool running READ running NOTIFY changed)
    Q_PROPERTY(int step READ step NOTIFY changed)
    Q_PROPERTY(double seconds READ seconds NOTIFY changed)
    Q_PROPERTY(QUrl result READ result NOTIFY changed)
    Q_PROPERTY(bool printing READ printing NOTIFY changed)
    Q_PROPERTY(QString printStatus READ printStatus NOTIFY changed)
    Q_PROPERTY(double printProgress READ printProgress NOTIFY changed)
    Q_PROPERTY(bool referenceSupported READ referenceSupported NOTIFY changed)
    Q_PROPERTY(QUrl reference READ reference NOTIFY changed)
public:
    explicit ImageEngine(QObject *parent = nullptr);
    ~ImageEngine() override;
    QString recipe() const { return recipe_; }
    void setRecipe(const QString &);
    QString checkpoint() const { return checkpoint_; }
    QString encoder() const { return encoder_; }
    QString vae() const { return vae_; }
    QString status() const { return status_; }
    QString backend() const { return backend_; }
    bool hasWeights() const;
    bool runtimeAvailable() const;
    bool running() const { return process_.state() != QProcess::NotRunning || printing(); }
    bool printing() const { return printProcess_.state() != QProcess::NotRunning; }
    QString printStatus() const { return printStatus_; }
    double printProgress() const { return printProgress_; }
    int step() const { return step_; }
    double seconds() const { return seconds_; }
    QUrl result() const { return result_; }
    bool referenceSupported() const { return recipe_ == "sd"; }
    QUrl reference() const { return reference_; }
    Q_INVOKABLE bool selectReference(const QUrl &path);
    Q_INVOKABLE void clearReference();
    Q_INVOKABLE void select(const QString &slot, const QUrl &path);
    void clearSelection();
    Q_INVOKABLE void generate(const QString &prompt, int width, int height, int steps);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE bool save(const QUrl &path);
    Q_INVOKABLE bool savePrint(const QUrl &path, bool pdf);
    Q_INVOKABLE bool startAIPrint(const QUrl &path, bool pdf, const QString &mode);
    Q_INVOKABLE void cancelPrint();
    Q_INVOKABLE bool copy();
signals:
    void changed();
private:
    void notify(const QString &state);
    bool allowedSave(const QUrl &path) const;
    bool writePrint(const QImage &source, const QUrl &path, bool pdf);
    void printFinished(bool success);
    void readPrintProgress();
    void readProgress();
    QString runtimePath() const;
    QProcess process_, printProcess_;
    QTimer printTimeout_;
    QString printStatus_ = "idle";
    double printProgress_ = -1;
    QByteArray printLog_;
    std::unique_ptr<QTemporaryDir> printJob_;
    QUrl printDestination_;
    QSize printInputSize_;
    bool printPdf_ = false, printCancelled_ = false;

    QTimer ticker_;
    QElapsedTimer clock_;
    std::unique_ptr<QTemporaryDir> job_;
    QString recipe_ = "flux", checkpoint_, encoder_, vae_, status_ = "idle", output_, backend_;
    QUrl result_, reference_;
    QImage referenceImage_;
    QString originalReference_, resultSourceReference_;
    std::unique_ptr<QTemporaryDir> referenceJob_;
    QByteArray logTail_;
    double seconds_ = 0;
    int step_ = 0, expectedSteps_ = 0;
    bool cancelled_ = false, sampling_ = false;
};
