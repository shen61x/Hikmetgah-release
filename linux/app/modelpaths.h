#pragma once
#include <QDir>
#include <QFileInfo>
#include <QSettings>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUrl>

namespace ModelPaths {
inline QString dataRoot() {
    const auto env = qEnvironmentVariable("HIKMETGAH_LINUX_DATA_DIR");
    return QDir::isAbsolutePath(env) ? env : QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
}
inline QString settingFile() { return QDir(dataRoot()).filePath("model-paths.ini"); }
inline QString chosen(const QString &key, const QString &fallback) {
    QSettings settings(settingFile(), QSettings::IniFormat);
    const auto value = settings.value(key).toString();
    return QDir::isAbsolutePath(value) ? QDir::cleanPath(value) : fallback;
}
inline QString folder(const QUrl &url) {
    if (!url.isLocalFile()) return {};
    const QFileInfo f(url.toLocalFile());
    return f.isDir() && f.isWritable() && !f.isSymLink() ? f.canonicalFilePath() : QString{};
}
inline QByteArray volume(const QString &path) {
    const QStorageInfo storage(path);
    return storage.isValid() && storage.isReady() ? storage.device() : QByteArray{};
}
inline bool onSelectedVolume(const QString &key, const QString &path) {
    QSettings settings(settingFile(),QSettings::IniFormat);
    const auto expected=settings.value(key+"Volume").toByteArray();
    return QFileInfo(path).isDir() && (expected.isEmpty() || volume(path)==expected);
}
inline bool save(const QString &key, const QString &value) {
    if (!QDir().mkpath(dataRoot())) return false;
    QSettings settings(settingFile(), QSettings::IniFormat);
    settings.setValue(key, value);
    settings.sync();
    return settings.status() == QSettings::NoError;
}
}
