#pragma once
#include <QByteArray>
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QString>
#include <QStringList>

namespace ExecutionMode {
// This is evidence from the owned server, not a hardware capability check.
inline bool positiveCounter(const QByteArray &info, const QString &prefix) {
    const auto lines = QString::fromUtf8(info).split('\n');
    for (const auto &line : lines) {
        if (!line.startsWith(prefix)) continue;
        const auto value = line.section(':', 1).trimmed().section(QChar(' '), 0, 0).section('\t', 0, 0);
        bool ok = false;
        const auto count = value.toULongLong(&ok);
        if (ok && count > 0) return true;
    }
    return false;
}
// True for any ggml backend library that is not known to be CPU-only. Unknown
// names count as accelerators so that a new backend is never reported as CPU.
inline bool acceleratorLoaded(const QByteArray &maps) {
    const QByteArray prefix("libggml-");
    for (qsizetype at = maps.indexOf(prefix); at >= 0; at = maps.indexOf(prefix, at + 1)) {
        const auto name = maps.mid(at + prefix.size(), 4);
        if (!name.startsWith("cpu") && !name.startsWith("base") && !name.startsWith("blas")) return true;
    }
    return false;
}
inline QPair<int, int> offloadedLayers(const QByteArray &startup) {
    static const QRegularExpression offload(QStringLiteral("\\boffloaded\\s+([0-9]+)/([0-9]+)\\s+layers\\s+to\\s+GPU\\b"), QRegularExpression::CaseInsensitiveOption);
    auto matches = offload.globalMatch(QString::fromUtf8(startup));
    QPair<int, int> count{-1, -1};
    while (matches.hasNext()) {
        const auto match = matches.next();
        bool layersOk = false, totalOk = false;
        const int x = match.captured(1).toInt(&layersOk), y = match.captured(2).toInt(&totalOk);
        if (layersOk && totalOk && y > 0 && x >= 0 && x <= y) count = {x, y};
    }
    return count;
}
// llama.cpp counts a layer as offloaded even if its MoE experts or FFN weights
// stay in system memory. A full count therefore needs a second look at where
// the weights are: the override warning (only printed with mmap) or CPU-side
// model buffers larger than the token embeddings, which always stay there.
class Placement {
public:
    void line(const QByteArray &text) {
        if (text.contains("tensor overrides to CPU")) { cpuWeights_ = true; return; }
        if (text.contains("n_vocab")) vocab_ = value(text, vocabField(), vocab_);
        else if (text.contains("n_embd")) embd_ = value(text, embdField(), embd_);
        else if (text.contains(" BPW)")) bytes_ = qMax(1.0625, value(text, bpwField(), 0) / 8);
        else if (text.contains("model buffer size")) {
            auto found = bufferField().globalMatch(QString::fromUtf8(text));
            if (!found.hasNext()) return;
            const auto match = found.next();
            const auto name = match.captured(1);
            if (name.startsWith("CPU") || name.endsWith("_Host")) cpuMiB_ += match.captured(2).toDouble();
            const double embeddings = vocab_ * embd_ * bytes_ / (1024 * 1024);
            if (embeddings > 0 && cpuMiB_ > embeddings * 1.05 + 0.05) cpuWeights_ = true;
        } else {
            const auto count = offloadedLayers(text);
            if (count.first >= 0) { count_ = count; cpuMiB_ = 0; }
        }
    }
    QPair<int, int> count() const { return count_; }
    bool cpuWeights() const { return cpuWeights_; }
private:
    static const QRegularExpression &vocabField() { static const QRegularExpression r(QStringLiteral("\\bn_vocab\\s*=\\s*([0-9]+)"), QRegularExpression::CaseInsensitiveOption); return r; }
    static const QRegularExpression &embdField() { static const QRegularExpression r(QStringLiteral("\\bn_embd\\s*=\\s*([0-9]+)"), QRegularExpression::CaseInsensitiveOption); return r; }
    static const QRegularExpression &bpwField() { static const QRegularExpression r(QStringLiteral("\\(([0-9.]+) BPW\\)"), QRegularExpression::CaseInsensitiveOption); return r; }
    static const QRegularExpression &bufferField() { static const QRegularExpression r(QStringLiteral("(\\S+)\\s+model buffer size\\s*=\\s*([0-9.]+)\\s*MiB"), QRegularExpression::CaseInsensitiveOption); return r; }
    static double value(const QByteArray &text, const QRegularExpression &field, double fallback) {
        auto found = field.globalMatch(QString::fromUtf8(text));
        return found.hasNext() ? found.next().captured(1).toDouble() : fallback;
    }
    QPair<int, int> count_{-1, -1};
    double vocab_ = 0, embd_ = 0, bytes_ = 1.0625, cpuMiB_ = 0;
    bool cpuWeights_ = false;
};
// Retain only the validated placement, independently of the diagnostic log
// tail. Chunk boundaries may split a line; incomplete oversized lines are
// discarded, never interpreted based on a truncated prefix or suffix.
class StartupEvidence {
public:
    void append(const QByteArray &bytes) {
        qsizetype start = 0;
        while (start < bytes.size()) {
            const qsizetype newline = bytes.indexOf('\n', start);
            const qsizetype end = newline < 0 ? bytes.size() : newline;
            const qsizetype length = end - start;
            if (!discard_) {
                if (length <= 8192 - pending_.size()) pending_.append(bytes.constData() + start, length);
                else { pending_.clear(); discard_ = true; }
            }
            if (newline < 0) break;
            finish();
            start = end + 1;
        }
    }
    void finish() {
        if (!discard_) placement_.line(pending_);
        pending_.clear(); discard_ = false;
    }
    void reset() { pending_.clear(); placement_ = {}; discard_ = false; }
    const Placement &placement() const { return placement_; }
    // Canonical startup text, readable by classify().
    QByteArray data() const {
        const auto [layers, total] = placement_.count();
        if (layers < 0) return {};
        const auto count = QByteArray("offloaded ") + QByteArray::number(layers) + "/" + QByteArray::number(total) + " layers to GPU";
        return placement_.cpuWeights() ? QByteArray("tensor overrides to CPU\n") + count : count;
    }
private:
    QByteArray pending_;
    Placement placement_;
    bool discard_ = false;
};
// Nothing after the engine's own "model loaded" line may reach the log file.
// The server accepts requests from then on, and even at default verbosity
// llama.cpp quotes parts of a malformed request in its error messages.
class StartupLogGate {
public:
    QByteArray pass(const QByteArray &bytes) {
        if (sealed_) return {};
        const QByteArray marker(": model loaded");
        const QByteArray joined = carry_ + bytes;
        const qsizetype at = joined.indexOf(marker);
        if (at < 0) { carry_ = joined.right(marker.size() - 1); return bytes; }
        sealed_ = true;
        return bytes.left(at + marker.size() - carry_.size()) + "\n";
    }
    bool sealed() const { return sealed_; }
    void reset() { carry_.clear(); sealed_ = false; }
private:
    QByteArray carry_;
    bool sealed_ = false;
};
inline QString classify(const QByteArray &maps, const QList<QByteArray> &fdinfos, const QByteArray &startup) {
    QStringList backends;
    if (maps.contains("libggml-vulkan.so")) backends << "vulkan";
    if (maps.contains("libggml-cuda.so")) backends << "cuda";
    if (maps.contains("libggml-hip.so")) backends << "rocm";
    if (maps.contains("libggml-sycl.so")) backends << "sycl";
    if (maps.contains("libggml-opencl.so")) backends << "opencl";
    if (maps.contains("libggml-cann.so")) backends << "cann";
    // Several loaded accelerator libraries are not proof which one offloaded the model.
    const auto gpu = backends.size() == 1 ? QStringLiteral("gpu-") + backends.front() : QStringLiteral("gpu");
    StartupEvidence evidence;
    evidence.append(startup); evidence.finish();
    const auto [layers, total] = evidence.placement().count();
    if (layers == 0) return "cpu";
    if (layers > 0) {
        const auto fraction = QStringLiteral(":%1/%2").arg(layers).arg(total);
        return (layers == total && !evidence.placement().cpuWeights() ? gpu : QStringLiteral("hybrid")) + fraction;
    }
    // Some releases omit layer counts at normal verbosity. On DRM drivers, a
    // positive per-client compute/render counter plus GPU-resident memory is
    // evidence of actual GPU activity. Never use global device utilization.
    for (const auto &info : fdinfos) {
        if (!info.contains("drm-driver:")) continue;
        // Region names differ per driver: amdgpu gtt/vram, xe gtt/vramN/stolen, i915 system0/localN.
        bool memory = false;
        for (const char *key : {"drm-resident-gtt:", "drm-resident-vram:", "drm-memory-vram:",
                 "drm-resident-vram0:", "drm-resident-vram1:", "drm-resident-stolen:",
                 "drm-resident-system0:", "drm-resident-local0:", "drm-resident-local1:"})
            memory = memory || positiveCounter(info, key);
        const bool compute = positiveCounter(info, "drm-cycles-ccs:") ||
            positiveCounter(info, "drm-cycles-rcs:") || positiveCounter(info, "drm-engine-compute:") ||
            positiveCounter(info, "drm-engine-gfx:") || positiveCounter(info, "drm-engine-render:");
        if (memory && compute) return "gpu-active";
    }
    if (!acceleratorLoaded(maps) && maps.contains("libggml-cpu")) return "cpu";
    return "unknown"; // a loaded GPU library alone does not establish offload
}
inline QString inspect(qint64 pid, const QByteArray &startup) {
    if (pid <= 0) return "unknown";
    const QString root = QStringLiteral("/proc/%1/").arg(pid);
    QFile mapsFile(root + "maps");
    const auto maps = mapsFile.open(QIODevice::ReadOnly) ? mapsFile.read(2*1024*1024) : QByteArray{};
    QList<QByteArray> infos;
    const QDir dir(root + "fdinfo");
    int examined = 0;
    for (const auto &name : dir.entryList(QDir::Files | QDir::NoDotAndDotDot)) {
        if (++examined > 256) break;
        QFile f(dir.filePath(name));
        if (f.open(QIODevice::ReadOnly)) { const auto info = f.read(16384); if (info.contains("drm-driver:")) infos.append(info); }
    }
    return classify(maps, infos, startup);
}
}
