#include "wanengine.h"
#include <QFileInfo>
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QPainter>
#include <QRegularExpression>
#include <QProcessEnvironment>
#include <QCryptographicHash>
#include <QtConcurrent/QtConcurrentRun>
#include <unistd.h>
#include <sys/prctl.h>
#include <signal.h>
namespace {
struct Weight {QString path; qint64 size; QByteArray sha;};
bool checkWeight(const Weight &w,const std::shared_ptr<std::atomic_bool> &cancelled){
    QFileInfo info(w.path);QFile f(w.path);
    if(!info.isFile()||info.isSymLink()||info.size()!=w.size||!f.open(QIODevice::ReadOnly))return false;
    QCryptographicHash hash(QCryptographicHash::Sha256);
    while(!f.atEnd()){if(cancelled->load())return false;const auto data=f.read(4<<20);if(data.isEmpty())return false;hash.addData(data);}
    return !cancelled->load()&&hash.result().toHex()==w.sha;
}
}
WanEngine::WanEngine(QObject *p):QObject(p){
    process_.setProcessChannelMode(QProcess::MergedChannels);
    const pid_t parent=getpid();
    process_.setChildProcessModifier([parent]{if(prctl(PR_SET_PDEATHSIG,SIGTERM)!=0||getppid()!=parent)_exit(125);});
    timer_.setInterval(500);
    connect(&timer_,&QTimer::timeout,this,[this]{
        seconds_=clock_.elapsed()/1000.; if(seconds_>(probeOnly_?15.:3600.)&&active_){cancel();}emit changed();
    });
    connect(&verify_,&QFutureWatcher<bool>::finished,this,[this]{
        if(cancelled_->load()){reset("cancelled");return;}
        if(!verify_.result()){reset("weights");return;}
        // Probe the chosen official runtime, never assume that Vulkan exists.
        probing_=true;probeLog_.clear();status_="probing";emit changed();
        process_.start(runtime(),{"--list-devices"},QIODevice::ReadOnly);
    });
    connect(&process_,&QProcess::readyRead,this,&WanEngine::read);
    connect(&process_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus s){finish(code==0&&s==QProcess::NormalExit);});
    connect(&process_,&QProcess::errorOccurred,this,[this](QProcess::ProcessError e){if(e==QProcess::FailedToStart)reset("runtime");});
}
WanEngine::~WanEngine(){if(cancelled_)cancelled_->store(true);disconnect(&process_,nullptr,this,nullptr);if(process_.state()!=QProcess::NotRunning){process_.kill();process_.waitForFinished(700);}if(verify_.isRunning())verify_.waitForFinished();}
QString WanEngine::runtime()const{
    const auto custom=qEnvironmentVariable("HIKMETGAH_WAN_CLI");
    if(QDir::isAbsolutePath(custom)&&QFileInfo(custom).isExecutable())return custom;
    const auto dir=qEnvironmentVariable("APPDIR");
    const auto path=QDir(dir).filePath("usr/lib/hikmetgah/wan/sd-cli");
    return QDir::isAbsolutePath(dir)&&QFileInfo(path).isExecutable()?path:QString{};
}
void WanEngine::selectWeight(const QString &slot,const QUrl &path){if(active_||!path.isLocalFile())return;if(slot=="model")diffusion_=path.toLocalFile();if(slot=="encoder")encoder_=path.toLocalFile();if(slot=="vae")vae_=path.toLocalFile();}
void WanEngine::clearWeights(){if(!active_)diffusion_.clear(),encoder_.clear(),vae_.clear();}
bool WanEngine::selectReference(const QUrl &url){
    if(active_||!url.isLocalFile())return false;QFileInfo f(url.toLocalFile());
    QImageReader reader(f.absoluteFilePath());reader.setAutoTransform(true);const auto size=reader.size();const auto format=reader.format().toLower();
    if(!f.isFile()||f.size()<=0||f.size()>20LL*1024*1024||!size.isValid()||size.width()>4096||size.height()>4096||reader.imageCount()>1||
       !QList<QByteArray>{"png","jpeg","jpg","webp"}.contains(format)){status_="referenceError";emit changed();return false;}
    QImage image=reader.read();auto dir=std::make_unique<QTemporaryDir>();
    if(image.isNull()||!dir->isValid()||!image.scaled(512,512,Qt::KeepAspectRatio,Qt::SmoothTransformation).save(dir->filePath("ref.png"),"PNG")){status_="referenceError";emit changed();return false;}
    ref_=image;refUrl_=QUrl::fromLocalFile(dir->filePath("ref.png"));referenceJob_=std::move(dir);status_="idle";emit changed();return true;
}
void WanEngine::clearReference(){if(active_)return;ref_=QImage();refUrl_.clear();referenceJob_.reset();emit changed();}
bool WanEngine::checkDevice(){
    if(active_)return false;
    if(runtime().isEmpty()||!QFileInfo("/usr/bin/ffmpeg").isExecutable()){status_="runtime";emit changed();return false;}
    cancelled_=std::make_shared<std::atomic_bool>(false);
    auto env=QProcessEnvironment::systemEnvironment();env.insert("LD_LIBRARY_PATH",QFileInfo(runtime()).absolutePath());env.remove("QT_PLUGIN_PATH");
    process_.setProcessEnvironment(env);
    active_=probing_=probeOnly_=true;encoding_=sampling_=false;probeLog_.clear();device_.clear();seconds_=0;clock_.start();timer_.start();status_="probing";emit changed();
    process_.start(runtime(),{"--list-devices"},QIODevice::ReadOnly);return true;
}
bool WanEngine::generate(const QString &prompt,int preset){
    if(active_||preset<0||preset>2||prompt.trimmed().isEmpty())return false;
    if(runtime().isEmpty()||!QFileInfo("/usr/bin/ffmpeg").isExecutable()){status_="runtime";emit changed();return false;}
    width_=(preset==0?128:preset==1?256:320);height_=(preset==0?64:preset==1?128:192);frames_=(preset==0?5:preset==1?9:17);steps_=(preset==0?1:preset==1?8:16);
    const QVector<Weight> weights{
        {diffusion_,3116380512LL,"ab4195ecd022e57455672771d8ec14c2589efc9ddd6b96c3578fbb326797bdbb"},
        {encoder_,3655145312LL,"17cf97a5bbbc60a646d6105b832b6f657ce904a8a1ad970e4b59df0c67584a40"},
        {vae_,1409400960LL,"e40321bd36b9709991dae2530eb4ac303dd168276980d3e9bc4b6e2b75fed156"}};
    job_=std::make_unique<QTemporaryDir>();if(!job_->isValid()){status_="error";emit changed();return false;}
    prompt_=prompt.left(4000);QFile promptFile(job_->filePath("prompt.txt"));
    if(!promptFile.open(QIODevice::WriteOnly)||promptFile.write(prompt_.toUtf8())!=prompt_.toUtf8().size()){status_="error";emit changed();return false;}promptFile.close();
    if(!ref_.isNull()){
        // Preserve the complete reference, padding to the selected video dimensions.
        const auto scaled=ref_.scaled(width_,height_,Qt::KeepAspectRatio,Qt::SmoothTransformation);
        QImage canvas(width_,height_,QImage::Format_RGB888);canvas.fill(Qt::black);
        {QPainter painter(&canvas);painter.drawImage((width_-scaled.width())/2,(height_-scaled.height())/2,scaled);}
        if(!canvas.save(job_->filePath("reference.png"),"PNG")){status_="referenceError";emit changed();return false;}
    }
    cancelled_=std::make_shared<std::atomic_bool>(false);const auto cancel=cancelled_;
    active_=true;encoding_=probing_=sampling_=probeOnly_=false;device_.clear();step_=0;seconds_=0;log_.clear();clock_.start();timer_.start();status_="verifying";
    auto env=QProcessEnvironment::systemEnvironment();env.insert("LD_LIBRARY_PATH",QFileInfo(runtime()).absolutePath());env.remove("QT_PLUGIN_PATH");
    process_.setProcessEnvironment(env);
    verify_.setFuture(QtConcurrent::run([weights,cancel]{for(const auto &w:weights)if(!checkWeight(w,cancel))return false;return true;}));
    emit changed();return true;
}
void WanEngine::startWorker(){
    probing_=false;status_="generating";emit changed();
    QStringList args{"--mode","vid_gen","--diffusion-model",diffusion_,"--t5xxl",encoder_,"--vae",vae_,"--prompt-file",job_->filePath("prompt.txt"),
        "-W",QString::number(width_),"-H",QString::number(height_),"--video-frames",QString::number(frames_),"--fps","8","--steps",QString::number(steps_),
        "--cfg-scale","1","--sampling-method","euler","--flow-shift","3.0","--seed","-1","--offload-to-cpu","--mmap",
        "--backend","diffusion=vulkan0,vae=vulkan0,te=cpu","--vae-tiling","--vae-tile-size","256x256","--conv-direct","auto,vae=on",
        "--flash-attn","on","--auto-fit","off","-o",job_->filePath("frame_%03d.png")};
    if(!ref_.isNull())args<<"-i"<<job_->filePath("reference.png");
    process_.start(runtime(),args,QIODevice::ReadOnly);
}
void WanEngine::read(){
    const auto data=process_.readAll();if(probing_){probeLog_+=data;if(probeLog_.size()>65536)probeLog_=probeLog_.right(65536);return;}
    log_+=data;if(log_.size()>65536)log_=log_.right(65536);
    if(encoding_)return;
    const auto text=QString::fromUtf8(log_);
    const auto pos=text.lastIndexOf("sampling started:",-1,Qt::CaseInsensitive);sampling_=sampling_||pos>=0;
    if(!sampling_)return;
    static const QRegularExpression ratio("(?:^|[^0-9])([0-9]{1,3}) */ *([0-9]{1,3})(?=[^0-9]|$)");
    auto matches=ratio.globalMatch(pos>=0?text.mid(pos):text);
    while(matches.hasNext()){auto m=matches.next();if(m.captured(2).toInt()==steps_)step_=qMax(step_,qMin(steps_,m.captured(1).toInt()));}
    emit changed();
}
void WanEngine::startEncode(){
    // Accept only exact PNG sequence and dimensions, never placeholder frames.
    QDir dir(job_->path());const auto files=dir.entryList({"frame_*.png"},QDir::Files|QDir::NoSymLinks,QDir::Name);
    if(files.size()!=frames_){reset("frames");return;}
    int first=-1;
    for(int i=0;i<files.size();++i){
        static const QRegularExpression pattern("^frame_([0-9]{3})[.]png$");
        const auto m=pattern.match(files[i]);if(!m.hasMatch()){reset("frames");return;}
        const int n=m.captured(1).toInt();if(i==0)first=n;
        QImageReader reader(dir.filePath(files[i]),"png");
        if(n!=first+i||reader.size()!=QSize(width_,height_)||reader.read().isNull()){reset("frames");return;}
    }
    encoding_=true;status_="encoding";emit changed();
    auto env=QProcessEnvironment::systemEnvironment();env.remove("LD_LIBRARY_PATH");env.remove("QT_PLUGIN_PATH");process_.setProcessEnvironment(env);
    process_.start("/usr/bin/ffmpeg",{"-nostdin","-v","error","-framerate","8","-start_number",QString::number(first),"-i",dir.filePath("frame_%03d.png"),
        "-frames:v",QString::number(frames_),"-c:v","libx264","-pix_fmt","yuv420p","-threads","2","-an","-movflags","+faststart",dir.filePath("result.mp4")},QIODevice::ReadOnly);
}
void WanEngine::finish(bool ok){
    read();if(cancelled_&&cancelled_->load()){reset("cancelled");return;}
    if(!ok){reset(probing_?"device":"error");return;}
    if(probing_){
        static const QRegularExpression vk("(?:^|\\n)Vulkan0\\s+([^\\r\\n]+)");
        const auto m=vk.match(QString::fromUtf8(probeLog_));
        if(!m.hasMatch()){reset("device");return;}device_=m.captured(1).trimmed();if(probeOnly_){probing_=probeOnly_=false;reset("ready");return;}startWorker();return;
    }
    if(!encoding_){startEncode();return;}
    const auto file=job_->filePath("result.mp4");
    if(QFileInfo(file).size()<=0){reset("error");return;}
    resultJob_=std::move(job_);result_=QUrl::fromLocalFile(file);active_=false;timer_.stop();step_=steps_;status_="done";emit changed();emit completed(result_);
}
void WanEngine::reset(const QString &status){active_=false;timer_.stop();job_.reset();status_=status;emit changed();}
void WanEngine::cancel(){if(!active_)return;if(cancelled_)cancelled_->store(true);if(process_.state()!=QProcess::NotRunning)process_.kill();}
