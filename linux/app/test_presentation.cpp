#include "presentation.h"
#include <QGuiApplication>
#include <QFileInfo>
#include <iostream>
#define CHECK(v) do { if (!(v)) { std::cerr << "Presentation test failed line " << __LINE__ << ": " #v << "\n"; return 1; } } while (false)
int main(int argc,char **argv) {
    QGuiApplication app(argc,argv);
    Presentation p;
    auto b=p.blocks("Hello **World**\n```html\n<html><p>Text</p></html>\n```\nDone");
    CHECK(b.size()==3);
    CHECK(b[1].toMap()["code"].toBool());
    CHECK(b[1].toMap()["language"].toString()=="html");
    CHECK(p.blocks("<svg width='100' height='80'></svg>")[0].toMap()["code"].toBool());
    CHECK(p.markdown("<img src='http://invalid.test/a'>").contains("&lt;img"));
    CHECK(!p.markdown("<img src='http://invalid.test/a'>").contains("<img"));
    CHECK(p.markdown("**Bold**").contains("<b>Bold</b>"));
    const auto html=p.preview("<html><p>Hello</p><script>throw 'not executed'</script><img src='http://invalid.test/no'></html>","html");
    CHECK(html.isLocalFile() && QFileInfo(html.toLocalFile()).isFile());
    CHECK(p.preview("<svg xmlns='http://www.w3.org/2000/svg' width='100' height='80'><rect width='100' height='80' fill='red'/></svg>","svg").isLocalFile());
    CHECK(p.preview("<svg width='100' height='80'><image href='file:///not-allowed'/></svg>","svg").isEmpty());
    CHECK(p.preview("<svg width='100' height='80'><script>bad</script></svg>","svg").isEmpty());
    const auto none=Acceleration::parseDevices("Available devices:\n  (none)\n");
    CHECK(none["state"]=="enumerated" && !none["listed"].toBool());
    const auto gpu=Acceleration::parseDevices("prelude\nAvailable devices:\n  Vulkan0: Intel Graphics\n");
    CHECK(gpu["gpu"].toBool() && !gpu["npu"].toBool());
    const auto npu=Acceleration::parseDevices("Available devices:\n  OpenVINO0: Intel NPU\n");
    CHECK(npu["npu"].toBool() && !npu["gpu"].toBool());
    CHECK(Acceleration::parseDevices("NPU available in random log")["state"]=="unknown");
    QVariantMap repo{{"repo","bartowski/Llama-3.2-1B-Instruct-GGUF"},{"file",true},{"name","Llama-3.2-1B-Instruct-Q4_K_M.gguf"}};
    CHECK(Acceleration::upstreamEvidence(repo)=="validated");
    repo["name"]="Llama-3.2-1B-Instruct-Q8_0.gguf";
    CHECK(Acceleration::upstreamEvidence(repo)=="unknown");
    repo["repo"]="example/unknown-model"; repo["name"]="Q4_K_M.gguf";
    CHECK(Acceleration::upstreamEvidence(repo)=="unknown");
    QTemporaryDir layout;
    CHECK(layout.isValid());
    CHECK(QDir().mkpath(layout.filePath("usr/bin")));
    const auto appdir=layout.filePath("usr/bin");
    const auto engine=RuntimePath::bundled(appdir);
    CHECK(QDir().mkpath(QFileInfo(engine).absolutePath()));
    QFile file(engine); CHECK(file.open(QIODevice::WriteOnly)); file.write("#!/bin/sh\nexit 0\n"); file.close();
    CHECK(file.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
    CHECK(RuntimePath::select({},appdir)==engine);
    CHECK(RuntimePath::select("/explicit/engine",appdir)=="/explicit/engine");
    CHECK(QFile::remove(engine));
    const auto home=layout.filePath("home"), data=layout.filePath("data"), local=QDir(home).filePath(".local/bin/llama-server");
    CHECK(QDir().mkpath(QFileInfo(local).absolutePath()));
    QFile userEngine(local);CHECK(userEngine.open(QIODevice::WriteOnly));userEngine.write("#!/bin/sh\nexit 0\n");userEngine.close();
    CHECK(userEngine.setPermissions(QFileDevice::ReadOwner|QFileDevice::WriteOwner|QFileDevice::ExeOwner));
    CHECK(RuntimePath::select({},appdir,data,home)==local);
    const auto managed=RuntimePath::managed(data);CHECK(QDir().mkpath(QFileInfo(managed).absolutePath()));CHECK(QFile::copy(local,managed));
    CHECK(RuntimePath::select({},appdir,data,home)==managed);
    CHECK(QFile::remove(managed));CHECK(RuntimePath::select({},appdir,data,home)==local);

    return 0;
}
