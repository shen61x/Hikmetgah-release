#include "videoengine.h"
#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QStandardPaths>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <cmath>
#include <cstdio>
#include <unistd.h>
#include <sys/prctl.h>
#include <signal.h>
namespace {
QString tool(const QString &name) {
    const auto system="/usr/bin/"+name;
    if (QFileInfo(system).isExecutable()) return system;
    return QStandardPaths::findExecutable(name,{"/usr/local/bin","/usr/bin","/bin"});
}
QStringList localInput(const QString &path) {
    return {"-protocol_whitelist","file,pipe","-f","mov","-enable_drefs","0","-use_absolute_path","0","-i",path};
}
constexpr qint64 maxBytes=10LL*1000*1000*1000;
constexpr qint64 maxDuration=2LL*60*60*1000;
}
VideoEngine::VideoEngine(QObject *parent):QObject(parent) {
    const pid_t parentId=getpid();
    process_.setChildProcessModifier([parentId]{
        if(prctl(PR_SET_PDEATHSIG,SIGTERM)!=0 || getppid()!=parentId) _exit(125);
    });
    auto env=QProcessEnvironment::systemEnvironment();
    env.remove("LD_LIBRARY_PATH"); env.remove("QT_PLUGIN_PATH"); process_.setProcessEnvironment(env);
    watchdog_.setInterval(500);
    connect(&watchdog_,&QTimer::timeout,this,[this]{
        if (!busy()) return;
        const bool tooBig=exporting_ && job_ && QFileInfo(job_->filePath(gif_?"clip.gif":"clip.mp4")).size()>(gif_?100LL*1024*1024:maxBytes);
        if (QDateTime::currentMSecsSinceEpoch()>deadline_ || tooBig) { timedOut_=true; process_.kill(); }
    });
    connect(&process_,&QProcess::readyReadStandardOutput,this,&VideoEngine::consume);
    connect(&process_,&QProcess::readyReadStandardError,this,&VideoEngine::consume);
    connect(&process_,&QProcess::started,this,[this]{emit changed();});
    connect(&process_,&QProcess::errorOccurred,this,[this](QProcess::ProcessError e){if(e==QProcess::FailedToStart) finished(false);});
    connect(&process_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,
        [this](int code,QProcess::ExitStatus s){finished(code==0&&s==QProcess::NormalExit);});
}
VideoEngine::~VideoEngine(){disconnect(&process_,nullptr,this,nullptr);if(busy()){process_.kill();process_.waitForFinished(700);}}
bool VideoEngine::toolsAvailable() const {return !tool("ffmpeg").isEmpty()&&!tool("ffprobe").isEmpty();}
void VideoEngine::clear(){if(busy())return;source_.clear();duration_=0;name_.clear();candidate_.clear();state("idle");}
bool VideoEngine::select(const QUrl &url) {
    if(busy()||!url.isLocalFile())return false;
    const QFileInfo f(url.toLocalFile());
    if(!f.isFile()||!f.isReadable()||f.size()<=0||f.size()>maxBytes||!QStringList{"mp4","mov","m4v"}.contains(f.suffix().toLower())){state("invalid");return false;}
    if(!toolsAvailable()){state("missing");return false;}
    candidate_=f.canonicalFilePath();source_.clear();duration_=0;name_.clear();
    exporting_=false;cancelled_=timedOut_=false;stdout_.clear();stderr_.clear();progress_=0;
    auto args=QStringList{"-v","error","-show_entries","format=duration:stream=codec_type,width,height","-of","json"}+localInput(candidate_);
    deadline_=QDateTime::currentMSecsSinceEpoch()+15000;watchdog_.start();
    process_.start(tool("ffprobe"),args,QIODevice::ReadOnly);state("probing");return true;
}
bool VideoEngine::sourceUnchanged() const {
    QFileInfo f(source_.toLocalFile());return !source_.isEmpty()&&f.isFile()&&f.size()==sourceBytes_&&f.lastModified()==sourceModified_;
}
bool VideoEngine::safeTarget(const QString &path,const QString &format) const {
    QFileInfo f(path);
    return QDir::isAbsolutePath(path)&&f.suffix().toLower()==format&&!f.isSymLink()&&!f.isDir()&&
        f.absoluteFilePath()!=QFileInfo(source_.toLocalFile()).absoluteFilePath()&&
        f.canonicalFilePath()!=source_.toLocalFile()&&QFileInfo(f.absolutePath()).isDir();
}
bool VideoEngine::exportClip(qint64 startMs,qint64 endMs,const QUrl &url){return exportSegment(startMs,endMs,url,false);}
bool VideoEngine::exportGif(qint64 startMs,qint64 endMs,const QUrl &url){return exportSegment(startMs,endMs,url,true);}
bool VideoEngine::exportSegment(qint64 startMs,qint64 endMs,const QUrl &url,bool gif){
    if(busy()||!url.isLocalFile()||!sourceUnchanged()||!safeTarget(url.toLocalFile(),gif?"gif":"mp4")||
        startMs<0||endMs>duration_||endMs-startMs<100||(gif&&endMs-startMs>10000)){state("invalid");return false;}
    if(!toolsAvailable()){state("missing");return false;}
    destination_=QFileInfo(url.toLocalFile()).absoluteFilePath();
    job_=std::make_unique<QTemporaryDir>(QFileInfo(destination_).absolutePath()+"/.hikmetgah-video-XXXXXX");
    if(!job_->isValid()){state("error");return false;}
    clipMs_=endMs-startMs;exporting_=true;gif_=gif;cancelled_=timedOut_=false;stdout_.clear();stderr_.clear();progress_=0;
    auto sec=[](qint64 ms){return QString::number(double(ms)/1000.,'f',3);};
    QStringList args{"-nostdin","-hide_banner","-loglevel","error","-nostats","-ss",sec(startMs)};
    if(gif)args+=QStringList{"-t",sec(clipMs_)};
    args+=localInput(source_.toLocalFile());
    if(gif) {
        // Limit to the chosen segment before palette generation; max 100 frames.
        args+=QStringList{"-t",sec(clipMs_),"-filter_complex_threads","1","-filter_complex",
            "[0:v:0]fps=10,scale=480:480:force_original_aspect_ratio=decrease:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a[out]",
            "-map","[out]","-an","-map_metadata","-1","-map_chapters","-1","-loop","0","-threads","2",
            "-progress","pipe:1","-f","gif",job_->filePath("clip.gif")};
    } else args+=QStringList{"-t",sec(clipMs_),"-map","0:v:0","-map","0:a?","-map_metadata","-1","-map_chapters","-1",
        "-c:v","libx264","-preset","veryfast","-crf","20","-pix_fmt","yuv420p","-vf","scale=trunc(iw/2)*2:trunc(ih/2)*2",
        "-threads","4","-c:a","aac","-b:a","192k","-movflags","+faststart","-progress","pipe:1","-f","mp4",job_->filePath("clip.mp4")};
    deadline_=QDateTime::currentMSecsSinceEpoch()+qBound(120000LL,clipMs_*3+60000LL,6LL*60*60*1000);
    watchdog_.start();process_.start(tool("ffmpeg"),args,QIODevice::ReadOnly);state("exporting");return true;
}
void VideoEngine::consume(){
    stdout_+=process_.readAllStandardOutput();stderr_+=process_.readAllStandardError();
    if(stderr_.size()>16384)stderr_=stderr_.right(16384);
    if(!exporting_){if(stdout_.size()>2*1024*1024){timedOut_=true;process_.kill();}return;}
    static const QRegularExpression us("out_time_us=([0-9]+)");
    auto m=us.globalMatch(QString::fromUtf8(stdout_));
    while(m.hasNext())progress_=qMax(progress_,qBound(0.,m.next().captured(1).toDouble()/(clipMs_*1000.),1.));
    if(stdout_.size()>32768)stdout_=stdout_.right(32768);
    emit changed();
}
void VideoEngine::cancel(){if(busy()){cancelled_=true;process_.kill();}}
void VideoEngine::finished(bool ok){
    watchdog_.stop();consume();
    if(cancelled_){job_.reset();state("cancelled");return;}
    if(timedOut_){job_.reset();state("timeout");return;}
    if(!ok){job_.reset();state("error");return;}
    if(exporting_){
        const auto output=job_?job_->filePath(gif_?"clip.gif":"clip.mp4"):QString{};
        QFileInfo f(output);
        if(!sourceUnchanged()||!safeTarget(destination_,gif_?"gif":"mp4")||!f.isFile()||f.size()<=0||f.size()>(gif_?100LL*1024*1024:maxBytes)||
           ::rename(QFile::encodeName(output).constData(),QFile::encodeName(destination_).constData())!=0){job_.reset();state("error");return;}
        job_.reset();progress_=1;state("saved");return;
    }
    const auto json=QJsonDocument::fromJson(stdout_).object();
    const auto seconds=json["format"].toObject()["duration"].toString().toDouble();
    bool video=false;
    for(const auto &item:json["streams"].toArray()){const auto s=item.toObject();if(s["codec_type"].toString()=="video"&&
      s["width"].toInt()>0&&s["height"].toInt()>0&&s["width"].toInt()<=7680&&s["height"].toInt()<=4320)video=true;}
    if(!video||!std::isfinite(seconds)||seconds<=0||seconds>7200.){state("invalid");return;}
    const QFileInfo info(candidate_);source_=QUrl::fromLocalFile(candidate_);sourceBytes_=info.size();sourceModified_=info.lastModified();
    duration_=qRound64(seconds*1000);name_=info.fileName();state("ready");
}
