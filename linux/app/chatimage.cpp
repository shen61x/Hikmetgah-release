#include "chatimage.h"
#include "modelpaths.h"
#include <QStorageInfo>
#include <QProcessEnvironment>
#include <QClipboard>
#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QImageWriter>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QPainter>
#include <QProcess>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <QUuid>
#include <QtConcurrent/QtConcurrentRun>
#include <sys/prctl.h>
#include <signal.h>
#include <unistd.h>

namespace {
QString dataRoot(){
    auto env=qEnvironmentVariable("HIKMETGAH_LINUX_DATA_DIR");
    return !env.isEmpty()&&QDir::isAbsolutePath(env)?env:QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
}
bool validId(const QString &id){return !QUuid(id).isNull()&&QUuid(id).toString(QUuid::WithoutBraces)==id;}
QImage boundedImage(const QString &path,int maxDimension=4096){
    QFileInfo f(path); if(!f.isFile()||f.isSymLink()||f.size()<=0||f.size()>40*1024*1024)return {};
    QImageReader reader(path);reader.setAutoTransform(true);auto s=reader.size();
    if(!s.isValid()||s.width()>maxDimension||s.height()>maxDimension||qint64(s.width())*s.height()>16000000)return {};
    return reader.read();
}
bool saveImage(const QImage &image,const QString &path){
    QSaveFile out(path);out.setDirectWriteFallback(false);
    if(!out.open(QIODevice::WriteOnly))return false;
    out.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner);
    QImageWriter writer(&out,"png");
    if(!writer.write(image)){out.cancelWriting();return false;}
    return out.commit();
}
QString modelName(const QString &root){
    const QStringList names{"flux-2-klein-4b-Q4_K_M.gguf","flux-2-klein-4b-Q4_0.gguf"};
    for(const auto &name:names) {
        QFileInfo f(QDir(root).filePath("engine/models/diffusion_models/"+name));
        if(f.isFile()&&!f.isSymLink()&&f.size()==(name.contains("Q4_K_M")?2604311104LL:2460378560LL))return name;
    } return {};
}
bool engineReady(const QString &root){
    return QFileInfo(QDir(root).filePath("venv/bin/python")).isExecutable()
        &&QFileInfo(QDir(root).filePath("engine/main.py")).isFile()&&!modelName(root).isEmpty()
        &&QFileInfo(QDir(root).filePath("engine/models/text_encoders/Qwen3-4B-Q4_K_M.gguf")).size()==2497281312LL
        &&QFileInfo(QDir(root).filePath("engine/models/vae/flux2-vae.safetensors")).size()==336211292;
}
QString upscaleBase(){
    const auto configured=qEnvironmentVariable("HIKMETGAH_REALESRGAN_DIR");
    if(QDir::isAbsolutePath(configured))return configured;
    auto appdir=qEnvironmentVariable("APPDIR");
    if(!appdir.isEmpty())return QDir(appdir).filePath("usr/lib/hikmetgah/realesrgan");
    return QDir(QCoreApplication::applicationDirPath()).absoluteFilePath("../lib/hikmetgah/realesrgan");
}
QJsonArray link(const char *id,int port=0){return QJsonArray{QString::fromLatin1(id),port};}
bool stop(QProcess &p){if(p.state()==QProcess::NotRunning)return true;p.terminate();if(!p.waitForFinished(1000)){p.kill();return p.waitForFinished(2000);}return true;}
struct ProcessGuard{QProcess &p;~ProcessGuard(){stop(p);}};
void restrictProcess(QProcess &p){
    const pid_t parent=getpid();
    p.setChildProcessModifier([parent]{prctl(PR_SET_PDEATHSIG,SIGTERM);if(getppid()!=parent)_exit(126);});
    p.setStandardInputFile(QProcess::nullDevice());
    p.setStandardOutputFile(QProcess::nullDevice());p.setStandardErrorFile(QProcess::nullDevice());
}
bool waitProcess(QProcess &p,const std::shared_ptr<std::atomic_bool>&cancelled,int ms){
    QElapsedTimer clock;clock.start();
    while(p.state()!=QProcess::NotRunning&&clock.elapsed()<ms&&!cancelled->load())p.waitForFinished(100);
    return p.state()==QProcess::NotRunning&&!cancelled->load()&&p.exitStatus()==QProcess::NormalExit&&p.exitCode()==0;
}
QByteArray request(QNetworkAccessManager &net,quint16 port,const QString &path,const QByteArray &body,const std::shared_ptr<std::atomic_bool>&cancelled){
    QNetworkRequest req(QUrl(QString("http://127.0.0.1:%1/api/%2").arg(port).arg(path)));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    req.setTransferTimeout(10000);req.setHeader(QNetworkRequest::ContentTypeHeader,"application/json");
    auto *reply=body.isEmpty()?net.get(req):net.post(req,body);
    QByteArray result;QEventLoop loop;QTimer timer;timer.setInterval(100);QElapsedTimer elapsed;elapsed.start();
    QObject::connect(&timer,&QTimer::timeout,&loop,[&]{if(cancelled->load()||elapsed.elapsed()>12000)reply->abort();});
    QObject::connect(reply,&QNetworkReply::readyRead,&loop,[&]{result+=reply->readAll();if(result.size()>2*1024*1024)reply->abort();});
    QObject::connect(reply,&QNetworkReply::finished,&loop,&QEventLoop::quit);
    timer.start();if(!reply->isFinished())loop.exec();timer.stop();result+=reply->readAll();
    const int code=reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const bool ok=reply->error()==QNetworkReply::NoError&&code>=200&&code<300&&result.size()<=2*1024*1024;
    delete reply;return ok?result:QByteArray{};
}
QJsonObject node(const char *kind,QJsonObject inputs){return {{"class_type",QString::fromLatin1(kind)},{"inputs",inputs}};}
}
ChatImage::ChatImage(QObject *parent):QObject(parent){
    storage_=dataRoot();defaultRoot_=QDir(storage_).filePath("ComfyUI");root_=ModelPaths::chosen("image", defaultRoot_);
    const auto configured=qEnvironmentVariable("HIKMETGAH_COMFYUI_ROOT");
    if(QDir::isAbsolutePath(configured))root_=defaultRoot_=configured;
    setup_.setProcessChannelMode(QProcess::MergedChannels);
    setup_.setUnixProcessParameters(QProcess::UnixProcessFlag::CreateNewSession);
    connect(&setup_,&QProcess::readyReadStandardOutput,this,&ChatImage::readSetupLog);
    connect(&setup_,qOverload<int,QProcess::ExitStatus>(&QProcess::finished),this,[this](int code,QProcess::ExitStatus exit){
        readSetupLog(); installing_=false;
        setupStatus_=setupCancelled_?"cancelled":code==0&&exit==QProcess::NormalExit&&available()?"ready":"failed";
        emit changed();
    });
    connect(&setup_,&QProcess::errorOccurred,this,[this](QProcess::ProcessError error){
        if(error==QProcess::FailedToStart){installing_=false;setupStatus_="failed";setupLog_=setup_.errorString();emit changed();}
    });
    connect(&watcher_,&QFutureWatcher<Result>::finished,this,[this]{
        const auto r=watcher_.result();running_=false;status_=r.error.isEmpty()?"done":r.error;
        if(!r.id.isEmpty()){refs_.clear();emit completed(prompt_,r.id,r.w,r.h,r.seconds);}emit changed();
    });
}
ChatImage::~ChatImage(){cancelInstall();if(setup_.state()!=QProcess::NotRunning&&!setup_.waitForFinished(3000)){const auto pid=setup_.processId();if(pid>0)kill(-pid,SIGKILL);else setup_.kill();setup_.waitForFinished(3000);}cancel();watcher_.waitForFinished();}
bool ChatImage::changeRoot(const QString &path){
    if(running_||installing_||path.isEmpty()||!qEnvironmentVariable("HIKMETGAH_COMFYUI_ROOT").isEmpty())return false;
    if(!QDir().mkpath(ModelPaths::dataRoot()))return false;
    QSettings settings(ModelPaths::settingFile(),QSettings::IniFormat);
    settings.setValue("image",path);
    settings.setValue("imageVolume",path==defaultRoot_?QByteArray{}:ModelPaths::volume(QFileInfo(path).absolutePath()));
    settings.sync();if(settings.status()!=QSettings::NoError)return false;
    root_=path;setupStatus_.clear();setupLog_.clear();emit changed();return true;
}
bool ChatImage::setDownloadDirectory(const QUrl &url){
    auto folder=ModelPaths::folder(url);if(folder.isEmpty())return false;
    return changeRoot(QDir(folder).filePath("ComfyUI"));
}
bool ChatImage::resetDownloadDirectory(){return changeRoot(defaultRoot_);}
void ChatImage::readSetupLog(){
    setupLog_+=QString::fromUtf8(setup_.readAllStandardOutput()).replace(QChar(13),QChar(10));
    if(setupLog_.size()>8000)setupLog_=setupLog_.right(8000);
    emit changed();
}
bool ChatImage::install(const QString &mode,const QString &torchIndex){
    if(running_||installing_||available()||setup_.state()!=QProcess::NotRunning)return false;
    setupLog_.clear();
    auto fail=[this](QString reason){setupStatus_="failed";setupLog_=reason;emit changed();return false;};
    if(mode!="cpu"&&mode!="gpu")return fail("Invalid backend");
    static const QRegularExpression indexPattern("^https://download\\.pytorch\\.org/whl/(cu[0-9]+|rocm[0-9.]+)$");
    if(mode=="gpu"&&!indexPattern.match(torchIndex).hasMatch())return fail("Official PyTorch wheel index required");
    if(QFileInfo(root_).exists()||QFileInfo(root_).isSymLink())return fail("Existing ComfyUI directory retained. Select another folder or repair it manually.");
    auto parent=QFileInfo(root_).absolutePath();
    if(root_==defaultRoot_&&!QDir().mkpath(parent))return fail("Default folder not writable");
    const QFileInfo info(parent);
    if(!info.isDir()||!info.isWritable()||info.isSymLink()||(root_!=defaultRoot_&&!ModelPaths::onSelectedVolume("image",parent)))return fail("Selected folder unavailable or not writable");
    if(QStorageInfo(parent).bytesAvailable()<12LL*1000*1000*1000)return fail("At least 12 GB free space needed for models and runtime; GPU runtime can need more.");
    for(const auto &name:QStringList{"bash","git","python3","curl","sha256sum","stat"})
        if(QStandardPaths::findExecutable(name).isEmpty())return fail("Missing system dependency: "+name);
    QFile script(":/packaging/setup-comfyui.sh");if(!script.open(QIODevice::ReadOnly))return fail("Setup resource missing");
    auto env=QProcessEnvironment::systemEnvironment();
    env.insert("HIKMETGAH_COMFYUI_ROOT",root_);env.insert("PYTHONUNBUFFERED","1");env.insert("PIP_DISABLE_PIP_VERSION_CHECK","1");
    if(mode=="gpu")env.insert("TORCH_INDEX",torchIndex);else env.remove("TORCH_INDEX");
    setup_.setProcessEnvironment(env);setup_.setWorkingDirectory(parent);
    setupCancelled_=false;installing_=true;setupStatus_="downloading";emit changed();
    setup_.start(QStandardPaths::findExecutable("bash"),{"-s","--","--"+mode});
    setup_.write(script.readAll());setup_.closeWriteChannel();return true;
}
void ChatImage::cancelInstall(){
    if(!installing_)return;setupCancelled_=true;const auto pid=setup_.processId();
    if(pid>0)kill(-pid,SIGTERM);else setup_.terminate();
    QTimer::singleShot(3000,this,[this,pid]{if(installing_&&pid>0&&setup_.processId()==pid)kill(-pid,SIGKILL);});
}
bool ChatImage::available()const{return engineReady(root_);}
bool ChatImage::addReference(const QUrl &url){
    if(running_||refs_.size()>=2||!url.isLocalFile()||boundedImage(url.toLocalFile()).isNull())return false;
    refs_.append(QVariantMap{{"name",QFileInfo(url.toLocalFile()).fileName()},{"url",url}});emit changed();return true;
}
bool ChatImage::useResult(const QString &id){if(running_)return false;auto url=imageUrl(id);if(!url.isLocalFile())return false;refs_.clear();return addReference(url);}
void ChatImage::removeReference(int i){if(!running_&&i>=0&&i<refs_.size()){refs_.removeAt(i);emit changed();}}
void ChatImage::clearReferences(){if(!running_){refs_.clear();emit changed();}}
bool ChatImage::shouldGenerate(const QString &prompt,const QString &mode)const{
    if(mode!="automatic"||!refs_.isEmpty())return true;
    static const QRegularExpression intent(R"(^\s*(erstelle|generiere|zeichne|male|create|generate|draw|paint|çiz|oluştur)\b.{0,80}\b(bild|gemälde|illustration|image|picture|görsel|resim)\b)",QRegularExpression::CaseInsensitiveOption);
    return intent.match(prompt).hasMatch();
}
bool ChatImage::start(const QString &prompt,const QString &mode){
    if(running_||installing_||prompt.toUtf8().size()>4000)return false;
    QString resolved=mode;
    if(resolved=="automatic")resolved=refs_.isEmpty()?"create":refs_.size()==1?"edit":"multi";
    const bool upscale=resolved=="upscale"||resolved=="illustration";
    const int count=refs_.size();
    if((resolved=="create"&&count!=0)||(resolved=="edit"&&count!=1)||(resolved=="multi"&&count!=2)||(resolved=="style"&&(count<1||count>2))||(upscale&&count!=1)||
       (!upscale&&prompt.trimmed().isEmpty())||(!QStringList{"create","edit","multi","style","upscale","illustration"}.contains(resolved))){status_="references";emit changed();return false;}
    if(!upscale&&!available()){status_="missing";emit changed();return false;}
    running_=true;status_="starting";prompt_=prompt;cancelled_=std::make_shared<std::atomic_bool>(false);
    auto update=[this](QString s){QMetaObject::invokeMethod(this,[this,s]{if(running_){status_=s;emit changed();}},Qt::QueuedConnection);};
    watcher_.setFuture(QtConcurrent::run([root=root_,storage=storage_,prompt,resolved,refs=refs_,cancel=cancelled_,update]{return work(root,storage,prompt,resolved,refs,cancel,update);}));
    emit changed();return true;
}
void ChatImage::cancel(){if(cancelled_)cancelled_->store(true);}
QUrl ChatImage::imageUrl(const QString&id)const{
    if(!validId(id))return {};
    const auto path=QDir(storage_).filePath("ChatImages/"+id+".png");
    return QFileInfo(path).isFile()&&!QFileInfo(path).isSymLink()?QUrl::fromLocalFile(path):QUrl{};
}
bool ChatImage::copy(const QString &id)const{auto im=boundedImage(imageUrl(id).toLocalFile());if(im.isNull())return false;QGuiApplication::clipboard()->setImage(im);return true;}
bool ChatImage::save(const QString &id,const QUrl &destination)const{
    if(!destination.isLocalFile()||QFileInfo(destination.toLocalFile()).exists()||QFileInfo(destination.toLocalFile()).isSymLink()||!destination.toLocalFile().endsWith(".png",Qt::CaseInsensitive))return false;
    auto im=boundedImage(imageUrl(id).toLocalFile());return !im.isNull()&&saveImage(im,destination.toLocalFile());
}
QJsonObject ChatImage::graph(const QString &prompt,const QStringList &refs,quint64 seed,const QString &model){
    QJsonObject g{
        {"1",node("UnetLoaderGGUF",{{"unet_name",model}})},
        {"2",node("CLIPLoaderGGUF",{{"clip_name","Qwen3-4B-Q4_K_M.gguf"},{"type","flux2"}})},
        {"3",node("VAELoader",{{"vae_name","flux2-vae.safetensors"}})},
        {"4",node("CLIPTextEncode",{{"clip",link("2")},{"text",prompt}})},
        {"5",node("ConditioningZeroOut",{{"conditioning",link("4")}})},
        {"6",node("EmptyFlux2LatentImage",{{"width",512},{"height",512},{"batch_size",1}})},
        {"7",node("Flux2Scheduler",{{"steps",4},{"width",512},{"height",512}})},
        {"8",node("RandomNoise",{{"noise_seed",qint64(seed&0x1FFFFFFFFFFFFFULL)}})},
        {"9",node("KSamplerSelect",{{"sampler_name","euler"}})},
        {"10",node("CFGGuider",{{"model",link("1")},{"positive",link("4")},{"negative",link("5")},{"cfg",1.0}})},
        {"11",node("SamplerCustomAdvanced",{{"noise",link("8")},{"guider",link("10")},{"sampler",link("9")},{"sigmas",link("7")},{"latent_image",link("6")}})},
        {"12",node("VAEDecode",{{"samples",link("11")},{"vae",link("3")}})},
        {"13",node("SaveImage",{{"images",link("12")},{"filename_prefix","Hikmetgah"}})}};
    if(refs.size()>0){
        g["14"]=node("LoadImage",{{"image",refs[0]}});
        g["15"]=node("ImageScaleToTotalPixels",{{"image",link("14")},{"upscale_method","area"},{"megapixels",.262144},{"resolution_steps",16}});
        g["16"]=node("GetImageSize",{{"image",link("15")}});
        g["17"]=node("VAEEncode",{{"pixels",link("15")},{"vae",link("3")}});
        g["18"]=node("ReferenceLatent",{{"conditioning",link("4")},{"latent",link("17")}});
        g["19"]=node("ReferenceLatent",{{"conditioning",link("5")},{"latent",link("17")}});
        g["6"]=node("EmptyFlux2LatentImage",{{"width",link("16")},{"height",link("16",1)},{"batch_size",1}});
        g["7"]=node("Flux2Scheduler",{{"steps",4},{"width",link("16")},{"height",link("16",1)}});
        g["10"]=node("CFGGuider",{{"model",link("1")},{"positive",link("18")},{"negative",link("19")},{"cfg",1.0}});
        if(refs.size()==2){
            g["21"]=node("LoadImage",{{"image",refs[1]}});
            g["22"]=node("ImageScaleToTotalPixels",{{"image",link("21")},{"upscale_method","area"},{"megapixels",.262144},{"resolution_steps",16}});
            g["23"]=node("VAEEncode",{{"pixels",link("22")},{"vae",link("3")}});
            g["24"]=node("ReferenceLatent",{{"conditioning",link("18")},{"latent",link("23")}});
            g["25"]=node("ReferenceLatent",{{"conditioning",link("19")},{"latent",link("23")}});
            g["10"]=node("CFGGuider",{{"model",link("1")},{"positive",link("24")},{"negative",link("25")},{"cfg",1.0}});
        }
    }return g;
}
ChatImage::Result ChatImage::work(QString root,QString storage,QString prompt,QString mode,QVariantList refs,std::shared_ptr<std::atomic_bool>cancelled,std::function<void(QString)> update){
    QElapsedTimer clock;clock.start();QTemporaryDir job;if(!job.isValid())return {{},"error"};
    const auto fail=[&](QString code){return Result{{},cancelled->load()?"cancelled":code};};
    const bool upscale=mode=="upscale"||mode=="illustration";
    QStringList names;
    if(!QDir().mkpath(job.filePath("input"))||!QDir().mkpath(job.filePath("output"))||!QDir().mkpath(job.filePath("temp"))||!QDir().mkpath(job.filePath("user")))return fail("error");
    QSize original;
    for(int i=0;i<refs.size();++i){
        auto im=boundedImage(refs[i].toMap()["url"].toUrl().toLocalFile(),upscale?1024:4096);
        if(im.isNull()||cancelled->load())return fail("reference");
        original=im.size();if(!upscale&&qMax(im.width(),im.height())>1024)im=im.scaled(1024,1024,Qt::KeepAspectRatio,Qt::SmoothTransformation);
        QImage opaque(im.size(),QImage::Format_RGB888);opaque.fill(Qt::white);{QPainter painter(&opaque);painter.drawImage(0,0,im);}
        const auto name=QString("ref%1.png").arg(i);names<<name;
        if(!saveImage(opaque,job.filePath("input/"+name)))return fail("reference");
    }
    QString output;
    if(upscale){
        const auto base=upscaleBase(),bin=QDir(base).filePath("realesrgan-ncnn-vulkan"),models=QDir(base).filePath("models");
        const auto model=mode=="upscale"?"realesrgan-x4plus":"realesrgan-x4plus-anime";
        if(!QFileInfo(bin).isExecutable()||!QFileInfo(QDir(models).filePath(QString(model)+".bin")).isFile())return fail("upscaleMissing");
        QProcess p;restrictProcess(p);ProcessGuard guard{p};auto env=QProcessEnvironment::systemEnvironment();env.remove("LD_LIBRARY_PATH");p.setProcessEnvironment(env);
        output=job.filePath("output/result.png");update("upscaling");
        p.start(bin,{"-i",job.filePath("input/"+names.first()),"-o",output,"-m",models,"-n",model,"-s","4","-t","128","-j","1:1:1","-f","png"});
        if(!p.waitForStarted(5000)||!waitProcess(p,cancelled,600000))return fail("upscaleError");
    }else{
        if(!engineReady(root))return fail("missing");
        QTcpServer temporary; if(!temporary.listen(QHostAddress::LocalHost,0))return fail("error");auto port=temporary.serverPort();temporary.close();
        QProcess p;restrictProcess(p);ProcessGuard guard{p};
        auto env=QProcessEnvironment::systemEnvironment();env.remove("LD_LIBRARY_PATH");env.insert("HF_HUB_OFFLINE","1");env.insert("TRANSFORMERS_OFFLINE","1");env.insert("PYTHONNOUSERSITE","1");env.insert("NO_PROXY","127.0.0.1,localhost");p.setProcessEnvironment(env);
        const auto engine=QDir(root).filePath("engine");p.setWorkingDirectory(engine);
        QStringList args{QDir(engine).filePath("main.py"),"--listen","127.0.0.1","--port",QString::number(port),"--offline","--disable-all-custom-nodes","--whitelist-custom-nodes","ComfyUI-GGUF","--disable-auto-launch","--disable-metadata","--input-directory",job.filePath("input"),"--output-directory",job.filePath("output"),"--temp-directory",job.filePath("temp"),"--user-directory",job.filePath("user")};
        QFile backend(QDir(root).filePath("backend.txt"));
        if(qEnvironmentVariable("HIKMETGAH_COMFYUI_CPU")=="1"||(backend.open(QIODevice::ReadOnly)&&backend.read(16).trimmed()=="cpu"))args<<"--cpu";
        p.start(QDir(root).filePath("venv/bin/python"),args);
        if(!p.waitForStarted(5000))return fail("engine");
        QNetworkAccessManager net;net.setProxy(QNetworkProxy::NoProxy);
        bool ready=false;QElapsedTimer startup;startup.start();
        while(startup.elapsed()<90000&&!cancelled->load()&&p.state()!=QProcess::NotRunning){
            const auto response=QJsonDocument::fromJson(request(net,port,"system_stats",{},cancelled)).object();
            if(response.contains("system")){ready=true;break;}QThread::msleep(250);
        }
        if(!ready)return fail("engine");
        if(mode=="style")prompt=names.size()==2?"Apply ONLY visual style, palette and rendering technique of image 2 to image 1. Preserve original subject, identity and composition. "+prompt:"Apply this artistic style while preserving the original subject and composition: "+prompt;
        if(mode=="multi")prompt="Combine the two independent reference images according to the instruction; preserve composition of image 1 unless requested otherwise. "+prompt;
        update("generating");
        const auto payload=QJsonDocument(QJsonObject{{"prompt",graph(prompt,names,QRandomGenerator::global()->generate64(),modelName(root))},{"client_id",QUuid::createUuid().toString(QUuid::WithoutBraces)}}).toJson(QJsonDocument::Compact);
        const auto id=QJsonDocument::fromJson(request(net,port,"prompt",payload,cancelled)).object()["prompt_id"].toString();
        if(!validId(id))return fail("workflow");
        QElapsedTimer rendering;rendering.start();
        while(rendering.elapsed()<600000&&!cancelled->load()&&p.state()!=QProcess::NotRunning){
            const auto h=QJsonDocument::fromJson(request(net,port,"history/"+id,{},cancelled)).object()[id].toObject();
            const auto status=h["status"].toObject();if(status["status_str"]=="error")return fail("workflow");
            if(status["completed"].toBool()){
                const auto files=h["outputs"].toObject()["13"].toObject()["images"].toArray();
                if(files.isEmpty())return fail("output");
                const auto f=files.first().toObject();const auto name=f["filename"].toString();
                if(f["type"]!="output"||!f["subfolder"].toString().isEmpty()||QFileInfo(name).fileName()!=name||!name.endsWith(".png"))return fail("output");
                output=job.filePath("output/"+name);break;
            }QThread::msleep(500);
        }
        if(output.isEmpty())return fail("timeout");
    }
    if(cancelled->load())return fail("cancelled");
    const auto im=boundedImage(output,4096);if(im.isNull()||(upscale&&im.size()!=original*4))return fail("output");
    const auto folder=QDir(storage).filePath("ChatImages");if(!QDir().mkpath(folder)||QFileInfo(folder).isSymLink())return fail("output");
    const auto id=QUuid::createUuid().toString(QUuid::WithoutBraces);
    if(!saveImage(im,QDir(folder).filePath(id+".png")))return fail("output");
    return {id,{},im.width(),im.height(),clock.elapsed()/1000.};
}
