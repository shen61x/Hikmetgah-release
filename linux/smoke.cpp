#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QTextStream>
#include <QTimer>
#include <memory>

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("Hikmetgâh Linux Build Smoke Test");
    QQmlEngine engine;
    QQmlComponent component(&engine);
    component.setData(R"(
import QtQuick
import QtQuick.Window
Window {
    width: 420
    height: 160
    color: "#0f1613"
    title: "Hikmetgâh · Build Smoke Test"
    Text {
        anchors.centerIn: parent
        color: "#a9f2c8"
        text: "Hikmetgâh · Qt Quick"
        font.pixelSize: 24
    }
}
    )", QUrl());
    std::unique_ptr<QObject> root(component.create());
    auto *window = qobject_cast<QQuickWindow *>(root.get());
    if (!window) {
        QTextStream(stderr) << component.errorString();
        return 1;
    }
    if (app.arguments().contains("--smoke")) {
        QObject::connect(window, &QQuickWindow::frameSwapped, &app, &QCoreApplication::quit);
        QTimer::singleShot(5000, &app, [&app]{ app.exit(2); });
    }
    window->show();
    return app.exec();
}
