#pragma once
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <QVariantMap>

// Hardware presence, runtime device enumeration and upstream validation are
// independent evidence. None is equivalent to successful model execution.
namespace Acceleration {
inline QString npuHardware(const QString &root = "/sys/class/accel") {
    QDir dir(root);
    QStringList names;
    for (const auto &entry : dir.entryList({"accel*"}, QDir::Dirs|QDir::NoDotAndDotDot)) {
        if (!QRegularExpression("^accel[0-9]+$").match(entry).hasMatch()) continue;
        QDir device(dir.filePath(entry+"/device"));
        QFile vendor(device.filePath("vendor"));
        if (!vendor.open(QIODevice::ReadOnly)) continue;
        const auto id=vendor.read(32).trimmed();
        const auto driver=QFileInfo(device.filePath("driver")).symLinkTarget();
        if (id=="0x8086" && QFileInfo(driver).fileName()=="intel_vpu")
            names.append("Intel NPU / intel_vpu");
        else if (!driver.isEmpty()) names.append("Accelerator / "+QFileInfo(driver).fileName());
    }
    names.removeDuplicates();
    return names.join(" · ");
}
inline QVariantMap parseDevices(const QByteArray &output) {
    bool found=false, gpu=false, npu=false, listed=false;
    for (const auto &raw: output.left(32768).split('\n')) {
        const auto line=QString::fromUtf8(raw).trimmed();
        if (line=="Available devices:") { found=true; continue; }
        if (!found || line.isEmpty() || line=="(none)") continue;
        if (!raw.startsWith(' ') && !raw.startsWith('\t')) break;
        if (!line.contains(':') && !line.contains("GGML_OPENVINO_DEVICE=")) continue;
        listed=true;
        const auto lower=line.toLower();
        if (lower.contains("openvino") && (lower.contains("npu") || lower.contains("neural processing"))) npu=true;
        if (lower.contains("vulkan") || lower.contains("cuda") || lower.contains("rocm") ||
            lower.contains("hip") || lower.contains("sycl") || lower.contains("opencl") ||
            (lower.contains("openvino") && lower.contains("gpu"))) gpu=true;
    }
    return {{"state",found?"enumerated":"unknown"},{"gpu",gpu},{"npu",npu},{"listed",listed}};
}
// Conservative, exact repo+quant evidence from llama.cpp's OpenVINO
// validated-model table (2026-12-22). Not a model or memory fit guarantee.
inline QString upstreamEvidence(const QVariantMap &row) {
    static const QSet<QString> repos{
        "bartowski/Llama-3.2-1B-Instruct-GGUF",
        "bartowski/Llama-3.2-3B-Instruct-GGUF",
        "Qwen/qwen2.5-1.5b-instruct-q4_k_m",
        "bartowski/Qwen_Qwen3-0.6B-Q4_K_M",
        "bartowski/Qwen_Qwen3-1.7B-Q4_K_M",
        "Qwen/Qwen3-4B-Q4_K_M",
        "bartowski/Qwen_Qwen3.5-0.8B-Q4_K_M",
        "bartowski/Qwen_Qwen3.5-2B-Q4_K_M",
        "bartowski/Phi-3-mini-4k-instruct-Q4_K_M"
    };
    if (!repos.contains(row.value("repo").toString())) return "unknown";
    if (!row.value("file").toBool()) return "repo";
    const auto name=row.value("name").toString();
    if (QRegularExpression("(^|[-_. ])Q4_K_M(?:\\.gguf)?$",QRegularExpression::CaseInsensitiveOption).match(name).hasMatch())
        return "validated";
    return "unknown";
}
}
