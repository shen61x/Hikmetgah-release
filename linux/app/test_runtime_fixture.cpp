#include <QCoreApplication>
#include <QFileInfo>
#include <QTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTcpServer>
#include <QTcpSocket>
#include <iostream>

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const auto args = app.arguments();
    const auto capabilities = qEnvironmentVariable("HIKMETGAH_FIXTURE_OPTIONS", "full");
    const bool parallel = capabilities == "full" || capabilities == "partial";
    const bool cache = capabilities == "full";
    if (args.contains("--help")) {
        if (capabilities == "failed-help") return 1;
        std::cout << "--spec-type draft-mtp --spec-draft-n-max\n";
        if (parallel) std::cout << "--parallel N\n";
        else std::cout << "--parallelism N\n";
        if (cache) std::cout << "--cache-ram N\n";
        else std::cout << "--cache-ram-limit N\n";
        if (cache) std::cout << "-lv, --verbosity, --log-verbosity N\n";
        return 0;
    }
    auto option = [&](const QString &key, bool expected, const QString &value) {
        return args.contains(key) == expected && (!expected || args.value(args.indexOf(key)+1) == value);
    };
    if (!option("--parallel", parallel, "1") || !option("--cache-ram", cache, "0") ||
            !option("--log-verbosity", cache, "4") ||
            args.contains("--verbose") || args.contains("--log-verbose")) return 8;
    std::cout << "Fixture startup stdout" << std::endl;
    std::cerr << "Fixture startup stderr" << std::endl;
    bool valid = false;
    const auto port = args.value(args.indexOf("--port") + 1).toUShort(&valid);
    const auto model = QFileInfo(args.value(args.indexOf("-m") + 1)).fileName();
    // llama.cpp b13547 omits the layer count unless verbosity 4 is requested.
    if (model == "first.gguf" && args.contains("--log-verbosity")) {
        std::cout << "offloaded 3/" << std::flush;
        std::cout << "6 layers to GPU" << std::endl;
        for (int i=0;i<150;++i) std::cout << "Startup detail: " << std::string(80,'x') << '\n';
        // Another local client may send a malformed request before the app sees readiness.
        std::cout << "main: model loaded\ngot exception: last read: EARLY_CLIENT_SENTINEL\n";
        std::cout << std::flush; // the offload line has left the 8 KiB diagnostic tail
    }
    if (args.contains("draft-mtp") && model.startsWith("reject-")) return 5;
    if (model.startsWith("fail-")) {
        for (int i=0;i<12;++i) std::cerr << "Diagnostic line " << i << std::endl;
        std::cerr << "Fixture failure reason" << std::endl;
        return 6;
    }
    QTimer::singleShot(400, &app, [] { std::cout << "PRIVATE_CHAT_SENTINEL" << std::endl; });
    QTcpServer server;
    if (!valid || model.isEmpty() || !server.listen(QHostAddress::LocalHost, port)) return 1;
    QObject::connect(&server, &QTcpServer::newConnection, &app, [&] {
        auto *socket = server.nextPendingConnection();
        QObject::connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [socket,model] {
            socket->readAll();
            const auto body = QJsonDocument(QJsonObject{{"data",QJsonArray{QJsonObject{{"id",model}}}}}).toJson(QJsonDocument::Compact);
            socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: " +
                          QByteArray::number(body.size()) + "\r\n\r\n" + body);
            socket->disconnectFromHost();
        });
    });
    return app.exec();
}
