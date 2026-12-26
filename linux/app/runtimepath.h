#pragma once
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QStandardPaths>

// An explicitly configured external engine takes priority. The packaged
// engine is the default for fresh AppImage installations; no online lookup.
namespace RuntimePath {
inline QString bundled(const QString &appDir) {
    return QDir::cleanPath(QDir(appDir).absoluteFilePath("../lib/hikmetgah/llama/bin/llama-server-offline"));
}
inline QString select(const QString &overridePath, const QString &appDir) {
    if (!overridePath.isEmpty()) return overridePath;
    const auto candidate=bundled(appDir);
    if (QFileInfo(candidate).isFile() && QFileInfo(candidate).isExecutable()) return candidate;
    return QStandardPaths::findExecutable("llama-server");
}
inline QString selected() {
    return select(qEnvironmentVariable("HIKMETGAH_LLAMA_SERVER"),QCoreApplication::applicationDirPath());
}
}
