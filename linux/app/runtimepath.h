#pragma once
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>

namespace RuntimePath {
inline bool usable(const QString &path) {
    const QFileInfo f(path);
    return QDir::isAbsolutePath(path) && f.isFile() && f.isExecutable();
}
inline QString bundled(const QString &appDir) {
    return QDir::cleanPath(QDir(appDir).absoluteFilePath("../lib/hikmetgah/llama/bin/llama-server-offline"));
}
inline QString managed(const QString &data) {
    return QDir(data).filePath("hikmetgah-native/lib/hikmetgah/llama/bin/llama-server-offline");
}
inline QString select(const QString &overridePath, const QString &appDir,
                      const QString &data = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation),
                      const QString &home = QDir::homePath()) {
    if (!overridePath.isEmpty()) return overridePath;
    const QStringList candidates{bundled(appDir), managed(data),
        QDir(home).filePath(".local/bin/llama-server"), QDir(home).filePath("bin/llama-server"),
        QStringLiteral("/usr/local/bin/llama-server"), QStringLiteral("/usr/bin/llama-server")};
    for (const auto &candidate : candidates) if (usable(candidate)) return candidate;
    return QStandardPaths::findExecutable("llama-server");
}
inline QString &manualOverride() { static QString path; return path; }
inline QString selected() {
    if (usable(manualOverride())) return manualOverride();
    // An explicit but unusable path is returned as is, so callers can report it.
    return select(qEnvironmentVariable("HIKMETGAH_LLAMA_SERVER"), QCoreApplication::applicationDirPath());
}
}
