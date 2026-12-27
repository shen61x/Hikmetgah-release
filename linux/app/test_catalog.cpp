#include "catalog.h"
#include <QCoreApplication>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QtGlobal>
#include <iostream>

#define CHECK(expr) do { if (!(expr)) { std::cerr << "Failed at line " << __LINE__ << ": " #expr << '\n'; return 1; } } while (false)

static QJsonObject file(const char *path, qint64 size) {
    return {{"path", QString::fromUtf8(path)}, {"size", QJsonValue(size)},
        {"lfs", QJsonObject{{"oid", QString(64, 'a')}}}};
}
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const QJsonArray rows{
        file("UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf", 9111111111LL),
        file("UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf", 12000000000LL),
        file("UD-Q6_K/Qwen4-35B-A3B-UD-Q6_K-00002-of-00003.gguf", 9100000000LL),
        file("Qwen4-35B-Q2_K.gguf", 10500000000LL),
        file("mmproj-F16.gguf", 900000000LL),
        file("MTP/mtp-Qwen4-35B-A3B-Q4_K.gguf", 1580000000LL),
        file("MTP/dflash-Qwen4-35B-A3B-Q4_K_M.gguf", 240000000LL),
        file("mtp-Qwen4-35B-A3B-Q8_0.gguf", 2010000000LL),
        file("dflash-Qwen4-35B-A3B-Q8_0.gguf", 430000000LL),
        file("Draft/second.gguf", 12345678LL),
        file("../bad.gguf", 1000000000LL),
        file("dupe-00001-of-00002.gguf", 100LL),
        file("dupe-00001-of-00002.gguf", 100LL),
        file("dupe-00002-of-00002.gguf", 100LL)
    };
    const auto list = Catalog::variants(rows, "unsloth/Qwen4-35B-A3B-GGUF", "main");
    CHECK(list.size() == 2);
    int seen = 0;
    for (const auto &entry : list) {
        const auto row = entry.toMap();
        if (row["name"].toString() == "Qwen4-35B-A3B-UD-Q4_K_XL") {
            CHECK(row["count"].toInt() == 2 && row["bytes"].toLongLong() == 21111111111LL);
            const auto parts = row["parts"].toList();
            CHECK(parts.size() == 2);
            CHECK(parts.first().toMap()["name"].toString().endsWith("00001-of-00002.gguf"));
            CHECK(parts.last().toMap()["name"].toString().endsWith("00002-of-00002.gguf"));
            ++seen;
        }
    }
    CHECK(seen == 1);
    CHECK(Catalog::codingModel("unsloth/DeepSeek-Coder-V2-Lite-Instruct-GGUF", {}));
    CHECK(Catalog::codingModel("publisher/General-8B", QJsonArray{"text-to-code"}));
    CHECK(!Catalog::codingModel("author/Codec-Tokenizer", QJsonArray{"codecs"}));
    CHECK(Catalog::ramFit(23000000000LL, 16LL * 1073741824) == "oversized");
    CHECK(Catalog::ramFit(7000000000LL, 16LL * 1073741824) == "optimal");
    CHECK(Catalog::ramFit(1000000000LL, 16LL * 1073741824) == "light");
    CHECK(Catalog::ramFit(491000000LL, qint64(3.8 * 1073741824.0)) == "oversized");
    CHECK(Catalog::ramFit(491000000LL, 4LL * 1073741824) == "tight");
    CHECK(Catalog::ramFit(491000000LL, 6LL * 1073741824) == "optimal");
    CHECK(Catalog::ramFit(7000000000LL, 6LL * 1073741824) == "oversized");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "test-moe"}}}})["topology"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"tags", QJsonArray{"dense"}}})["topology"].toString() == "Dense");
    CHECK(Catalog::hubMetadata(QJsonObject{{"id", "example/Unknown-A3B"}})["topology"].toString().isEmpty());
    CHECK(Catalog::hubMetadata(QJsonObject{{"tags", QJsonArray{"moe", "dense"}}})["topology"].toString().isEmpty());
    CHECK(Catalog::hubMetadata(QJsonObject{{"config", QJsonObject{{"architectures", QJsonArray{"ExampleMoeForCausalLM"}}}}})["topology"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"total", 30000000}}}})["parameters"].toLongLong() == 0);
    const auto hint = Catalog::hubMetadata(QJsonObject{{"id", "example/Neutral-30B-A3B-GGUF"}});
    CHECK(hint["topology"].toString().isEmpty() && hint["topologyHint"].toString() == "MoE");
    CHECK(hint["declaredParameters"].toDouble() == 30e9 && hint["declaredActiveParameters"].toDouble() == 3e9);
    CHECK(Catalog::hubMetadata(QJsonObject{{"id", "example/Neutral-30B-A3B"}, {"tags", QJsonArray{"dense"}}})["topologyHint"].toString().isEmpty());
    CHECK(Catalog::hubMetadata(QJsonObject{{"id", "example/Neutral-3B-A30B"}})["topologyHint"].toString().isEmpty());
    CHECK(Catalog::hubMetadata(QJsonObject{{"id", "example/Neutral-MoE"}})["topologyHint"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"arch", "sample-moe"}}}})["topology"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "qwen3"}}}})["topology"].toString() == "Dense");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "qwen3moe"}}}})["topology"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "qwen35"}}}})["topology"].toString() == "Dense");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "qwen35moe"}}}})["topology"].toString() == "MoE");
    CHECK(Catalog::hubMetadata(QJsonObject{{"gguf", QJsonObject{{"architecture", "gemma4"}}}})["topology"].toString().isEmpty());
    // Shared advisor through the Qt glue: catalog rows in, one card out.
    {
        const auto laptop = Advisor::device("Intel(R) Core(TM) i7-8550U CPU @ 1.80GHz", {"", 0, true, true}, 15.5, HIK_ENGINE_GPU);
        const auto desktop = Advisor::device("13th Gen Intel(R) Core(TM) i5-13400F", {"NVIDIA GeForce RTX 4060", 8, true, false}, 15.5, HIK_ENGINE_GPU);
        const QVariantMap dense{{"file", true}, {"repo", "Qwen/Qwen3-8B-GGUF"}, {"name", "Qwen3-8B-Q4_K_M"}, {"bytes", 5027783488LL}, {"topology", "Dense"}};
        auto a = Advisor::advise(dense, laptop, 4096);
        CHECK(a["level"].toInt() == HIK_LEVEL_SLOW && a["mode"].toInt() == HIK_MODE_IGPU && a["high"].toDouble() > 0);
        a = Advisor::advise(dense, desktop, 4096);
        CHECK(a["level"].toInt() == HIK_LEVEL_FLUENT && a["mode"].toInt() == HIK_MODE_GPU && a["basis"].toInt() == HIK_BASIS_SIMILAR_HARDWARE);
        CHECK(!a["tested"].toList().isEmpty() && a["tested"].toList().first().toMap()["url"].toString().startsWith("https://"));
        CHECK(a["measured"].toDouble() == 0);
        // The quantization may only be stated in the folder.
        QVariantMap folder = dense;
        folder["name"] = "Qwen3-8B";
        folder["parts"] = QVariantList{QVariantMap{{"path", "Q4_K_M/Qwen3-8B.gguf"}}};
        CHECK(Advisor::advise(folder, desktop, 4096)["high"] == a["high"]);
        const QVariantMap moe{{"file", true}, {"repo", "x/Neutral-30B-A3B-GGUF"}, {"name", "Neutral-30B-A3B-Q4_K_M"}, {"bytes", 18600000000LL},
            {"topologyHint", "MoE"}, {"declaredParameters", 30e9}, {"declaredActiveParameters", 3e9}};
        a = Advisor::advise(moe, desktop, 4096);
        CHECK(a["moe"].toBool() && a["active"].toDouble() == 3 && a["level"].toInt() == HIK_LEVEL_NOFIT && a["high"].toDouble() == 0);
        // Search result without a selected file
        a = Advisor::advise({{"file", false}, {"repo", "x/Neutral-GGUF"}, {"hubParameters", 4e9}}, desktop, 4096);
        CHECK((a["notes"].toInt() & HIK_NOTE_ASSUMED_Q4) && a["high"].toDouble() > 0);
        a = Advisor::advise({{"file", false}, {"repo", "x/Neutral-GGUF"}}, desktop, 4096);
        CHECK(a["level"].toInt() == HIK_LEVEL_UNKNOWN && a["high"].toDouble() == 0);

        // Detection from a fixture instead of the real machine
        QTemporaryDir root;
        CHECK(root.isValid());
        auto put = [&](const QString &path, const QByteArray &data) {
            QFile f(root.filePath(path));
            return QDir().mkpath(QFileInfo(f).path()) && f.open(QIODevice::WriteOnly) && f.write(data) == data.size();
        };
        CHECK(!Advisor::detectGpu("Mystery CPU", root.path()).present);
        CHECK(put("sys/class/drm/card0/device/vendor", "0x8086\n") && put("sys/class/drm/card0/device/device", "0x46a6\n"));
        const char *cpu = "12th Gen Intel(R) Core(TM) i7-12700H";
        auto gpu = Advisor::detectGpu(cpu, root.path());
        CHECK(gpu.present && gpu.integrated);
        // The Panther Lake 325 reports only "Intel Graphics" and the CPU has
        // no H/X suffix. The exact SKU must resolve to the four-Xe-core class.
        CHECK(put("sys/class/drm/card0/device/device", "0xb090\n"));
        const QString pantherCpu = "Intel(R) Core(TM) Ultra 5 325";
        const auto pantherGpu = Advisor::detectGpu(pantherCpu, root.path());
        CHECK(pantherGpu.present && pantherGpu.integrated);
        const auto panther = Advisor::device(pantherCpu, pantherGpu, 15.15, HIK_ENGINE_GPU);
        CHECK(panther.gpu == hik_hw_find("igpu-ptl4") && panther.cpu == hik_hw_find("cpu-u325"));
        const auto verifiedAdvice = Advisor::advise({{"file", false}, {"repo", "Qwen/Qwen3-8B-GGUF"}, {"hubParameters", 8.19e9}}, panther, 4096);
        CHECK(verifiedAdvice["high"].toDouble() > 0 && verifiedAdvice["basis"].toInt() == HIK_BASIS_SIMILAR_HARDWARE);
        const auto comparison = verifiedAdvice["tested"].toList();
        CHECK(!comparison.isEmpty() && comparison.first().toMap()["device"].toString().contains("Core Ultra 5 325"));
        CHECK(put("sys/class/drm/card0/device/device", "0x46a6\n"));
        CHECK(put("sys/class/drm/card1/device/vendor", "0x10de\n") && put("sys/class/drm/card1/device/device", "0x28e0\n"));
        CHECK(put("proc/driver/nvidia/gpus/0000:01:00.0/information", "Model: \t\t NVIDIA GeForce RTX 4060 Laptop GPU\nIRQ: 1\n"));
        gpu = Advisor::detectGpu(cpu, root.path());
        CHECK(!gpu.integrated && gpu.name == "NVIDIA GeForce RTX 4060 Laptop GPU");
        CHECK(put("sys/class/drm/card2/device/vendor", "0x1002\n") && put("sys/class/drm/card2/device/device", "0x744c\n"));
        CHECK(put("sys/class/drm/card2/device/mem_info_vram_total", "25753026560\n"));
        CHECK(put("usr/share/misc/pci.ids", "1002  AMD\n\t744c  Navi 31 [Radeon RX 7900 XT/7900 XTX/7900M]\n\t\t0000 1111  Board\n10de  NVIDIA\n"));
        gpu = Advisor::detectGpu(cpu, root.path());
        CHECK(!gpu.integrated && gpu.name.contains("7900") && gpu.vram > 23 && gpu.vram < 25);
    }
    QTemporaryDir tmp;
    CHECK(tmp.isValid());
    CHECK(QDir(tmp.path()).mkdir("models"));
    const QString first = tmp.filePath("models/Test-00001-of-00002.gguf");
    const QString second = tmp.filePath("models/Test-00002-of-00002.gguf");
    const QString unrelated = tmp.filePath("models/keep.txt");
    for (const auto &path : {first, second, unrelated}) {
        QFile f(path);
        CHECK(f.open(QIODevice::WriteOnly));
        CHECK(f.write("GGUFfixture") == 11);
    }
    qputenv("HIKMETGAH_LINUX_DATA_DIR", tmp.path().toUtf8());
    Catalog catalog;
    CHECK(catalog.installed().size() == 1);
    CHECK(catalog.remove(first));
    CHECK(catalog.installed().isEmpty() && !QFileInfo::exists(first) && !QFileInfo::exists(second) && QFileInfo::exists(unrelated));
    // Minimal synthetic GGUF headers: no actual model weights.
    auto writeHeader = [&](const QString &name, quint64 experts, bool activePresent) {
        QByteArray bytes("GGUF");
        auto put = [&](quint64 n, int size) { for (int i=0;i<size;++i) bytes.append(char((n >> (8*i)) & 255)); };
        auto str = [&](QByteArray value) { put(value.size(),8); bytes.append(value); };
        put(3,4); put(0,8); put(activePresent ? 3 : 2,8);
        str("general.architecture"); put(8,4); str("neutral");
        str("neutral.expert_count"); put(4,4); put(experts,4);
        if (activePresent) { str("neutral.expert_used_count"); put(4,4); put(2,4); }
        QFile f(tmp.filePath("models/"+name+".gguf"));
        return f.open(QIODevice::WriteOnly) && f.write(bytes)==bytes.size();
    };
    CHECK(writeHeader("Neutral-MoE",8,false));
    CHECK(writeHeader("Neutral-30B-A3B",0,false));
    CHECK(writeHeader("Neutral-8B-A2B",8,true));
    const auto installed = catalog.installed();
    CHECK(installed.size()==3);
    for(const auto &entry : installed) {
        const auto m=entry.toMap(); const auto name=m["name"].toString();
        if (name=="Neutral-MoE") CHECK(m["topology"].toString()=="MoE" && m["experts"].toInt()==8 && !m.contains("activeExperts"));
        if (name=="Neutral-30B-A3B") CHECK(m["topology"].toString()=="Dense" && !m.contains("topologyHint"));
        if (name=="Neutral-8B-A2B") CHECK(m["topology"].toString()=="MoE" && m["activeExperts"].toInt()==2 && m["declaredActiveParameters"].toDouble()==2e9);
    }


    return 0;
}
