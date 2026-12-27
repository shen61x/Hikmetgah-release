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
inline QString classify(const QByteArray &maps, const QList<QByteArray> &fdinfos, const QByteArray &startup) {
    auto backend = QString{};
    if (maps.contains("libggml-vulkan.so")) backend = "vulkan";
    else if (maps.contains("libggml-cuda.so")) backend = "cuda";
    else if (maps.contains("libggml-hip.so")) backend = "rocm";
    else if (maps.contains("libggml-sycl.so")) backend = "sycl";
    else if (maps.contains("libggml-opencl.so")) backend = "opencl";
    else if (maps.contains("libggml-cann.so")) backend = "other";
    const auto gpu = backend.isEmpty() ? QStringLiteral("gpu") : QStringLiteral("gpu-") + backend;
    static const QRegularExpression offload(QStringLiteral("offloaded\\s+(\\d+)/\\d+\\s+layers\\s+to\\s+GPU"), QRegularExpression::CaseInsensitiveOption);
    auto matches = offload.globalMatch(QString::fromUtf8(startup));
    int layers = -1;
    while (matches.hasNext()) layers = matches.next().captured(1).toInt();
    if (layers > 0) return gpu;
    if (layers == 0) return "cpu";
    // Some releases omit layer counts at normal verbosity. On DRM drivers, a
    // positive per-client compute/render counter plus GPU-resident memory is
    // evidence of actual GPU activity. Never use global device utilization.
    for (const auto &info : fdinfos) {
        if (!info.contains("drm-driver:")) continue;
        const bool memory = positiveCounter(info, "drm-resident-gtt:") ||
            positiveCounter(info, "drm-resident-vram:") || positiveCounter(info, "drm-memory-vram:") ||
            positiveCounter(info, "drm-resident-stolen:");
        const bool compute = positiveCounter(info, "drm-cycles-ccs:") ||
            positiveCounter(info, "drm-cycles-rcs:") || positiveCounter(info, "drm-engine-compute:") ||
            positiveCounter(info, "drm-engine-gfx:") || positiveCounter(info, "drm-engine-render:");
        if (memory && compute && !backend.isEmpty()) return gpu;
    }
    const bool anyAccelerator = !backend.isEmpty() || maps.contains("libggml-rpc.so") ||
        maps.contains("libggml-kompute.so") || maps.contains("libggml-zdnn.so") || maps.contains("libggml-virtgpu.so");
    if (!anyAccelerator && maps.contains("libggml-cpu")) return "cpu";
    return "unknown"; // a loaded GPU library alone does not establish offload
}
inline QString inspect(qint64 pid, const QByteArray &startup) {
    if (pid <= 0) return "unknown";
    const QString root = QStringLiteral("/proc/%1/").arg(pid);
    QFile mapsFile(root + "maps");
    if (!mapsFile.open(QIODevice::ReadOnly)) return "unknown";
    const auto maps = mapsFile.read(2*1024*1024);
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
