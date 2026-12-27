#include "catalog.h"
#include "modelinfo.h"
#include "modelpaths.h"
#include <QDir>
#include <QFileInfo>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QSet>
#include <unistd.h>
#include <QSysInfo>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrlQuery>
#include <algorithm>
#include <cmath>
namespace {
QUrl hub(QString path) { QUrl u("https://huggingface.co"); u.setPath(path); return u; }
bool safeRepo(const QString &s) {
    return QRegularExpression("^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$").match(s).hasMatch();
}
bool validSha(const QString &s) {
    static const QRegularExpression re("^[a-fA-F0-9]{64}$");
    return re.match(s).hasMatch();
}
bool safeFile(const QString &s) {
    if (!s.endsWith(".gguf", Qt::CaseInsensitive) || s.contains('\\') || s.startsWith('/') || s.size() > 900) return false;
    static const QRegularExpression auxiliary("(^|[._/ -])(mmproj|mtp|dflash2?|eagle[0-9]*|draft(er)?|projector)(?=$|[._/ -])",
                                             QRegularExpression::CaseInsensitiveOption);
    for (const auto &part : s.split('/')) if (part.isEmpty() || part == "." || part == ".." ||
        part.toUtf8().size() > 230 || part.contains(QRegularExpression("[\\x00-\\x1f]"))) return false;
    return !auxiliary.match(s).hasMatch();
}
struct Split {
    QString key;
    int index, count;
};
Split split(const QString &s) {
    static const QRegularExpression re("^(.+)-([0-9]{5})-of-([0-9]{5})\\.gguf$",
                                      QRegularExpression::CaseInsensitiveOption);
    const auto m = re.match(s);
    if (!m.hasMatch()) return {s, 1, 1};
    return {m.captured(1), m.captured(2).toInt(), m.captured(3).toInt()};
}
bool realFile(const QString &path, qint64 size) {
    QFileInfo f(path);
    if (!f.isFile() || f.isSymLink() || f.size() != size || size <= 4) return false;
    QFile file(path);
    return file.open(QIODevice::ReadOnly) && file.read(4) == "GGUF";
}
}
Catalog::Catalog(QObject *parent) : QObject(parent) {
    const auto pages = sysconf(_SC_PHYS_PAGES), pageSize = sysconf(_SC_PAGESIZE);
    if (pages > 0 && pageSize > 0) ramBytes_ = qint64(pages) * pageSize;

    const auto env = qEnvironmentVariable("HIKMETGAH_LINUX_DATA_DIR");
    const bool isolated = !env.isEmpty() && QDir::isAbsolutePath(env);
    defaultDirectory_ = ModelPaths::dataRoot() + "/models";
    directory_ = ModelPaths::chosen("text", defaultDirectory_);
    QSettings paths(ModelPaths::settingFile(), QSettings::IniFormat);
    previousDirectories_ = paths.value("previousText").toStringList();
    if (!isolated) {
        auto xdg = qEnvironmentVariable("XDG_DATA_HOME");
        if (!QDir::isAbsolutePath(xdg)) xdg = QDir::homePath() + "/.local/share";
        external_ = xdg + "/qwen4-local/models";
    }
    gpu_ = Advisor::detectGpu(cpuName());
    readNvidiaMemory();
}
// The NVIDIA driver does not report VRAM in sysfs. Local query, no network.
void Catalog::readNvidiaMemory() {
    if (!QFileInfo::exists("/proc/driver/nvidia/version") || !QFileInfo("/usr/bin/nvidia-smi").isExecutable()) return;
    connect(&nvidia_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this, [this](int code, QProcess::ExitStatus status) {
        if (code != 0 || status != QProcess::NormalExit) return;
        for (const auto &line : QString::fromUtf8(nvidia_.readAllStandardOutput().left(8192)).split('\n')) {
            bool ok = false;
            const double mib = line.section(',', -1).trimmed().toDouble(&ok);
            if (!ok || mib <= 0 || line.section(',', 0, -2).trimmed() != gpu_.name) continue;
            gpu_.vram = std::round(mib / 1024.0); // the driver reports slightly less than the installed amount
            emit changed();
            return;
        }
    });
    nvidia_.start("/usr/bin/nvidia-smi", {"--query-gpu=name,memory.total", "--format=csv,noheader,nounits"}, QIODevice::ReadOnly);
}
QVariantMap Catalog::advice(const QVariantMap &row, int context, int engine) const {
    return Advisor::advise(row, Advisor::device(cpuName(), gpu_, ramGiB(), engine), context);
}
QNetworkReply *Catalog::get(const QUrl &u, bool redirect) {
    QNetworkRequest req(u);
    req.setTransferTimeout(redirect ? 60000 : 15000);
    // Qt 6.2's HTTP/2 transport is much slower for large blob downloads on this platform.
    // Keep normal HTTPS certificate validation and every length/hash check unchanged.
    if (redirect) req.setAttribute(QNetworkRequest::Http2AllowedAttribute,false);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, redirect ?
        QNetworkRequest::NoLessSafeRedirectPolicy : QNetworkRequest::ManualRedirectPolicy);
    return network_.get(req);
}
void Catalog::reset() {
    ++generation_;
    if (lookup_) { auto *p = lookup_.data(); lookup_.clear(); disconnect(p, nullptr, this, nullptr); p->abort(); p->deleteLater(); }
    items_.clear(); state_ = "searching"; emit changed();
}
bool Catalog::codingModel(const QString &name, const QJsonArray &tags) {
    static const QSet<QString> keys{"code","coding","code-generation","code-assistant","programming",
        "text-to-code","text2code","code-repair","code-completion","software-engineering","fill-in-the-middle","fim"};
    for (const auto &v : tags)
        if (keys.contains(v.toString().toLower())) return true;
    static const QRegularExpression names(R"((^|[^a-z0-9])(code|coding|[a-z0-9]*coder|(?:codellama|codegemma|codeqwen|codestral|starcoder)[a-z0-9]*)(?=$|[^a-z0-9]))");
    return names.match(name.toLower()).hasMatch();
}
QString Catalog::cpuName() const {
    QFile f("/proc/cpuinfo");
    if (f.open(QIODevice::ReadOnly)) {
        // procfs reports size zero; atEnd() may be true before reading.
        for (;;) {
            const auto raw = f.readLine();
            if (raw.isEmpty()) break;
            const auto line = QString::fromUtf8(raw);
            if (line.section(':', 0, 0).trimmed() == "model name")
                return line.section(':', 1).trimmed();
        }
    }
    return QSysInfo::currentCpuArchitecture();
}
int Catalog::cpuThreads() const {
    const auto n = sysconf(_SC_NPROCESSORS_ONLN);
    return n > 0 ? int(n) : 0;
}
QString Catalog::gpuInfo() const {
    QStringList names;
    QDir drm("/sys/class/drm");
    for (const auto &card : drm.entryList({"card*"}, QDir::Dirs | QDir::NoDotAndDotDot)) {
        if (!QRegularExpression("^card[0-9]+$").match(card).hasMatch()) continue;
        QDir dev(drm.filePath(card + "/device"));
        auto value = [&dev](const QString &name) {
            QFile f(dev.filePath(name));
            return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.read(80)).trimmed() : QString{};
        };
        const auto vendor = value("vendor"), device = value("device");
        QString name = vendor == "0x8086" ? "Intel" : vendor == "0x1002" ? "AMD" : vendor == "0x10de" ? "NVIDIA" : vendor;
        if (name.isEmpty()) continue;
        if (!device.isEmpty()) name += " (" + device + ")";
        const auto driver = QFileInfo(dev.filePath("driver")).symLinkTarget();
        if (!driver.isEmpty()) name += " / " + QFileInfo(driver).fileName();
        bool ok = false;
        const auto vram = value("mem_info_vram_total").toULongLong(&ok);
        if (ok && vram) name += " · " + QString::number(double(vram)/1073741824.0,'f',1) + " GiB VRAM";
        if (!names.contains(name)) names.append(name);
    }
    return names.join(" · ");
}
// Only GGUF architectures with separate, known expert architecture identifiers.
// Do not guess from generic labels or from the absence of an expert count.
static bool explicitDenseArchitecture(const QString &arch) {
    return arch == "qwen2" || arch == "qwen3" || arch == "qwen35" || arch == "qwen3vl";
}
// Explicitly labelled hints, not confirmed topology or parameter counts.
static QVariantMap nameMetadata(const QString &name) {
    static const QRegularExpression paired(R"((?:^|[-_ /])([0-9]+(?:\.[0-9]+)?)B[-_]A([0-9]+(?:\.[0-9]+)?)B(?=[-_ /.]|$))",
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression named(R"((?:^|[-_ /])MoE(?=[-_ /.]|$))",
        QRegularExpression::CaseInsensitiveOption);
    const auto m = paired.match(name);
    if (m.hasMatch()) {
        const double total = m.captured(1).toDouble(), active = m.captured(2).toDouble();
        if (total > active && active > 0 && total < 1000000)
            return {{"topologyHint", "MoE"}, {"declaredParameters", total * 1e9},
                    {"declaredActiveParameters", active * 1e9}};
    }
    if (named.match(name).hasMatch()) return {{"topologyHint", "MoE"}};
    return {};
}
static void addNameMetadata(QVariantMap &m, const QString &name) {
    if (m.value("topologyConflict").toBool() || m.value("topology").toString() == "Dense") {
        m.remove("topologyHint"); m.remove("declaredParameters"); m.remove("declaredActiveParameters");
        return;
    }
    const auto hint = nameMetadata(name);
    for (auto it = hint.cbegin(); it != hint.cend(); ++it) m[it.key()] = it.value();
}
QVariantMap Catalog::hubMetadata(const QJsonObject &row) {
    const auto gguf = row["gguf"].toObject();
    const auto arch = gguf["architecture"].toString(gguf["arch"].toString());
    const auto tags = row["tags"].toArray();
    bool moe = arch.contains("moe", Qt::CaseInsensitive), dense = explicitDenseArchitecture(arch);
    for (const auto &t : tags) {
        const auto tag = t.toString().toLower();
        if (tag == "moe" || tag == "mixture-of-experts" || tag == "mixture_of_experts") moe = true;
        else if (tag == "dense") dense = true;
    }
    const auto config = row["config"].toObject();
    for (const auto &v : config["architectures"].toArray()) {
        const auto type = v.toString().toLower();
        if (type.contains("moe") || type.startsWith("mixtral")) moe = true;
    }
    for (const auto &c : {config, config["text_config"].toObject(), gguf}) {
        for (const auto &key : {"num_experts", "num_local_experts", "expert_count"}) {
            const auto n = c[key].toInteger(-1);
            if (n > 1) moe = true;
        }
    }
    const QString topology = moe == dense ? QString{} : (moe ? QString("MoE") : QString("Dense"));
    // A repository can contain adapters or multiple files. Hub total is not
    // necessarily the count for a selected full weights variant.
    QVariantMap result{{"architecture", arch}, {"topology", topology},
        {"parameters", 0}, {"metadataSource", "Hub"}, {"topologyConflict", moe && dense}};
    // Only a fallback for the estimate when the name states no size.
    if (const auto total = gguf["total"].toDouble(); total > 0) result["hubParameters"] = total;
    addNameMetadata(result, row["id"].toString());
    return result;
}
QString Catalog::ramFit(qint64 bytes, qint64 ram) {
    if (bytes <= 0 || ram <= 0) return {};
    constexpr double GiB = 1073741824.0;
    const double total = ram / GiB, weights = bytes / GiB;
    const double budget = total - std::max(total < 8.0 ? 2.0 : 3.5, total * 0.22);
    const double estimate = weights + std::max(1.5, weights * 0.12);
    if (estimate > budget) return "oversized";
    if (estimate > budget * 0.88) return "tight";
    if (estimate <= std::min(9.0, budget * 0.45)) return "light";
    return "optimal";
}
struct Catalog::RecommendationRun {
    int epoch = 0, pendingFeeds = 0, active = 0, next = 0;
    bool coding = false, succeeded = false;
    QVector<QJsonArray> feeds;
    QVariantList candidates, picks;
};
void Catalog::recommend(bool coding) {
    if (transfer_) return;
    reset(); metadata_.clear();
    auto run = std::make_shared<RecommendationRun>();
    run->epoch = generation_; run->coding = coding;
    run->pendingFeeds = 3; run->feeds.resize(3);
    const bool smallRam = ramGiB() > 0 && ramGiB() < 8;
    const QStringList terms = smallRam
        ? (coding ? QStringList{"coder-0.5b", "coder-1.5b", "coder"} : QStringList{"0.5b", "1.5b", "1b"})
        : (coding ? QStringList{"coder", "coding", "code"} : QStringList{"", "", ""});
    for (int i = 0; i < terms.size(); ++i) {
        auto url = hub("/api/models");
        QUrlQuery q;
        q.addQueryItem("filter", "gguf");
        q.addQueryItem("pipeline_tag", !coding && !smallRam && i == 2 ? "image-text-to-text" : "text-generation");
        q.addQueryItem("sort", i == 1 ? "trendingScore" : "downloads");
        q.addQueryItem("direction", "-1"); q.addQueryItem("limit", "36");
        for (const auto &field : {"tags","sha","gated","private","gguf","config"}) q.addQueryItem("expand[]", field);
        if (!terms[i].isEmpty()) q.addQueryItem("search", terms[i]);
        url.setQuery(q);
        auto *p = get(url);
        connect(p, &QNetworkReply::finished, this, [this,run,p,i] {
            p->deleteLater();
            if (run->epoch != generation_) return;
            if (p->error() == QNetworkReply::NoError) {
                run->succeeded = true;
                run->feeds[i] = QJsonDocument::fromJson(p->read(1024 * 1024)).array();
            }
            if (--run->pendingFeeds != 0) return;
            QSet<QString> seen;
            QHash<QString,int> providers;
            static const QRegularExpression blocked(R"((^|[-_ /])(nsfw|uncensored|abliterated|adapter|dflash|drafter)(?=$|[-_ /]))");
            for (int pos = 0; pos < 36 && run->candidates.size() < 24; ++pos) {
                for (const auto &feed : run->feeds) {
                    if (pos >= feed.size() || run->candidates.size() >= 24) continue;
                    const auto row = feed[pos].toObject();
                    const auto repo = row["id"].toString();
                    auto rev = row["sha"].toString("main");
                    if (rev != "main" && !QRegularExpression("^[a-fA-F0-9]{40,64}$").match(rev).hasMatch()) continue;
                    if (!safeRepo(repo) || row["private"].toBool() || row["gated"].toBool() ||
                        (row["gated"].isString() && !row["gated"].toString().isEmpty()) ||
                        blocked.match(repo.toLower()).hasMatch() || seen.contains(repo.toLower())) continue;
                    auto base = repo;
                    for (const auto &tag : row["tags"].toArray()) {
                        const auto t = tag.toString();
                        for (const auto &prefix : {QString("base_model:quantized:"), QString("base_model:")}) {
                            if (t.startsWith(prefix) && safeRepo(t.mid(prefix.size()))) base = t.mid(prefix.size());
                        }
                    }
                    if (run->coding && !codingModel(repo + "/" + base, row["tags"].toArray())) continue;
                    const auto owner = base.section('/',0,0).toLower();
                    if (providers[owner] >= 3) continue;
                    ++providers[owner]; seen.insert(repo.toLower());
                    metadata_.insert(repo + "@" + rev, hubMetadata(row));
                    run->candidates.append(QVariantMap{{"repo",repo},{"revision",rev},{"base",base},{"provider",owner}});
                }
            }
            checkCandidates(run);
        });
    }
}
void Catalog::checkCandidates(const std::shared_ptr<RecommendationRun> &run) {
    if (run->epoch != generation_) return;
    while (run->active < 5 && run->next < run->candidates.size()) {
        const auto candidate = run->candidates[run->next++].toMap();
        const auto repo = candidate["repo"].toString(), rev = candidate["revision"].toString();
        auto url = hub("/api/models/" + repo + "/tree/" + rev);
        url.setQuery(QString("recursive=true&expand=false"));
        auto *p = get(url); ++run->active;
        connect(p, &QNetworkReply::finished, this, [this,run,p,candidate,repo,rev] {
            p->deleteLater();
            if (run->epoch != generation_) return;
            --run->active;
            if (p->error() == QNetworkReply::NoError) {
                const auto list = variants(QJsonDocument::fromJson(p->read(3 * 1024 * 1024)).array(), repo, rev);
                const QStringList order{"Q4_K_M","Q4_K_S","Q4_K_XL","Q5_K_M","Q5_K_S","Q6_K","IQ4_XS","MXFP4"};
                QVariantMap picked;
                for (const auto &quality : order) {
                    for (const auto &v : list) {
                        auto row = v.toMap();
                        const auto label = row["name"].toString().toUpper();
                        if (!(label.endsWith(quality) || label.endsWith(quality + ".GGUF"))) continue;
                        const auto fit = ramFit(row["bytes"].toLongLong(),ramBytes_);
                        if (fit != "optimal" && fit != "light" && !(ramGiB() < 8 && fit == "tight")) continue;
                        row["fit"] = fit; picked = row;
                        break;
                    }
                    if (!picked.isEmpty()) break;
                }
                if (!picked.isEmpty()) {
                    picked["provider"] = candidate["provider"];
                    picked["base"] = candidate["base"];
                    run->picks.append(picked);
                }
            }
            checkCandidates(run);
        });
    }
    if (run->active || run->next < run->candidates.size()) return;
    std::stable_sort(run->picks.begin(), run->picks.end(), [](const QVariant &a,const QVariant &b) {
        return a.toMap()["fit"].toString() == "optimal" && b.toMap()["fit"].toString() != "optimal";
    });
    if (std::any_of(run->picks.begin(), run->picks.end(), [](const QVariant &v) { return v.toMap()["fit"].toString() != "tight"; })) {
        run->picks.erase(std::remove_if(run->picks.begin(), run->picks.end(), [](const QVariant &v) { return v.toMap()["fit"].toString() == "tight"; }), run->picks.end());
    }
    QSet<QString> models, providers;
    for (const auto &v : run->picks) {
        const auto m = v.toMap();
        const auto key = m["base"].toString().toLower(), provider = m["provider"].toString();
        if (models.contains(key) || providers.contains(provider)) continue;
        models.insert(key); providers.insert(provider);
        items_.append(m);
    }
    refreshLocal();
    state_ = run->succeeded ? "results" : "error";
    emit changed();
}
void Catalog::search(const QString &keyword, bool coding) {
    if (transfer_) return;
    reset(); metadata_.clear();
    auto url = hub("/api/models");
    QUrlQuery q;
    q.addQueryItem("filter", "gguf");
    q.addQueryItem("sort", "downloads"); q.addQueryItem("direction", "-1"); q.addQueryItem("limit", "24");
    for (const auto &field : {"tags","sha","gated","private","gguf","config"}) q.addQueryItem("expand[]", field);
    const auto term = keyword.trimmed().left(100);
    if (!term.isEmpty() || coding) q.addQueryItem("search", term.isEmpty() ? "coder" : term);
    url.setQuery(q);
    auto *p = get(url); lookup_ = p;
    connect(p, &QNetworkReply::finished, this, [this,p,coding,term] {
        lookup_.clear();
        const auto array = QJsonDocument::fromJson(p->readAll()).array();
        for (const auto &e : array) {
            const auto o = e.toObject();
            const auto name = o["id"].toString();
            if (!safeRepo(name) || o["private"].toBool() ||
                (o["gated"].isString() && !o["gated"].toString().isEmpty()) || o["gated"].toBool()) continue;
            if (coding && !codingModel(name, o["tags"].toArray())) continue;
            const auto rev = o["sha"].toString("main");
            auto item = hubMetadata(o);
            metadata_.insert(name + "@" + rev, item);
            item.insert("repo", name); item.insert("revision", rev);
            item.insert("name", name); item.insert("file", false);
            items_.append(item);
        }
        state_ = p->error() == QNetworkReply::NoError ? "results" : "error";
        p->deleteLater(); emit changed();
    });
}
QVariantList Catalog::variants(const QJsonArray &rows, const QString &repo, const QString &rev) {
    struct Group { int expected = 0; bool invalid = false; QMap<int, QVariantMap> parts; };
    QMap<QString, Group> groups;
    for (const auto &e : rows) {
        const auto o = e.toObject();
        const auto path = o["path"].toString();
        const auto size = o["size"].toInteger();
        if (!safeFile(path) || size <= 4 || size > (1LL << 40)) continue;
        const auto seg = split(path);
        if (seg.count < 1 || seg.count > 512 || seg.index < 1 || seg.index > seg.count) continue;
        auto &g = groups[seg.key];
        if ((g.expected && g.expected != seg.count) || g.parts.contains(seg.index)) { g.invalid = true; continue; }
        g.expected = seg.count;
        g.parts.insert(seg.index, {{"path", path}, {"name", QFileInfo(path).fileName()},
            {"bytes", size}, {"sha", o["lfs"].toObject()["oid"].toString().toLower()}});
    }
    QVariantList out;
    for (auto it = groups.cbegin(); it != groups.cend(); ++it) {
        const auto &v = it.value();
        if (v.invalid || v.expected < 1 || v.parts.size() != v.expected) continue;
        qint64 total = 0; QVariantList parts;
        for (const auto &p : v.parts) { total += p["bytes"].toLongLong(); parts.append(p); }
        out.append(QVariantMap{{"repo", repo}, {"revision", rev}, {"key", it.key()},
            {"name", QFileInfo(it.key()).fileName().remove(QRegularExpression("\\.gguf$", QRegularExpression::CaseInsensitiveOption))},
            {"bytes", total}, {"file", true}, {"count", v.expected}, {"parts", parts}});
    }
    return out;
}
void Catalog::files(const QString &repo, const QString &revision) {
    if (transfer_ || !safeRepo(repo)) return;
    reset();
    const auto ref = QRegularExpression("^[a-fA-F0-9]{40}$").match(revision).hasMatch() ? revision : "main";
    auto url = hub("/api/models/" + repo + "/tree/" + ref);
    url.setQuery("recursive=true&expand=false");
    fetchTree(url, repo, ref);
}
void Catalog::fetchTree(const QUrl &url, const QString &repo, const QString &rev, QJsonArray rows, int depth) {
    auto *p = get(url); lookup_ = p;
    connect(p, &QNetworkReply::finished, this, [this,p,url,repo,rev,rows,depth]() mutable {
        lookup_.clear();
        auto parsed = QJsonDocument::fromJson(p->readAll());
        const auto link = QString::fromUtf8(p->rawHeader("Link"));
        const bool ok = p->error() == QNetworkReply::NoError && parsed.isArray();
        p->deleteLater();
        if (!ok) { state_ = "error"; emit changed(); return; }
        for (const auto &entry : parsed.array()) rows.append(entry);
        const auto m = QRegularExpression("<([^>]+)>;\\s*rel=\"next\"").match(link);
        if (m.hasMatch()) {
            const auto next = url.resolved(QUrl(m.captured(1)));
            if (depth >= 7 || next == url || next.scheme() != "https" || next.host() != "huggingface.co" ||
                next.path() != url.path() || !next.userInfo().isEmpty()) { state_ = "error"; emit changed(); return; }
            fetchTree(next, repo, rev, rows, depth + 1); return;
        }
        items_ = variants(rows, repo, rev);
        refreshLocal();
        state_ = "files"; emit changed();
    });
}
QString Catalog::bundleDirectory(const QVariantMap &v) const {
    const auto seed = v["repo"].toString() + "@" + v["revision"].toString() + ":" + v["key"].toString();
    return QDir(directory_).filePath(QString::fromLatin1(
        QCryptographicHash::hash(seed.toUtf8(), QCryptographicHash::Sha256).toHex().left(24)));
}
bool Catalog::changeDirectory(const QString &path) {
    if (transfer_ || path.isEmpty()) return false;
    if (path == directory_) return true;
    auto previous = previousDirectories_;
    if (!previous.contains(directory_)) previous.append(directory_);
    previous.removeAll(path);
    if (!QDir().mkpath(ModelPaths::dataRoot())) return false;
    QSettings settings(ModelPaths::settingFile(), QSettings::IniFormat);
    settings.setValue("text", path);
    settings.setValue("textVolume", path==defaultDirectory_?QByteArray{}:ModelPaths::volume(path));
    settings.setValue("previousText", previous);
    settings.sync();
    if (settings.status()!=QSettings::NoError) return false;
    previousDirectories_ = previous;
    directory_ = path;
    refreshLocal(); emit changed(); return true;
}
bool Catalog::setDownloadDirectory(const QUrl &url) { return changeDirectory(ModelPaths::folder(url)); }
bool Catalog::resetDownloadDirectory() { return changeDirectory(defaultDirectory_); }
QVariantList Catalog::modelDirectories() const {
    QVariantList out;
    QSet<QString> seen;
    const auto scan = [&](const QString &path, bool removable, bool bundles) {
        const QFileInfo root(path);
        if (!QDir::isAbsolutePath(path) || !root.isDir() || root.isSymLink() || seen.contains(root.canonicalFilePath())) return;
        seen.insert(root.canonicalFilePath());
        out.append(QVariantMap{{"sizePath", path}, {"removable", removable}});
        if (!bundles) return;
        static const QRegularExpression key("^[a-f0-9]{24}$");
        for (const auto &f : QDir(path).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot | QDir::NoSymLinks))
            if (key.match(f.fileName()).hasMatch() && !seen.contains(f.canonicalFilePath())) {
                seen.insert(f.canonicalFilePath());
                out.append(QVariantMap{{"sizePath", f.absoluteFilePath()}, {"removable", removable}});
            }
    };
    scan(directory_, true, true);
    scan(defaultDirectory_, false, true);
    for (const auto &path : previousDirectories_) scan(path, false, true);
    scan(external_, false, false);
    return out;
}
QString Catalog::localFile(const QVariantMap &variant) const {
    const auto parts = variant["parts"].toList();
    const auto dirs = modelDirectories();
    for (const auto &entry : dirs) {
        const auto dir = QDir(entry.toMap()["sizePath"].toString());
        QString first;
        bool all = !parts.isEmpty();
        for (const auto &e : parts) {
            const auto p = e.toMap();
            const auto name = p["name"].toString();
            auto candidate = dir.filePath(name);
            if (!realFile(candidate, p["bytes"].toLongLong()) && parts.size() == 1) {
                const auto seed = variant["repo"].toString() + "@" + variant["revision"].toString() + ":" + p["path"].toString();
                const auto old = QCryptographicHash::hash(seed.toUtf8(), QCryptographicHash::Sha256).toHex().left(12);
                candidate = dir.filePath(QString::fromLatin1(old) + "-" + name);
            }
            if (!realFile(candidate, p["bytes"].toLongLong())) { all = false; break; }
            if (first.isEmpty()) first = candidate;
        }
        if (all) return first;
    }
    return QString{};
}
QVariantMap Catalog::localMetadata(const QString &path) const {
    if (path.isEmpty()) return {};
    const QFileInfo f(path);
    if (!f.isFile() || f.isSymLink()) return {};
    const QString key = path + "|" + QString::number(f.size()) + "|" + QString::number(f.lastModified().toMSecsSinceEpoch());
    if (localMetadata_.contains(key)) return localMetadata_.value(key);
    if (localMetadata_.size() >= 128) localMetadata_.clear();
    const auto header = LinuxModelInfo::inspect(path);
    QVariantMap m;
    if (!header.architecture.isEmpty()) m["architecture"] = header.architecture;
    if (header.totalExperts > 1 || header.architecture.contains("moe",Qt::CaseInsensitive)) m["topology"] = "MoE";
    else if ((header.expertCountKnown && header.totalExperts <= 1) || explicitDenseArchitecture(header.architecture)) m["topology"] = "Dense";
    if (header.totalExperts > 1) {
        m["experts"] = qlonglong(header.totalExperts);
        if (header.activeExperts > 0) m["activeExperts"] = qlonglong(header.activeExperts);
    }
    addNameMetadata(m, f.fileName());
    localMetadata_.insert(key,m);
    return m;
}
void Catalog::refreshLocal() {
    for (int i = 0; i < items_.size(); ++i) {
        auto variant = items_[i].toMap();
        if (!variant["file"].toBool()) continue;
        variant["localPath"] = localFile(variant);
        variant["fit"] = ramFit(variant["bytes"].toLongLong(), ramBytes_);
        const auto meta = metadata_.value(variant["repo"].toString() + "@" + variant["revision"].toString());
        for (auto it = meta.cbegin(); it != meta.cend(); ++it) variant[it.key()] = it.value();
        const auto local = localMetadata(variant["localPath"].toString());
        if (local.contains("topology")) {
            variant.remove("topologyConflict");
            variant.remove("topologyHint"); variant.remove("declaredParameters"); variant.remove("declaredActiveParameters");
        }
        for (auto it = local.cbegin(); it != local.cend(); ++it) variant[it.key()] = it.value();
        addNameMetadata(variant, variant["name"].toString());
        items_[i] = variant;
    }
}
QVariantList Catalog::installed() const {
    QVariantList out;
    for (const auto &value : modelDirectories()) {
        const auto entry = value.toMap();
        const auto dir = QDir(entry["sizePath"].toString());
        QJsonArray candidates;
        for (const auto &f : dir.entryInfoList({"*.gguf"}, QDir::Files | QDir::NoSymLinks, QDir::Name))
            if (safeFile(f.fileName()) && realFile(f.absoluteFilePath(), f.size()))
                candidates.append(QJsonObject{{"path", f.fileName()}, {"size", f.size()}});
        for (const auto &v : variants(candidates, QString{}, QString{})) {
            auto row = v.toMap();
            const auto first = row["parts"].toList().first().toMap()["name"].toString();
            row["localPath"] = dir.filePath(first);
            row["fit"] = ramFit(row["bytes"].toLongLong(), ramBytes_);
            const auto meta = localMetadata(row["localPath"].toString());
            for (auto it = meta.cbegin(); it != meta.cend(); ++it) row[it.key()] = it.value();
            row["removable"] = entry["removable"];
            out.append(row);
        }
    }
    return out;
}
void Catalog::download(int i) {
    if (transfer_ || i < 0 || i >= items_.size()) return;
    const auto v = items_[i].toMap();
    if (!v["file"].toBool() || !safeRepo(v["repo"].toString())) return;
    const auto found = localFile(v);
    if (!found.isEmpty()) { emit saved(QUrl::fromLocalFile(found)); state_ = "already"; refreshLocal(); emit changed(); return; }
    queue_ = v["parts"].toList();
    if (queue_.isEmpty()) return;
    groupRepo_ = v["repo"].toString(); groupRevision_ = v["revision"].toString();
    groupDir_ = bundleDirectory(v); activeVariant_ = v;
    total_ = v["bytes"].toLongLong(); received_ = 0; partIndex_ = 0;
    if ((directory_ != defaultDirectory_ && !ModelPaths::onSelectedVolume("text",directory_)) || QFileInfo(directory_).isSymLink() || QFileInfo(groupDir_).isSymLink() || !QDir().mkpath(groupDir_)) {
        state_ = "disk"; emit changed(); return;
    }
    qint64 missing = 0;
    for (const auto &e : queue_) {
        const auto p = e.toMap();
        const auto size = p["bytes"].toLongLong();
        if (!realFile(QDir(groupDir_).filePath(p["name"].toString()), size)) missing += size;
    }
    if (QStorageInfo(groupDir_).bytesAvailable() < missing) { state_ = "disk"; emit changed(); return; }
    aborted_ = false; transferred_ = 0; missing_ = missing;
    downloadPart();
}
void Catalog::downloadPart() {
    while (partIndex_ < queue_.size()) {
        const auto p = queue_[partIndex_].toMap();
        expectedSize_ = p["bytes"].toLongLong();
        target_ = QDir(groupDir_).filePath(p["name"].toString());
        if (!realFile(target_, expectedSize_)) break;
        received_ += expectedSize_; ++partIndex_;
    }
    if (partIndex_ >= queue_.size()) {
        const auto installed = localFile(activeVariant_);
        state_ = installed.isEmpty() ? "error" : "saved";
        refreshLocal(); emit changed();
        if (!installed.isEmpty()) emit saved(QUrl::fromLocalFile(installed));
        return;
    }
    const auto part = queue_[partIndex_].toMap();
    if (!safeFile(part["path"].toString()) || QFileInfo::exists(target_) || QFileInfo(target_).isSymLink()) {
        state_ = "error"; emit changed(); return;
    }
    file_ = std::make_unique<QSaveFile>(target_);
    if (!file_->open(QIODevice::WriteOnly)) { file_.reset(); state_ = "disk"; emit changed(); return; }
    auto *p = get(hub("/" + groupRepo_ + "/resolve/" + groupRevision_ + "/" + part["path"].toString()), true);
    p->setReadBufferSize(1 << 20);
    transfer_ = p; writeError_ = false; magic_.clear(); partReceived_ = 0; transferUiClock_.start();
    const auto sha = part["sha"].toString();
    expectedHash_ = validSha(sha) ? sha.toLatin1() : QByteArray{};
    hash_ = std::make_unique<QCryptographicHash>(QCryptographicHash::Sha256);
    auto drain = [this,p] {
        if (!p->isOpen() || !file_ || writeError_) return;
        const auto data = p->readAll();
        if (data.isEmpty()) return;
        if (magic_.size() < 4) magic_ += data.left(4 - magic_.size());
        if ((magic_.size() == 4 && magic_ != "GGUF") || partReceived_ + data.size() > expectedSize_ ||
            file_->write(data) != data.size()) { writeError_ = true; return; }
        partReceived_ += data.size(); received_ += data.size(); transferred_ += data.size(); hash_->addData(data);
        if (transferUiClock_.elapsed() >= 100) { transferUiClock_.restart(); emit changed(); }
    };
    connect(p, &QIODevice::readyRead, this, [this,p,drain] { drain(); if (writeError_) p->abort(); });
    connect(p, &QNetworkReply::finished, this, [this,p,drain] {
        drain();
        const bool ok = !aborted_ && !writeError_ && p->error() == QNetworkReply::NoError &&
            partReceived_ == expectedSize_ && magic_ == "GGUF" &&
            (expectedHash_.isEmpty() || hash_->result().toHex() == expectedHash_) && file_->commit();
        file_.reset(); hash_.reset(); transfer_.clear(); p->deleteLater();
        if (!ok) { state_ = aborted_ ? "cancelled" : "error"; emit changed(); return; }
        ++partIndex_; downloadPart();
    });
    state_ = "downloading"; emit changed();
}
void Catalog::cancel() { if (transfer_) { aborted_ = true; transfer_->abort(); } }
void Catalog::use(const QString &path) {
    for (const auto &row : installed())
        if (row.toMap()["localPath"].toString() == path) { emit useRequested(QUrl::fromLocalFile(path)); return; }
}
bool Catalog::remove(const QString &path) {
    if (transfer_) return false;
    for (const auto &entry : installed()) {
        const auto item = entry.toMap();
        if (item["localPath"].toString() != path || !item["removable"].toBool()) continue;
        const auto dir = QDir(QFileInfo(path).absolutePath());
        bool ok = true;
        for (const auto &e : item["parts"].toList()) {
            const auto member = e.toMap();
            const auto file = dir.filePath(member["name"].toString());
            if (!realFile(file, member["bytes"].toLongLong()) || !QFile::remove(file)) ok = false;
        }
        refreshLocal(); emit changed(); return ok;
    }
    return false;
}
