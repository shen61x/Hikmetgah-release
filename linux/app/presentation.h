#pragma once
#include <QObject>
#include <QVariantList>
#include <QFile>
#include <QDir>
#include <QRegularExpression>
#include <QTextDocument>
#include <QImageReader>
#include <QImage>
#include <QPainter>
#include <QBuffer>
#include <QTemporaryDir>
#include <QUrl>
#include <QXmlStreamReader>
#include <QSet>
#include <QFileInfo>
#include <QCoreApplication>
#include <QProcess>
#include <QProcessEnvironment>
#include <QTimer>
#include <QDateTime>
#include <QStandardPaths>
#include "acceleration.h"
#include "runtimepath.h"

class PreviewDocument final : public QTextDocument {
protected:
    QVariant loadResource(int, const QUrl &) override { return {}; }
};
class Presentation final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap acceleration READ acceleration NOTIFY accelerationChanged)
public:
    explicit Presentation(QObject *parent=nullptr): QObject(parent) {
        acceleration_={{"state","unchecked"},{"hardwareNpu",Acceleration::npuHardware()}};
        connect(&deviceProbe_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError e) {
            if (e==QProcess::FailedToStart) finishDeviceProbe("failed");
        });
        connect(&deviceProbe_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,
                [this](int code,QProcess::ExitStatus status) {
            if (acceleration_.value("state")!="checking") return;
            if (code!=0 || status!=QProcess::NormalExit) { finishDeviceProbe("failed"); return; }
            acceleration_=Acceleration::parseDevices(deviceProbe_.readAll());
            acceleration_["hardwareNpu"]=Acceleration::npuHardware();
            acceleration_["lastChecked"]=QDateTime::currentDateTime().toString(Qt::ISODateWithMs);
            acceleration_["checkNumber"]=++completedProbes_;
            emit accelerationChanged();
        });
        connect(&deviceProbe_,&QProcess::readyRead,this,[this]{
            if (deviceProbe_.bytesAvailable()>32768) {
                finishDeviceProbe("failed"); deviceProbe_.kill();
            }
        });
        connect(&webPreview_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) emit webPreviewFailed();
        });
        connect(&webPreview_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this,
                [this](int code,QProcess::ExitStatus status) {
            if (!closing_ && (code!=0 || status!=QProcess::NormalExit)) emit webPreviewFailed();
        });
    }
    ~Presentation() override {
        closing_=true;
        if (deviceProbe_.state()!=QProcess::NotRunning) {
            deviceProbe_.kill(); deviceProbe_.waitForFinished(700);
        }
        if (webPreview_.state()!=QProcess::NotRunning) {
            webPreview_.terminate();
            if (!webPreview_.waitForFinished(700)) { webPreview_.kill(); webPreview_.waitForFinished(700); }
        }
    }
    QVariantMap acceleration() const { return acceleration_; }
    Q_INVOKABLE QString npuEvidence(const QVariantMap &row) const { return Acceleration::upstreamEvidence(row); }
    Q_INVOKABLE void probeAcceleration() {
        if (deviceProbe_.state()!=QProcess::NotRunning) return;
        auto runtime=RuntimePath::selected();
        if (!QDir::isAbsolutePath(runtime) || !QFileInfo(runtime).isExecutable()) {
            finishDeviceProbe("missing"); return;
        }
        finishDeviceProbe("checking");
        deviceProbe_.setProcessChannelMode(QProcess::MergedChannels);
        deviceProbe_.start(runtime,{"--list-devices"},QIODevice::ReadOnly);
        const auto epoch=++probeEpoch_;
        QTimer::singleShot(5000,this,[this,epoch]{
            if (probeEpoch_==epoch && acceleration_.value("state")=="checking") {
                finishDeviceProbe("failed"); deviceProbe_.kill();
            }
        });
    }
    Q_INVOKABLE bool showAnimatedPreview(const QString &input) {
        if (input.isEmpty() || input.size()>200000 || webPreview_.state()!=QProcess::NotRunning) return false;
        QFile script(":/app/preview_webkit.py");
        if (!script.open(QIODevice::ReadOnly) || !QFileInfo("/usr/bin/python3").isExecutable()) return false;
        auto env=QProcessEnvironment::systemEnvironment();
        for (const auto &name: {"LD_LIBRARY_PATH","LD_PRELOAD","PYTHONPATH","PYTHONHOME","GI_TYPELIB_PATH",
                "GTK_PATH","GIO_MODULE_DIR","GIO_EXTRA_MODULES","GDK_PIXBUF_MODULE_FILE","GDK_PIXBUF_MODULEDIR",
                "QT_PLUGIN_PATH","QML2_IMPORT_PATH","QML_IMPORT_PATH","WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS",
                "WEBKIT_FORCE_SANDBOX","APPDIR","APPIMAGE","PYTHONUSERBASE","XDG_DATA_DIRS"})
            env.remove(QString::fromLatin1(name));
        env.insert("PATH","/usr/bin:/bin");
        webPreview_.setProcessEnvironment(env);
        webPreview_.setProgram("/usr/bin/python3");
        webPreview_.setArguments({"-I","-c",QString::fromUtf8(script.readAll())});
        webPreview_.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        webPreview_.start();
        webPreview_.write(input.toUtf8());
        webPreview_.closeWriteChannel();
        return true;
    }
