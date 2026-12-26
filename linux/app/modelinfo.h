#pragma once
#include <QFile>
#include <QHash>
#include <QString>
#include <QtEndian>
#include <algorithm>
#include <stdexcept>

namespace LinuxModelInfo {
struct Header {
    QString architecture;
    quint64 activeExperts = 0, totalExperts = 0;
    bool embeddedMtp = false, expertCountKnown = false;
};
inline Header inspect(const QString &path) {
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) return {};
    const quint64 limit = std::min<quint64>(f.size(), 64ULL * 1024 * 1024);
    auto valid = [&](quint64 n) {
        const auto pos = f.pos();
        return pos >= 0 && quint64(pos) <= limit && n <= limit - quint64(pos);
    };
    auto read = [&](quint64 n) {
        if (!valid(n)) throw std::runtime_error("GGUF bounds");
        auto data = f.read(qint64(n));
        if (quint64(data.size()) != n) throw std::runtime_error("GGUF read");
        return data;
    };
    auto skip = [&](quint64 n) {
        if (!valid(n) || !f.seek(f.pos() + qint64(n))) throw std::runtime_error("GGUF skip");
    };
    auto number = [&](int width) {
        const auto bytes = read(width);
        quint64 value = 0;
        for (int i = 0; i < width; ++i) value |= quint64(uchar(bytes[i])) << (8 * i);
        return value;
    };
    auto string = [&](bool decode) {
        const auto n = number(8);
        if (!decode) { skip(n); return QString{}; }
        if (n == 0 || n > 4096) throw std::runtime_error("GGUF string");
        return QString::fromUtf8(read(n));
    };
    auto width = [](quint64 type) {
        constexpr int widths[] = {1,1,2,2,4,4,4,1,0,0,8,8,8};
        return type < 13 ? widths[type] : 0;
    };
    auto skipValue = [&](quint64 type) {
        if (const auto w = width(type)) skip(w);
        else if (type == 8) string(false);
        else if (type == 9) {
            const auto part = number(4), count = number(8);
            if (const auto w = width(part)) {
                if (count > limit / w) throw std::runtime_error("GGUF array");
                skip(count * w);
            } else if (part == 8 && count <= 400000) {
                for (quint64 i = 0; i < count; ++i) string(false);
            } else throw std::runtime_error("GGUF array");
        } else throw std::runtime_error("GGUF type");
    };
    try {
        if (read(4) != "GGUF") return {};
        const auto version = number(4), tensors = number(8), properties = number(8);
        if ((version != 2 && version != 3) || tensors > 100000 || properties > 20000) return {};
        Header header;
        QHash<QString,quint64> values;
        for (quint64 i = 0; i < properties; ++i) {
            const auto key = string(true);
            const auto type = number(4);
            if (key == "general.architecture" && type == 8) header.architecture = string(true);
            else if ((type == 0 || type == 2 || type == 4 || type == 10) &&
                     (key.endsWith(".nextn_predict_layers") || key.endsWith(".expert_count") || key.endsWith(".expert_used_count")))
                values[key] = number(width(type));
            else skipValue(type);
        }
        if (header.architecture.isEmpty()) return {};
        const auto total = values.value(header.architecture + ".expert_count");
        const auto active = values.value(header.architecture + ".expert_used_count");
        if (values.contains(header.architecture + ".expert_count") && total <= 100000) {
            header.expertCountKnown = true;
            header.totalExperts = total;
            if (active > 0 && active <= total) header.activeExperts = active;
        }
        const auto layers = values.value(header.architecture + ".nextn_predict_layers");
        if (layers == 0 || layers > 32) return header;
        QHash<QString,quint8> found;
        const QString project = ".nextn.eh_proj.weight", eNorm = ".nextn.enorm.weight", hNorm = ".nextn.hnorm.weight";
        for (quint64 i = 0; i < tensors; ++i) {
            const auto name = string(true);
            const auto dims = number(4);
            if (dims == 0 || dims > 8) return {};
            skip(dims * 8 + 12);
            const auto suffix = name.endsWith(project) ? project : name.endsWith(eNorm) ? eNorm : name.endsWith(hNorm) ? hNorm : QString{};
            if (!suffix.isEmpty()) {
                auto &flags = found[name.chopped(suffix.size())];
                flags |= suffix == project ? 1 : 2;
            }
        }
        for (const auto flags : found) if (flags == 3) { header.embeddedMtp = true; break; }
        return header;
    } catch (const std::runtime_error &) { return {}; }
}
}
