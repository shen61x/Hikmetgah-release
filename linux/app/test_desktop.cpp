#include "desktop.h"
#include "modelinfo.h"
#include "runtimepath.h"
#include "executionmode.h"
#include <QDir>
#include <sys/stat.h>
#include <QElapsedTimer>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QThread>
#include <QTimer>
#include <iostream>

#define CHECK(expr) do { if (!(expr)) { std::cerr << "Failed at line " << __LINE__ << ": " #expr << '\n'; return 1; } } while (false)

static bool spin(const std::function<bool()> &predicate) {
    QElapsedTimer timer;
    timer.start();
    while (!predicate() && timer.elapsed() < 4500) {
        QCoreApplication::processEvents(QEventLoop::AllEvents, 25);
        QThread::msleep(3);
    }
    return predicate();
}
static QByteArray sampleMtp(bool norm) {
    QByteArray b("GGUF");
    auto num = [&](quint64 n, int bytes) { for (int i=0;i<bytes;++i) b.append(char((n >> (8*i)) & 255)); };
    auto str = [&](const QByteArray &v) { num(v.size(), 8); b += v; };
    num(3,4); num(norm ? 2 : 1,8); num(4,8);
    str("general.architecture"); num(8,4); str("qwen4exp");
    str("qwen4exp.nextn_predict_layers"); num(4,4); num(1,4);
    str("qwen4exp.expert_count"); num(4,4); num(256,4);
    str("qwen4exp.expert_used_count"); num(4,4); num(8,4);
    auto tensor = [&](const QByteArray &name) { str(name); num(1,4); num(32,8); num(0,4); num(0,8); };
    tensor("blk.40.nextn.eh_proj.weight");
    if (norm) tensor("blk.40.nextn.enorm.weight");
    return b;
}
int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    const QByteArray vkMaps = "libggml-cpu-x64.so\nlibggml-vulkan.so";
    const QByteArray gpuInfo = "drm-driver:\txe\ndrm-resident-gtt:\t5570780 KiB\ndrm-cycles-ccs:\t12945887\n";
    CHECK(ExecutionMode::classify(vkMaps,{gpuInfo},{}) == "gpu-active");
    CHECK(ExecutionMode::classify({}, {gpuInfo}, {}) == "gpu-active");
    CHECK(ExecutionMode::classify(vkMaps,{},"offloaded 6/6 layers to GPU") == "gpu-vulkan:6/6");
    CHECK(ExecutionMode::classify(vkMaps,{},"offloaded 3/6 layers to GPU") == "hybrid:3/6");
    CHECK(ExecutionMode::classify(vkMaps,{gpuInfo},"offloaded 0/6 layers to GPU") == "cpu");
    CHECK(ExecutionMode::classify(vkMaps,{}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\txe\ndrm-resident-gtt:\t5 KiB\ndrm-cycles-ccs:\t0\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\txe\ndrm-resident-gtt:\t0 KiB\ndrm-cycles-ccs:\t99\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-resident-gtt:\t5 KiB\ndrm-cycles-ccs:\t99\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver: xe\ndrm-resident-gtt: 5 KiB\n", "drm-driver: xe\ndrm-cycles-ccs: 99\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver: xe\ndrm-resident-gtt: -1 KiB\ndrm-cycles-ccs: 99\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify("libggml-cpu-x64.so",{}, {}) == "cpu");
    CHECK(ExecutionMode::classify("",{}, {}) == "unknown");
    CHECK(ExecutionMode::classify("libggml-base.so.0\nlibggml-blas.so\nlibggml-cpu.so.0",{}, {}) == "cpu");
    for (const auto &backend : {"openvino", "webgpu", "rpc", "future"})
        CHECK(ExecutionMode::classify(QByteArray("libggml-cpu-x64.so\nlibggml-") + backend + ".so",{}, {}) == "unknown");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\ti915\ndrm-resident-system0:\t5 KiB\ndrm-engine-render:\t99 ns\n"}, {}) == "gpu-active");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\ti915\ndrm-resident-local0:\t5 KiB\ndrm-engine-compute:\t99 ns\n"}, {}) == "gpu-active");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\txe\ndrm-resident-vram0:\t5 KiB\ndrm-cycles-ccs:\t99\n"}, {}) == "gpu-active");
    CHECK(ExecutionMode::classify(vkMaps,{"drm-driver:\txe\ndrm-resident-system:\t5 KiB\ndrm-cycles-ccs:\t99\n"}, {}) == "unknown");
    CHECK(ExecutionMode::classify("libggml-cuda.so",{},"offloaded 10/14 layers to GPU") == "hybrid:10/14");
    CHECK(ExecutionMode::classify("libggml-cuda.so",{},"offloaded 14/14 layers to GPU") == "gpu-cuda:14/14");
    CHECK(ExecutionMode::classify("libggml-hip.so",{},"offloaded 14/14 layers to GPU") == "gpu-rocm:14/14");
    CHECK(ExecutionMode::classify("libggml-sycl.so",{},"offloaded 14/14 layers to GPU") == "gpu-sycl:14/14");
    CHECK(ExecutionMode::classify("libggml-opencl.so",{},"offloaded 14/14 layers to GPU") == "gpu-opencl:14/14");
    CHECK(ExecutionMode::classify({}, {}, "offloaded 2/2 layers to GPU") == "gpu:2/2");
    CHECK(ExecutionMode::classify(vkMaps+"\nlibggml-cuda.so",{},"offloaded 2/2 layers to GPU") == "gpu:2/2");
    for (const auto &invalid : {"offloaded 7/6 layers to GPU", "offloaded 0/0 layers to GPU", "offloaded -1/6 layers to GPU", "offloaded 999999999999999999999/6 layers to GPU", "offloaded 1/999999999999999999999 layers to GPU", "offloaded 1 layers to GPU", "offloaded 1/6 layers to GPUish", "offloaded 1/6 layers to CPU"}) {
        CHECK(ExecutionMode::classify(vkMaps,{},invalid) == "unknown");
        CHECK(ExecutionMode::classify(vkMaps,{gpuInfo},invalid) == "gpu-active");
    }
    CHECK(ExecutionMode::classify(vkMaps,{},"offloaded 3/6 layers to GPU\noffloaded 99/6 layers to GPU") == "hybrid:3/6");
    CHECK(ExecutionMode::classify(vkMaps,{},"offloaded 3/6 layers to GPU\noffloaded 6/6 layers to GPU") == "gpu-vulkan:6/6");
    ExecutionMode::StartupEvidence evidence;
    evidence.append("startup: offloa");
    CHECK(evidence.data().isEmpty());
    evidence.append("ded 3/6 layers to GPU");
    CHECK(evidence.data().isEmpty()); // wait for line boundary before interpreting GPU token
    evidence.append("\n");
    evidence.append(QByteArray(16000,'x'));
    evidence.append("offloaded 1/2 layers to GPU\n"); // oversized truncated line must be ignored
    evidence.append("offloaded 99/6 layers to GPU\n");
    CHECK(ExecutionMode::classify(vkMaps,{},evidence.data()) == "hybrid:3/6");
    evidence.append("offloaded 6/6 layers to GPU"); evidence.finish(); // final non-newline line
    CHECK(ExecutionMode::classify(vkMaps,{},evidence.data()) == "gpu-vulkan:6/6");
    evidence.reset();
    CHECK(evidence.data().isEmpty());
    evidence.append("offloaded 0/6 layers to GPU\n");
    CHECK(ExecutionMode::classify(vkMaps,{gpuInfo},evidence.data()) == "cpu");
    // Full layer count, but expert weights stay in system memory (llama.cpp b13547 output).
    const QByteArray sizes = "print_info: file size   = 2.35 MiB (32.00 BPW)\nprint_info: n_embd                = 64\nprint_info: n_vocab               = 312\n";
    const QByteArray full = "load_tensors: offloaded 6/6 layers to GPU\n";
    CHECK(ExecutionMode::classify(vkMaps,{},"W llama_model_loader: tensor overrides to CPU are used with mmap enabled\n" + full) == "hybrid:6/6");
    CHECK(ExecutionMode::classify(vkMaps,{},sizes + full + "load_tensors:          CPU model buffer size =     1.95 MiB\nload_tensors: Vulkan0 model buffer size = 0.40 MiB\n") == "hybrid:6/6");
    CHECK(ExecutionMode::classify(vkMaps,{},sizes + full + "load_tensors:  Vulkan_Host model buffer size =     1.95 MiB\n") == "hybrid:6/6");
    // Token embeddings alone stay in system memory in every full offload.
    CHECK(ExecutionMode::classify(vkMaps,{},sizes + full + "load_tensors:   CPU_Mapped model buffer size =     0.08 MiB\nload_tensors: Vulkan0 model buffer size = 2.27 MiB\n") == "gpu-vulkan:6/6");
    evidence.reset();
    evidence.append(sizes + full + "load_tensors: CPU model buffer size = 1.95 MiB\n");
    CHECK(ExecutionMode::classify(vkMaps,{},evidence.data()) == "hybrid:6/6");
    evidence.reset(); evidence.append(full);
    CHECK(ExecutionMode::classify(vkMaps,{},evidence.data()) == "gpu-vulkan:6/6"); // no stale override
    ExecutionMode::StartupLogGate gate;
    CHECK(gate.pass("load: ok\nsrv: mod").contains("load: ok") && !gate.sealed());
    CHECK(!gate.pass("el loaded\nlast read: SECRET").contains("SECRET") && gate.sealed());
    CHECK(gate.pass("SECRET").isEmpty());
    gate.reset();
    CHECK(gate.pass("next start\n").contains("next start"));



    QTemporaryDir tmp;
    CHECK(tmp.isValid());
    qputenv("HIKMETGAH_LINUX_DATA_DIR", tmp.path().toUtf8());
    // Explicit env path, bundled, managed and finally host/PATH ordering.
    const auto appDir = tmp.filePath("runtime/bin");
    const auto bundled = RuntimePath::bundled(appDir);
    const auto managed = RuntimePath::managed(tmp.filePath("data"));
    CHECK(QDir().mkpath(QFileInfo(bundled).absolutePath()));
    CHECK(QDir().mkpath(QFileInfo(managed).absolutePath()));
    for (const auto &path : {bundled, managed}) {
        QFile f(path); CHECK(f.open(QIODevice::WriteOnly)); CHECK(f.write("test") == 4);
        CHECK(f.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
    }
    CHECK(RuntimePath::select("/explicit/llama-server", appDir, tmp.filePath("data"), tmp.path()) == "/explicit/llama-server");
    CHECK(RuntimePath::select({}, appDir, tmp.filePath("data"), tmp.path()) == bundled);
    CHECK(QFile::remove(bundled));
    CHECK(RuntimePath::select({}, appDir, tmp.filePath("data"), tmp.path()) == managed);
    CHECK(QFile::remove(managed));
    for (const auto &name : {"Ein Beispiel.txt", "Zweite Datei.txt", "Nicht senden.txt"}) {
        QFile f(tmp.filePath(name));
        CHECK(f.open(QIODevice::WriteOnly));
        CHECK(f.write(QByteArray(name)) > 0);
    }
    QTcpServer server;
    CHECK(server.listen(QHostAddress::LocalHost));
    QJsonObject captured;
    int promptTokenCount = 1200, requests = 0, simulateThinking = 0;
    bool simulateLimit = false, explicitDetails = false;
    QJsonObject capturedPromptTokens, capturedAnswerTokens;
    QObject::connect(&server, &QTcpServer::newConnection, &app, [&] {
        auto *socket = server.nextPendingConnection();
        auto data = std::make_shared<QByteArray>();
        socket->setParent(&server);
        QObject::connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        QObject::connect(socket, &QTcpSocket::readyRead, socket, [socket, data, &captured, &promptTokenCount, &requests, &simulateThinking, &simulateLimit, &explicitDetails, &capturedPromptTokens, &capturedAnswerTokens] {
            *data += socket->readAll();
            const auto idx = data->indexOf("\r\n\r\n");
            if (idx < 0) return;
            int len = -1;
            if (data->startsWith("POST ")) {
                for (auto line : data->left(idx).split('\n'))
                    if (line.toLower().startsWith("content-length:")) len = line.mid(15).trimmed().toInt();
                if (len < 0 || data->size() < idx + 4 + len) return;
            }
            if (data->startsWith("GET /v1/models ")) {
                const QByteArray body = R"({"data":[{"id":"Qwen4-fixture"}]})";
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            } else if (data->startsWith("GET /props ") || data->startsWith("POST /apply-template ") || data->startsWith("POST /tokenize ")) {
                QByteArray body;
                if (data->startsWith("GET /props ")) body = R"({"default_generation_settings":{"n_ctx":24576}})";
                else if (data->startsWith("POST /apply-template ")) body = R"({"prompt":"formatted test prompt"})";
                else {
                    const auto request = QJsonDocument::fromJson(data->mid(idx + 4, len)).object();
                    const bool visible = request["content"] == "Hallo";
                    if (visible) capturedAnswerTokens = request; else capturedPromptTokens = request;
                    QJsonArray tokens;
                    for (int i = 0; i < (visible ? 2 : promptTokenCount); ++i) tokens.append(1);
                    body = promptTokenCount < 0 && !visible ? "{}" :
                        QJsonDocument(QJsonObject{{"tokens", tokens}}).toJson(QJsonDocument::Compact);
                }
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body);
                socket->disconnectFromHost();
            } else if (data->startsWith("POST /v1/chat/completions ")) {
                ++requests;
                captured = QJsonDocument::fromJson(data->mid(idx + 4, len)).object();
                if (simulateThinking > 0) {
                    --simulateThinking;
                    const QByteArray body = "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"local test thinking\"}}],\"timings\":{\"predicted_n\":1024,\"predicted_per_second\":50}}\n\n";
                    const QByteArray end = "data: {\"choices\":[{\"finish_reason\":\"length\",\"delta\":{}}]}\n\ndata: [DONE]\n\n";
                    socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/event-stream\r\nContent-Length: " + QByteArray::number(body.size() + end.size()) + "\r\n\r\n" + body);
                    socket->flush();
                    QTimer::singleShot(1000, socket, [socket, end] { socket->write(end); socket->disconnectFromHost(); });
                    return;
                }
                const QByteArray first = "data: {\"choices\":[{\"delta\":{\"content\":\"Hall";
                QByteArray rest = "o\"}}]}\r\n\r\ndata: {\"timings\":{\"predicted_per_second\":12.5,\"predicted_ms\":320}}\n\n";
                if (simulateLimit) rest += "data: {\"choices\":[{\"finish_reason\":\"length\",\"delta\":{}}]}\n\n";
                QJsonObject usage{{"completion_tokens", 3}, {"prompt_tokens", 1200}, {"total_tokens", 1203}};
                if (explicitDetails) usage["completion_tokens_details"] = QJsonObject{{"answer_tokens", 2}, {"reasoning_tokens", 1}};
                rest += "data: " + QJsonDocument(QJsonObject{{"usage", usage}}).toJson(QJsonDocument::Compact) + "\n\ndata: [DONE]\n\n";
                socket->write("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/event-stream\r\nContent-Length: " + QByteArray::number(first.size() + rest.size()) + "\r\n\r\n" + first);
                socket->flush();
                QTimer::singleShot(30, socket, [socket, rest] { socket->write(rest); socket->disconnectFromHost(); });
            }
        });
    });
    QString chatId;
    {
        Desktop desktop;
        desktop.setPort(server.serverPort());
        CHECK(spin([&] { return desktop.ready(); }));
        CHECK(desktop.modelName() == "Qwen4-fixture");
        desktop.setMaxOutput(768);
        desktop.setReasoning("off");
        desktop.attachFiles({QUrl::fromLocalFile(tmp.filePath("Ein Beispiel.txt")),
                             QUrl::fromLocalFile(tmp.filePath("Zweite Datei.txt")),
                             QUrl::fromLocalFile(tmp.filePath("Nicht senden.txt"))});
        CHECK(desktop.importing());
        CHECK(spin([&] { return !desktop.importing(); }));
        CHECK(desktop.attachments().size() == 3);
        desktop.removeAttachment(2);
        desktop.setArea("coding");
        CHECK(desktop.attachments().isEmpty());
        desktop.setArea("chat");
        CHECK(desktop.attachments().size() == 2);
        desktop.setDraft("Kurze Testfrage");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(desktop.turns().size() == 2);
        CHECK(desktop.turns().last().toMap()["content"].toString() == "Hallo");
        CHECK(desktop.metrics().contains("12.5 tok/s"));
        const auto metrics = desktop.tokenMetrics();
        CHECK(metrics["completionTokens"].toInt() == 3 && metrics["promptTokens"].toInt() == 1200);
        CHECK(metrics["contextTokens"].toInt() == 24576 && metrics["totalTokens"].toInt() == 1203);
        CHECK(metrics["visibleTokensEstimate"].toInt() == 2 && metrics["remainingTokensEstimate"].toInt() == 1);
        CHECK(metrics.contains("firstVisibleMs") && metrics["firstVisibleMs"].toInt() >= 0);
        CHECK(!metrics.contains("reasoningTokens") && !metrics.contains("answerTokens"));
        CHECK(capturedPromptTokens["parse_special"].toBool() && !capturedPromptTokens["add_special"].toBool(true));
        CHECK(!capturedAnswerTokens["parse_special"].toBool(true) && !capturedAnswerTokens["add_special"].toBool(true));
        CHECK(desktop.turns().last().toMap()["tokenMetrics"].toMap()["visibleTokensEstimate"].toInt() == 2);
        CHECK(desktop.exportReply(QUrl::fromLocalFile(tmp.filePath("export.md")), "Hallo"));
        QFile exported(tmp.filePath("export.md")); CHECK(exported.open(QIODevice::ReadOnly)); CHECK(exported.readAll() == "Hallo");
        CHECK(captured["max_tokens"].toInt() == 768);
        const auto sent = captured["messages"].toArray().last().toObject()["content"].toString();
        CHECK(sent.contains("[File: Ein Beispiel.txt]") && sent.contains("[File: Zweite Datei.txt]"));
        CHECK(!sent.contains("Nicht senden.txt") && desktop.attachments().isEmpty());
        CHECK(desktop.turns().first().toMap()["attachments"].toList().size() == 2);
        CHECK(desktop.turns().first().toMap()["content"].toString() == "Kurze Testfrage");
        CHECK(captured["reasoning_budget_tokens"].toInt(-1) == 0);
        CHECK(!captured["chat_template_kwargs"].toObject()["enable_thinking"].toBool(true));
        chatId = desktop.activeId();
        desktop.setArea("coding");
        CHECK(desktop.turns().isEmpty() && desktop.chats().isEmpty() && desktop.reasoning() == "auto");
        desktop.setReasoning("medium");
        desktop.setMaxOutput(8192);
        desktop.setDraft("Codefrage");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(desktop.chats().size() == 1 && desktop.activeId() != chatId);
        CHECK(captured["max_tokens"].toInt() == 8192);
        CHECK(captured["reasoning_budget_tokens"].toInt() == 4096 && !captured.contains("reasoning_effort"));
        promptTokenCount = 20000;
        desktop.setDraft("Lange Anfrage");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(captured["max_tokens"].toInt() == 4560 && requests == 3);
        promptTokenCount = 24550;
        desktop.setDraft("Entwurf muss bleiben");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(desktop.status() == "contextTooSmall" && requests == 3);
        CHECK(desktop.draft() == "Entwurf muss bleiben" && desktop.turns().size() == 4);
        desktop.setReasoning("auto");
        desktop.setMaxOutput(0);
        promptTokenCount = -1;
        desktop.setDraft("Automatik bleibt ohne Tokenisierung sicher");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(desktop.status() == "autoCountUnavailable" && requests == 3);
        CHECK(desktop.draft() == "Automatik bleibt ohne Tokenisierung sicher");
        promptTokenCount = 1200;
        simulateThinking = 1;
        desktop.setDraft("Auto-Denkgrenze");
        bool displayedThinking = false;
        QObject::connect(&desktop, &Desktop::changed, &desktop, [&] {
            displayedThinking |= desktop.status() == "thinking";
        });
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(displayedThinking && requests == 4);
        CHECK(captured["max_tokens"].toInt() == 24576-1200-16);
        CHECK(!captured.contains("reasoning_budget_tokens"));
        CHECK(desktop.reasoning() == "auto" && desktop.turns().size() == 6);
        CHECK(desktop.turns().last().toMap()["content"].toString().isEmpty());
        CHECK(desktop.status() == "thinkingNoAnswer");

        desktop.setReasoning("high");
        simulateThinking = 1;
        desktop.setDraft("Nur Denken");
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(requests == 5 && desktop.status() == "thinkingNoAnswer");
        CHECK(desktop.turns().last().toMap()["notice"].toString() == "thinkingNoAnswer");
        CHECK(captured["reasoning_budget_tokens"].toInt() == 8192);
        desktop.setReasoning("off");
        desktop.setDraft("Folgefrage");
        simulateLimit = true; explicitDetails = true;
        desktop.send();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(requests == 6 && desktop.turns().size() == 10);
        CHECK(!QJsonDocument(captured).toJson().contains("Nur Denken"));
        CHECK(desktop.status() == "answerLimit");
        CHECK(desktop.turns().last().toMap()["notice"] == "answerLimit");
        CHECK(desktop.tokenMetrics()["reasoningTokens"].toInt() == 1);
        CHECK(desktop.tokenMetrics()["answerTokens"].toInt() == 2);
        CHECK(!desktop.tokenMetrics().contains("visibleTokensEstimate"));
        simulateLimit = false; explicitDetails = false;

        // A user-triggered regeneration branches and sends exactly one new request, retaining the original.
        desktop.setArea("chat");
        desktop.selectChat(chatId);
        desktop.regenerate();
        CHECK(spin([&] { return !desktop.busy(); }));
        CHECK(desktop.chats().size() == 2 && desktop.activeId() != chatId);
        CHECK(desktop.turns().size() == 2 && desktop.turns().first().toMap()["attachments"].toList().size() == 2);
        CHECK(requests == 7);
        const auto branchId = desktop.activeId();
        desktop.deleteChat(branchId);
        desktop.selectChat(chatId);
        CHECK(desktop.turns().size() == 2);

    }
    Desktop saved;
    CHECK(saved.activeId() == chatId && saved.turns().size() == 2 && saved.reasoning() == "off");
    CHECK(saved.metrics().contains("12.5 tok/s") && saved.tokenMetrics()["visibleTokensEstimate"].toInt() == 2);
    saved.deleteChat(chatId);
    CHECK(saved.chats().isEmpty());
    saved.setArea("coding");
    CHECK(saved.chats().size() == 1 && saved.turns().size() == 10);
    if (app.arguments().size() >= 2) {
        const auto first = tmp.filePath("first.gguf"), second = tmp.filePath("second.gguf");
        for (const auto &name : {first, second}) {
            QFile f(name);
            CHECK(f.open(QIODevice::WriteOnly));
            CHECK(f.write("GGUFfixture") == 11);
        }
        // Never stop the server at the current port if it is not app-owned.
        CHECK(spin([&] { return saved.ready(); }));
        CHECK(!saved.ownsServer());
        saved.useModel(QUrl::fromLocalFile(first));
        CHECK(saved.status() == "externalServerActive" && server.isListening());
        CHECK(saved.modelPath().isEmpty());

        const auto verified = tmp.filePath("embedded.gguf"), rejected = tmp.filePath("reject-embedded.gguf"),
                   incomplete = tmp.filePath("incomplete.gguf");
        for (const auto &name : {verified, rejected, incomplete}) {
            QFile f(name);
            CHECK(f.open(QIODevice::WriteOnly));
            CHECK(f.write(sampleMtp(name != incomplete)) > 0);
        }
        const auto info = LinuxModelInfo::inspect(verified);
        CHECK(info.embeddedMtp && info.totalExperts == 256 && info.activeExperts == 8);
        CHECK(!LinuxModelInfo::inspect(incomplete).embeddedMtp);
        QTcpServer reserve;
        CHECK(reserve.listen(QHostAddress::LocalHost));
        auto port = reserve.serverPort();
        reserve.close();
        qputenv("HIKMETGAH_LLAMA_SERVER", app.arguments().at(1).toUtf8());
        CHECK(!saved.runtimePath().isEmpty() && saved.runtimeConfigError().isEmpty());
        // An invalid explicit engine must be reported, never silently replaced.
        qputenv("HIKMETGAH_LLAMA_SERVER", tmp.filePath("missing/llama-server").toUtf8());
        CHECK(saved.runtimePath().isEmpty() && saved.runtimeConfigError() == tmp.filePath("missing/llama-server"));
        qputenv("HIKMETGAH_LLAMA_SERVER", app.arguments().at(1).toUtf8());
        saved.setPort(port);
        saved.setDraft("Entwurf bleibt");
        saved.useModel(QUrl::fromLocalFile(first));
        CHECK(spin([&] { return saved.ready() && saved.ownsServer(); }));
        CHECK(saved.modelPath() == first && !saved.mtpActive());
        CHECK(saved.executionMode() == "hybrid:3/6");
        const auto logPath = tmp.filePath("llama-server.log");
        auto readLog = [&] { QFile f(logPath); if (!f.open(QIODevice::ReadOnly)) return QByteArray{}; return f.readAll(); };
        CHECK(saved.serverLogAvailable());
        struct stat st{}; CHECK(stat(QFile::encodeName(logPath).constData(), &st) == 0 && (st.st_mode & 0777) == 0600);
        CHECK(readLog().contains("Fixture startup stdout") && readLog().contains("Fixture startup stderr"));
        CHECK(readLog().contains("model loaded") && !readLog().contains("EARLY_CLIENT_SENTINEL"));
        CHECK(!saved.serverErrorDetails().contains("EARLY_CLIENT_SENTINEL"));
        saved.useModel(QUrl::fromLocalFile(second));
        CHECK(saved.modelTransition());
        CHECK(spin([&] { return saved.ready() && saved.ownsServer() && saved.modelPath() == second; }));
        // A stop timeout from the first process must not kill the replacement.
        QElapsedTimer settle; settle.start();
        while (settle.elapsed() < 850) { QCoreApplication::processEvents(); QThread::msleep(5); }
        CHECK(saved.ownsServer() && saved.ready() && saved.draft() == "Entwurf bleibt");
        CHECK(saved.executionMode() == "unknown"); // no stale count after next owned start
        CHECK(!readLog().contains("PRIVATE_CHAT_SENTINEL"));
        CHECK(saved.turns().size() == 10 && server.isListening());
        saved.useModel(QUrl::fromLocalFile(verified));
        CHECK(spin([&] {return saved.ownsServer() && saved.ready() && saved.modelPath() == verified;}));
        CHECK(saved.mtpActive());
        saved.useModel(QUrl::fromLocalFile(rejected));
        CHECK(spin([&] {return saved.ownsServer() && saved.ready() && saved.modelPath() == rejected;}));
        CHECK(!saved.mtpActive());
        saved.stopServer();
        CHECK(spin([&] {return !saved.ownsServer() && !saved.ready();}));
        // Both normal and MTP models must probe options; old/partial engines must not receive unsupported flags.
        for (const auto &mode : {"partial", "none", "failed-help"}) {
            qputenv("HIKMETGAH_FIXTURE_OPTIONS", mode);
            saved.useModel(QUrl::fromLocalFile(first));
            CHECK(spin([&] {return saved.ownsServer() && saved.ready();}));
            CHECK(saved.executionMode() == "unknown"); // like the real engine: no count at default verbosity
            CHECK(readLog().contains("optional start flags omitted") == (QByteArray(mode) == "failed-help"));
            saved.stopServer();
            CHECK(spin([&] {return !saved.ownsServer() && !saved.ready();}));
        }
        qunsetenv("HIKMETGAH_FIXTURE_OPTIONS");
        const auto failed = tmp.filePath("fail-start.gguf");
        {QFile f(failed); CHECK(f.open(QIODevice::WriteOnly)); CHECK(f.write("GGUFfixture") == 11);}
        {QFile f(logPath); CHECK(f.open(QIODevice::Append)); f.write("STALE LOG\n");}
        saved.useModel(QUrl::fromLocalFile(failed));
        CHECK(spin([&] {return !saved.ownsServer() && saved.status()=="serverError";}));
        CHECK(saved.serverLogAvailable() && saved.serverErrorDetails().contains("Fixture failure reason"));
        CHECK(!saved.serverErrorDetails().contains("Diagnostic line 0"));
        CHECK(readLog().contains("Diagnostic line 0") && !readLog().contains("STALE LOG"));
        // A log symlink must not truncate an unrelated file.
        CHECK(QFile::remove(logPath));
        const auto sentinel = tmp.filePath("not-a-log.txt");
        {QFile f(sentinel); CHECK(f.open(QIODevice::WriteOnly)); CHECK(f.write("KEEP") == 4);}
        CHECK(QFile::link(sentinel, logPath));
        saved.useModel(QUrl::fromLocalFile(second));
        CHECK(spin([&] {return !saved.ownsServer() && saved.status()=="serverError";}));
        {QFile f(sentinel);CHECK(f.open(QIODevice::ReadOnly));CHECK(f.readAll()=="KEEP");}
        CHECK(!saved.serverLogAvailable());
    }

    return 0;
}
