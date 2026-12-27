#pragma once
#include "../../shared/modeladvisor.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QVariantMap>

// Qt view of shared/modeladvisor.h. Reads local hardware files only; the
// estimate itself lives in the shared header and is identical on macOS.
namespace Advisor {
struct Gpu { QString name; double vram = 0; bool present = false, integrated = false; };

inline QString readText(const QString &path, qint64 limit = 4096) {
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? QString::fromUtf8(f.read(limit)).trimmed() : QString{};
}
// Local PCI name database, e.g. "Navi 33 [Radeon RX 7600]". Missing on some systems.
inline QString pciName(const QString &vendor, const QString &device, const QStringList &files) {
    const auto v = vendor.mid(2).toLower().toLatin1(), d = device.mid(2).toLower().toLatin1();
    if (v.size() != 4 || d.size() != 4) return {};
    for (const auto &path : files) {
        QFile f(path);
        if (!f.open(QIODevice::ReadOnly)) continue;
        bool inside = false;
        while (!f.atEnd()) {
            const auto line = f.readLine(1024);
            if (line.startsWith('#') || line.trimmed().isEmpty()) continue;
            if (!line.startsWith('\t')) { if (inside) break; inside = line.startsWith(v); }
            else if (inside && !line.startsWith("\t\t") && line.mid(1, 4) == d) return QString::fromUtf8(line.mid(5)).trimmed();
        }
    }
    return {};
}
inline Gpu detectGpu(const QString &cpu, const QString &root = "/") {
    const QDir base(root);
    const QStringList ids{base.filePath("usr/share/hwdata/pci.ids"), base.filePath("usr/share/misc/pci.ids")};
    int cpuClass = -1, igpu = -1;
    hik_match_cpu(cpu.toUtf8().constData(), &cpuClass, &igpu);
    Gpu best;
    double bestBandwidth = -1;
    const QDir drm(base.filePath("sys/class/drm"));
    for (const auto &card : drm.entryList({"card*"}, QDir::Dirs | QDir::NoDotAndDotDot)) {
        if (!QRegularExpression("^card[0-9]+$").match(card).hasMatch()) continue;
        const auto dev = drm.filePath(card + "/device/");
        const auto vendor = readText(dev + "vendor"), device = readText(dev + "device");
        if (vendor != "0x8086" && vendor != "0x1002" && vendor != "0x10de") continue;
        Gpu g;
        g.present = true;
        g.name = pciName(vendor, device, ids);
        g.vram = readText(dev + "mem_info_vram_total").toDouble() / 1073741824.0;
        if (vendor == "0x10de") {
            const QDir nvidia(base.filePath("proc/driver/nvidia/gpus"));
            const auto slot = QFileInfo(dev).canonicalFilePath().section('/', -1);
            const auto entries = nvidia.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
            for (const auto &entry : entries) {
                if (entries.size() > 1 && entry != slot) continue;
                const auto model = QRegularExpression("Model:\\s*([^\\n]+)").match(readText(nvidia.filePath(entry + "/information")));
                if (model.hasMatch()) g.name = model.captured(1).trimmed();
            }
        }
        const int known = hik_match_gpu(g.name.toUtf8().constData(), g.vram);
        // Unlisted card: integrated when Intel, or when the processor brings its own Radeon.
        g.integrated = known < 0 && (vendor == "0x8086" || (vendor == "0x1002" && (igpu >= 0 || g.vram < 2)));
        const double bandwidth = known >= 0 ? hik_hw_at(known)->bandwidth : g.integrated ? 0 : 1;
        if (bandwidth > bestBandwidth) { best = g; bestBandwidth = bandwidth; }
    }
    return best;
}
inline hik_device device(const QString &cpu, const Gpu &gpu, double ramGiB, int engine) {
    return hik_device_resolve(HIK_LINUX, cpu.toUtf8().constData(), gpu.integrated ? "" : gpu.present && gpu.name.isEmpty() ? "?" : gpu.name.toUtf8().constData(),
                              gpu.integrated, ramGiB, gpu.vram, 0, 0, engine);
}
// row: an entry of Catalog::items(); "file" rows have a size, repository rows do not.
inline QVariantMap advise(const QVariantMap &row, const hik_device &device, int context) {
    const bool file = row.value("file").toBool();
    const auto topology = row.value("topology").toString();
    const bool conflict = row.value("topologyConflict").toBool();
    const int kind = conflict ? HIK_TOPO_UNKNOWN : topology == "Dense" ? HIK_TOPO_DENSE :
        topology == "MoE" || row.value("topologyHint").toString() == "MoE" ? HIK_TOPO_MOE : HIK_TOPO_UNKNOWN;
    double params = row.value("declaredParameters").toDouble() / 1e9;
    if (params <= 0) params = row.value("hubParameters").toDouble() / 1e9;
    // Prefer the full path: quantization may only be in the folder name.
    const auto parts = row.value("parts").toList();
    QString name = file ? row.value("name").toString() + ".gguf" : QString{};
    if (file && hik_find_quant(name.toUtf8().constData()) < 0 && !parts.isEmpty()) name = parts.first().toMap().value("path").toString();
    const auto a = hik_advise(&device, row.value("repo").toString().toUtf8().constData(), name.toUtf8().constData(),
                              file ? row.value("bytes").toLongLong() : 0, kind, params,
                              row.value("declaredActiveParameters").toDouble() / 1e9, context);
    QVariantList tested;
    for (int i = 0; i < a.comparison_count; ++i) {
        const auto *b = hik_bench_at(a.comparisons[i]);
        const auto memory = QString::fromUtf8(b->memory);
        tested.append(QVariantMap{{"device", QString::fromUtf8(b->device) + (memory.isEmpty() ? "" : ", " + memory)},
            {"model", QString::fromUtf8(b->model) + " " + b->quant},
            {"backend", QString::fromUtf8(b->backend) + (b->mode == HIK_MODE_HYBRID ? " + CPU" : "")},
            {"tps", b->tps}, {"build", QString::fromUtf8(b->build)}, {"date", QString::fromUtf8(b->date)},
            {"sourceState", b->date_is_retrieval != 0}, {"url", QString::fromUtf8(b->url)}});
    }
    return {{"level", a.level}, {"coarse", a.coarse}, {"mode", a.mode}, {"basis", a.basis}, {"confidence", a.confidence},
        {"notes", a.notes}, {"low", hik_round(a.tps_low)}, {"high", hik_round(a.tps_high)}, {"measured", a.tps_measured},
        {"need", a.need}, {"available", a.available}, {"kv", a.kv}, {"gpuShare", a.gpu_share}, {"params", a.params},
        {"active", a.active}, {"moe", a.topology == HIK_TOPO_MOE}, {"context", context}, {"tested", tested}};
}
}
