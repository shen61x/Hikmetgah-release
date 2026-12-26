#include "picturebundle.h"
#include <QDir>
#include <QFileInfo>
#include <QNetworkRequest>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QRegularExpression>
#include <QUrlQuery>
#include <QtConcurrent/QtConcurrentRun>

PictureBundle::PictureBundle(const QString &kind, QObject *parent) : QObject(parent) {
    const Part fluxVae{"vae", "Comfy-Org/Flux-2-Klein-4B", "5b3abca5c0dc1ecd4eaf3340868d09063fc1c965",
        "split_files/vae/flux2-vae.safetensors", "flux2-vae.safetensors", "868fe7b343cc8f3a19dbcfcafbc3d5f888802be3f89bd81b65b3621a066ce8f3", 336211292};
    QString folder;
    if (kind == "wan") {
        wan_=true; folder="wan2.2-ti2v-5b-q4";
        parts_ = {
            {"model","QuantStack/Wan2.2-TI2V-5B-GGUF","029f25875e7a85f77c382f80fcdf6e192f68613f","Wan2.2-TI2V-5B-Q4_K_S.gguf","Wan2.2-TI2V-5B-Q4_K_S.gguf","ab4195ecd022e57455672771d8ec14c2589efc9ddd6b96c3578fbb326797bdbb",3116380512LL},
            {"encoder","city96/umt5-xxl-encoder-gguf","0e9a7657447c3a2215edf3a7c5a081633102d19c","umt5-xxl-encoder-Q4_K_M.gguf","umt5-xxl-encoder-Q4_K_M.gguf","17cf97a5bbbc60a646d6105b832b6f657ce904a8a1ad970e4b59df0c67584a40",3655145312LL},
            {"vae","Comfy-Org/Wan-2.2","8441d066add15eae8d84f42aa6d9c45417973ce6","split_files/vae/wan2.2_vae.safetensors","wan2.2_vae.safetensors","e40321bd36b9709991dae2530eb4ac303dd168276980d3e9bc4b6e2b75fed156",1409400960LL}};
        importTimer_.setInterval(200);
        connect(&importTimer_,&QTimer::timeout,this,[this]{if(importBytes_){partBytes_=transferred_=importBytes_->load();emit changed();}});
        connect(&importWatcher_,&QFutureWatcher<bool>::finished,this,[this]{
            importTimer_.stop(); importActive_=false; partBytes_=transferred_=importBytes_?importBytes_->load():0;
            state_=importWatcher_.result()?"saved":(importCancelled_&&importCancelled_->load()?"cancelled":"error");
            emit changed();
        });
    } else if (kind == "flux9") {
        folder = "flux2-klein-9b-q4";
        parts_ = {
            {"model", "leejet/FLUX.2-klein-9B-GGUF", "cc588497a95ffc2937ebbd6b9b3916a11ada6e5b",
             "flux-2-klein-9b-Q4_0.gguf", "flux-2-klein-9b-Q4_0.gguf", "a7e77afa96871d16679ff7b949bd25f20c8179f219c4b662cac91e81ed99b944", 5616208032},
            {"encoder", "unsloth/Qwen3-8B-GGUF", "a6adef130ffb23ddaf1a62fec9dced968c9bc482",
             "Qwen3-8B-Q4_K_M.gguf", "Qwen3-8B-Q4_K_M.gguf", "120307ba529eb2439d6c430d94104dabd578497bc7bfe7e322b5d9933b449bd4", 5027784512},
            fluxVae};
    } else if (kind == "zimage") {
        folder = "z-image-turbo-q4";
        parts_ = {
            {"model", "leejet/Z-Image-Turbo-GGUF", "c61c0e422dc8b541b7548cf33a4ef8302b0f8085",
             "z_image_turbo-Q4_K.gguf", "z_image_turbo-Q4_K.gguf", "14b375ab4f226bc5378f68f37e899ef3c2242b8541e61e2bc1aff40976086fbd", 3864250304},
            {"encoder", "unsloth/Qwen3-4B-Instruct-2507-GGUF", "a06e946bb6b655725eafa393f4a9745d460374c9",
             "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597", 2497281120},
            {"vae", "Comfy-Org/z_image_turbo", "6fc90a3b1b653e935a0d175e260736de25b84df5",
             "split_files/vae/ae.safetensors", "ae.safetensors", "afc8e28272cd15db3919bacdb6918ce9c1ed22e96cb12c4d5ed0fba823529e38", 335304388}};
    } else if (kind == "sd") {
        folder = "sdxl-base";
        parts_ = {
            {"model", "stabilityai/stable-diffusion-xl-base-1.0", "462165984030d82259a11f4367a4eed129e94a7b",
             "sd_xl_base_1.0.safetensors", "sd_xl_base_1.0.safetensors", "31e35c80fc4829d14f90153f4c74cd59c90b779f6afe05a74cd6120b893f7e5b", 6938078334}};
    } else {
        folder = "flux2-klein-4b-q4";
        parts_ = {
            {"model", "leejet/FLUX.2-klein-4B-GGUF", "3b1f5a9dc3abb32238b053aeb3d823c30afdacbd",
             "flux-2-klein-4b-Q4_0.gguf", "flux-2-klein-4b-Q4_0.gguf", "d1023499ef3f2f82ff7c50e6778495195c1b6cc34835741778868428111f9ff4", 2460378560},
            {"encoder", "unsloth/Qwen3-4B-GGUF", "22c9fc8a8c7700b76a1789366280a6a5a1ad1120",
             "Qwen3-4B-Q4_K_M.gguf", "Qwen3-4B-Q4_K_M.gguf", "f6f851777709861056efcdad3af01da38b31223a3ba26e61a4f8bf3a2195813a", 2497281312},
            fluxVae};
    }
    const auto env = qEnvironmentVariable("HIKMETGAH_LINUX_DATA_DIR");
    root_ = (!env.isEmpty() && QDir::isAbsolutePath(env) ? env :
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)) + "/picture-models/" + folder;
}
double PictureBundle::total() const {
    qint64 size = 0;
    for (const auto &part : parts_) size += part.size;
    return double(size);
}
QString PictureBundle::pathFor(const Part &part) const { return QDir(root_).filePath(QString::fromLatin1(part.filename)); }
bool PictureBundle::available(const Part &part) const {
    if (QFileInfo(root_).isSymLink() || QFileInfo(QFileInfo(root_).absolutePath()).isSymLink()) return false;
    const QFileInfo f(pathFor(part));
    const QFileInfo proof(pathFor(part) + ".snapshot");
    if (!f.isFile() || f.isSymLink() || f.size() != part.size || !proof.isFile() || proof.isSymLink()) return false;
    QFile marker(proof.filePath());
    return marker.open(QIODevice::ReadOnly) && marker.read(65) == part.sha;
}
bool PictureBundle::installed() const {
    for (const auto &part : parts_) if (!available(part)) return false;
    return true;
}
void PictureBundle::apply() {
    if (!installed()) return;
    for (const auto &part : parts_) emit selected(QString::fromLatin1(part.slot), QUrl::fromLocalFile(pathFor(part)));
}
bool PictureBundle::remove() {
    if (running() || QFileInfo(root_).isSymLink() || QFileInfo(QFileInfo(root_).absolutePath()).isSymLink()) return false;
    bool ok = true;
    for (const auto &part : parts_) {
        for (const auto &p : {pathFor(part), pathFor(part) + ".snapshot"}) {
            const QFileInfo f(p);
            if (f.isSymLink()) { ok = false; continue; }
            if (f.exists() && (!f.isFile() || !QFile::remove(p))) ok = false;
        }
    }
    state_ = ok ? "idle" : "error";
    processed_ = partBytes_ = 0;
    emit removed(); emit changed(); return ok;
}
void PictureBundle::install() {
    if (running()) return;
    if (QFileInfo(root_).isSymLink() || QFileInfo(QFileInfo(root_).absolutePath()).isSymLink() || !QDir().mkpath(root_)) {
        state_ = "disk"; emit changed(); return;
    }
    qint64 missing = 0;
    for (const auto &part : parts_) if (!available(part)) missing += part.size;
    if (QStorageInfo(root_).bytesAvailable() < missing) { state_ = "disk"; emit changed(); return; }
    index_ = 0; processed_ = partBytes_ = transferred_ = 0; missing_ = missing; cancelled_ = writeError_ = false; next();
}
void PictureBundle::next() {
    partBytes_ = 0;
    while (index_ < int(parts_.size()) && available(parts_[index_])) processed_ += parts_[index_++].size;
    if (index_ >= int(parts_.size())) {
        state_ = "saved"; emit changed(); return;
    }
    const auto &part = parts_[index_];
    const auto dest = pathFor(part);
    if (QFileInfo(dest).isSymLink() || QFileInfo(dest + ".snapshot").isSymLink()) {
        state_ = "disk"; emit changed(); return;
    }
    file_ = std::make_unique<QSaveFile>(dest);
    sha_ = std::make_unique<QCryptographicHash>(QCryptographicHash::Sha256);
    if (!file_->open(QIODevice::WriteOnly)) { file_.reset(); state_ = "disk"; emit changed(); return; }
    QUrl address("https://huggingface.co");
    address.setPath(QString("/") + part.repo + "/resolve/" + part.revision + "/" + part.path);
    QNetworkRequest req(address);
    req.setTransferTimeout(60000);
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute,false);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    auto *p = manager_.get(req);
    p->setReadBufferSize(1 << 20);
    reply_ = p; transferUiClock_.start();
    connect(p, &QIODevice::readyRead, this, [this,p] { read(); if (writeError_) p->abort(); });
    connect(p, &QNetworkReply::finished, this, [this,p] {
        read();
        const auto &current = parts_[index_];
        bool ok = !cancelled_ && !writeError_ && p->error() == QNetworkReply::NoError &&
            partBytes_ == current.size && sha_->result().toHex() == current.sha;
        if (ok) ok = file_->commit();
        if (ok) {
            QSaveFile marker(pathFor(current) + ".snapshot");
            ok = marker.open(QIODevice::WriteOnly) && marker.write(current.sha) == 64 && marker.commit();
        }
        file_.reset(); sha_.reset(); reply_.clear(); p->deleteLater();
        if (!ok) { state_ = cancelled_ ? "cancelled" : "error"; emit changed(); return; }
        processed_ += partBytes_; ++index_; next();
    });
    state_ = "downloading"; emit changed();
}
void PictureBundle::read() {
    if (!reply_ || !reply_->isOpen() || !file_ || writeError_) return;
    const auto data = reply_->readAll();
    if (data.isEmpty()) return;
    if (partBytes_ + data.size() > parts_[index_].size || file_->write(data) != data.size()) { writeError_ = true; return; }
    sha_->addData(data); partBytes_ += data.size(); transferred_ += data.size();
    if (transferUiClock_.elapsed() >= 100) { transferUiClock_.restart(); emit changed(); }
}
void PictureBundle::cancel() { if (reply_) { cancelled_ = true; reply_->abort(); } if(importActive_&&importCancelled_)importCancelled_->store(true); }
bool PictureBundle::importPart(const QString &slot,const QUrl &url) {
    if(!wan_||running()||!url.isLocalFile())return false;
    if(QFileInfo(root_).isSymLink()||QFileInfo(QFileInfo(root_).absolutePath()).isSymLink()||!QDir().mkpath(root_)){state_="disk";emit changed();return false;}
    for(const auto &part:parts_) {
        if(slot!=QString::fromLatin1(part.slot))continue;
        QFileInfo src(url.toLocalFile());const auto dest=pathFor(part);
        if(available(part)) {state_="saved";emit changed();return true;}
        if(!src.isFile()||src.isSymLink()||src.size()!=part.size||src.absoluteFilePath()==dest||
           QFileInfo(dest).isSymLink()||QFileInfo(dest+".snapshot").isSymLink()||QStorageInfo(root_).bytesAvailable()<part.size){state_="error";emit changed();return false;}
        importCancelled_=std::make_shared<std::atomic_bool>(false);
        importBytes_=std::make_shared<std::atomic<qint64>>(0);
        const auto cancelled=importCancelled_;const auto progress=importBytes_;const auto source=src.absoluteFilePath();
        importActive_=true;processed_=partBytes_=transferred_=0;missing_=part.size;state_="importing";
        importTimer_.start();emit changed();
        importWatcher_.setFuture(QtConcurrent::run([source,dest,part,cancelled,progress]{
            QFile in(source);QSaveFile out(dest);out.setDirectWriteFallback(false);
            if(!in.open(QIODevice::ReadOnly)||!out.open(QIODevice::WriteOnly))return false;
            QCryptographicHash sha(QCryptographicHash::Sha256);
            while(!in.atEnd()){
                if(cancelled->load())return false;
                const auto data=in.read(1<<20);if(data.isEmpty()||progress->load()+data.size()>part.size||out.write(data)!=data.size())return false;
                sha.addData(data);progress->fetch_add(data.size());
            }
            if(cancelled->load()||progress->load()!=part.size||sha.result().toHex()!=part.sha||!out.commit())return false;
            QSaveFile marker(dest+".snapshot");marker.setDirectWriteFallback(false);
            return marker.open(QIODevice::WriteOnly)&&marker.write(part.sha)==64&&marker.commit();
        }));
        return true;
    }
    return false;
}