signals:
    void webPreviewFailed();
    void accelerationChanged();
public:
    Q_INVOKABLE QVariantList blocks(const QString &input) const {
        QVariantList result;
        auto raw = input.trimmed();
        if (raw.startsWith("<!doctype html",Qt::CaseInsensitive) || raw.startsWith("<html",Qt::CaseInsensitive) || raw.startsWith("<svg",Qt::CaseInsensitive)) {
            if (raw.endsWith("```")) raw.chop(3);
            result.append(QVariantMap{{"code",true},{"language",raw.startsWith("<svg",Qt::CaseInsensitive)?"svg":"html"},{"text",raw.trimmed()}});
            return result;
        }
        QString buffer, language;
        bool code = false;
        auto flush=[&] {
            if (!buffer.isEmpty()) result.append(QVariantMap{{"code",code},{"language",language},{"text",buffer}});
            buffer.clear();
        };
        for (const auto &line : input.split('\n')) {
            if (line.trimmed().startsWith("```")) {
                flush();
                if (code) { code=false; language.clear(); }
                else { code=true; language=line.trimmed().mid(3).left(32).trimmed().toLower(); }
            } else {
                if (!buffer.isEmpty()) buffer += '\n';
                buffer += line;
            }
        }
        flush();
        return result;
    }
    Q_INVOKABLE QString markdown(const QString &plain) const {
        QStringList rendered;
        for (auto line : plain.toHtmlEscaped().split('\n')) {
            // Transform only escaped text into a short, controlled set of formatting tags.
            line.replace(QRegularExpression("\\*\\*([^*]+)\\*\\*"),"<b>\\1</b>");
            line.replace(QRegularExpression("`([^`]+)`"),"<span style='font-family:monospace;color:#33dff9;'>\\1</span>");
            const auto heading=QRegularExpression("^(#{1,4}) +(.+)$").match(line);
            if (heading.hasMatch()) line="<b><span style='font-size:large;'>"+heading.captured(2)+"</span></b>";
            else if (line.startsWith("- ") || line.startsWith("* ")) line="&#8226; "+line.mid(2);
            rendered.append(line);
        }
        return rendered.join("<br>");
    }
    Q_INVOKABLE QVariantMap hardware() const {
        QVariantMap out;
        QFile proc("/proc/meminfo");
        if (proc.open(QIODevice::ReadOnly)) {
            quint64 total=0,available=0;
            while (true) {
                const auto line=proc.readLine();
                if (line.isEmpty()) break;
                if (line.startsWith("MemTotal:")) total=line.simplified().split(' ').value(1).toULongLong();
                else if (line.startsWith("MemAvailable:")) available=line.simplified().split(' ').value(1).toULongLong();
            }
            if (total && available<=total) {
                out["ramTotal"]=double(total)/1048576.0;
                out["ramUsed"]=double(total-available)/1048576.0;
            }
        }
        QDir drm("/sys/class/drm");
        for (const auto &card : drm.entryList({"card*"},QDir::Dirs|QDir::NoDotAndDotDot)) {
            if (card.contains('-')) continue;
            QFile busy(drm.filePath(card+"/device/gpu_busy_percent"));
            if (busy.open(QIODevice::ReadOnly)) {
                bool ok=false; int pct=busy.readAll().trimmed().toInt(&ok);
                if (ok && pct>=0 && pct<=100) { out["gpu"]=pct; break; }
            }
        }
        QDir hwmon("/sys/class/hwmon");
        for (const auto &dir : hwmon.entryList({"hwmon*"},QDir::Dirs|QDir::NoDotAndDotDot)) {
            const auto base=hwmon.filePath(dir);
            QFile name(base+"/name");
            if (!name.open(QIODevice::ReadOnly)) continue;
            const auto sensor=name.readAll().trimmed();
            if (sensor!="coretemp" && sensor!="k10temp" && sensor!="zenpower") continue;
            QDir sensors(base);
            for (const auto &labelFile : sensors.entryList({"temp*_label"},QDir::Files)) {
                QFile label(sensors.filePath(labelFile));
                if (!label.open(QIODevice::ReadOnly)) continue;
                const auto text=label.readAll().trimmed();
                if (!text.startsWith("Package") && text!="Tctl" && text!="Tdie") continue;
                QFile temp(sensors.filePath(QString(labelFile).replace("_label","_input")));
                if (!temp.open(QIODevice::ReadOnly)) continue;
                bool ok=false; double value=temp.readAll().trimmed().toDouble(&ok)/1000.0;
                if (ok && value>-20 && value<150) { out["cpuTemp"]=value; break; }
            }
            if (out.contains("cpuTemp")) break;
        }
        return out;
    }
    Q_INVOKABLE QUrl preview(const QString &input, const QString &language) {
        if (input.size()>200000 || !temp_.isValid()) return {};
        QImage canvas;
        if (language=="svg" || input.trimmed().startsWith("<svg")) {
            // Static, local-only SVG subset. Never resolve external references, CSS URLs or entities.
            QXmlStreamReader xml(input);
            const QSet<QString> elements{"svg","g","rect","circle","ellipse","path","line","polyline","polygon","text","tspan","defs","linearGradient","radialGradient","stop","title","desc"};
            int count=0;
            while (!xml.atEnd()) {
                const auto token=xml.readNext();
                if (token==QXmlStreamReader::DTD || token==QXmlStreamReader::EntityReference || token==QXmlStreamReader::ProcessingInstruction) return {};
                if (token==QXmlStreamReader::StartElement) {
                    if (++count>2500 || !elements.contains(xml.name().toString())) return {};
                    for (const auto &attr:xml.attributes()) {
                        const auto name=attr.name().toString().toLower(),value=attr.value().toString().toLower();
                        if (name.startsWith("on") || name=="href" || name=="style" || value.contains("url(") || value.contains("http:") || value.contains("https:") || value.contains("file:")) return {};
                    }
                }
            }
            if (xml.hasError()) return {};
            QByteArray bytes=input.toUtf8(); QBuffer buf(&bytes); buf.open(QIODevice::ReadOnly);
            QImageReader reader(&buf,"svg");
            const auto size=reader.size();
            if (!size.isValid() || size.width()>4000 || size.height()>4000) return {};
            reader.setScaledSize(size.scaled(1000,800,Qt::KeepAspectRatio));
            canvas=reader.read();
        } else {
            // QTextDocument is static: no JS or native bridge; all resource requests are rejected.
            PreviewDocument doc;
            doc.setHtml(input);
            doc.setTextWidth(900);
            const int height=qBound(100,int(doc.size().height()),1600);
            canvas=QImage(900,height,QImage::Format_ARGB32_Premultiplied);
            canvas.fill(Qt::white);
            QPainter painter(&canvas);
            doc.drawContents(&painter,QRectF(0,0,900,height));
        }
        if (canvas.isNull()) return {};
        if (!previous_.isEmpty()) QFile::remove(previous_);
        previous_=temp_.filePath(QString("preview-%1.png").arg(++counter_));
        if (!canvas.save(previous_,"PNG")) return {};
        return QUrl::fromLocalFile(previous_);
    }
private:
    void finishDeviceProbe(const QString &state) {
        acceleration_={{"state",state},{"hardwareNpu",Acceleration::npuHardware()}};
        if (state!="checking") {
            acceleration_["lastChecked"]=QDateTime::currentDateTime().toString(Qt::ISODateWithMs);
            acceleration_["checkNumber"]=++completedProbes_;
        }
        emit accelerationChanged();
    }
    QVariantMap acceleration_;
    QProcess deviceProbe_;
    quint64 probeEpoch_=0, completedProbes_=0;
    QProcess webPreview_;
    bool closing_=false;
    QTemporaryDir temp_;
    QString previous_;
    quint64 counter_=0;
};
