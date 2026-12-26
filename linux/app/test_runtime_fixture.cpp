#include <QCoreApplication>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTcpServer>
#include <QTcpSocket>
#include <iostream>

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const auto args = app.arguments();
    if (args.contains("--help")) {
        std::cout << "--spec-type draft-mtp --spec-draft-n-max\n";
        return 0;
    }
    bool valid = false;
    const auto port = args.value(args.indexOf("--port") + 1).toUShort(&valid);
    const auto model = QFileInfo(args.value(args.indexOf("-m") + 1)).fileName();
    if (args.contains("draft-mtp") && model.startsWith("reject-")) return 5;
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