void PictureSearch::search(const QString &term) {
    if (reply_) {
        auto *old = reply_.data();
        reply_.clear();
        disconnect(old, nullptr, this, nullptr);
        old->abort();
        old->deleteLater();
    }
    const auto keyword = term.trimmed().left(90);
    items_.clear();
    if (keyword.isEmpty()) { state_ = "idle"; emit changed(); return; }
    QUrl address("https://huggingface.co/api/models");
    QUrlQuery q;
    q.addQueryItem("pipeline_tag", "text-to-image");
    q.addQueryItem("search", keyword);
    q.addQueryItem("sort", "downloads");
    q.addQueryItem("limit", "22");
    address.setQuery(q);
    QNetworkRequest req(address);
    req.setTransferTimeout(15000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    auto *pending = net_.get(req);
    reply_ = pending;
    state_ = "searching"; emit changed();
    connect(pending, &QNetworkReply::finished, this, [this,pending] {
        reply_.clear();
        const auto data = QJsonDocument::fromJson(pending->readAll());
        const bool ok = pending->error() == QNetworkReply::NoError && data.isArray();
        pending->deleteLater();
        if (ok) {
            static const QRegularExpression safe("^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$");
            for (const auto &row : data.array()) {
                const auto o = row.toObject();
                const auto id = o["id"].toString();
                if (o["private"].toBool() || !safe.match(id).hasMatch()) continue;
                const auto shortName = id.section('/', 1);
                const auto lower = shortName.toLower();
                const auto owner = id.section('/',0,0).toLower();
                QString recipe;
                if (owner == "black-forest-labs" || owner == "leejet") {
                    if (lower == "flux.2-klein-4b" || lower == "flux.2-klein-4b-gguf") recipe = "flux";
                    if (lower == "flux.2-klein-9b" || lower == "flux.2-klein-9b-gguf") recipe = "flux9";
                }
                if ((owner == "tongyi-mai" || owner == "leejet") &&
                    (lower == "z-image-turbo" || lower == "z-image-turbo-gguf")) recipe = "zimage";
                if (owner == "stabilityai" && lower == "stable-diffusion-xl-base-1.0") recipe = "sd";
                items_.append(QVariantMap{{"name", id}, {"recipe", recipe}, {"url", "https://huggingface.co/" + id}});
            }
        }
        state_ = ok ? "results" : "error";
        emit changed();
    });
}
