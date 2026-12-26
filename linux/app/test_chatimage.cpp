#include "chatimage.h"
#include "desktop.h"
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QImageReader>
#include <QTimer>
#include <QEventLoop>
#include <QJsonArray>
#include <QTextStream>
#include <QFileInfo>
#include <cstdlib>

#define CHECK(x) if(!(x)){QTextStream(stderr)<<"Failure line "<<__LINE__<<Qt::endl;return 1;}
int main(int argc,char **argv){
    QGuiApplication app(argc,argv);QTemporaryDir tmp;CHECK(tmp.isValid());
    qputenv("HIKMETGAH_LINUX_DATA_DIR",tmp.path().toUtf8());
    const auto root=tmp.filePath("ComfyUI");const auto engine=QDir(root).filePath("engine");
    CHECK(QDir().mkpath(QDir(root).filePath("venv/bin")));
    for(const auto &pair:QList<QPair<QString,qint64>>{
        {"diffusion_models/flux-2-klein-4b-Q4_0.gguf",2460378560LL},
        {"text_encoders/Qwen3-4B-Q4_K_M.gguf",2497281312LL},
        {"vae/flux2-vae.safetensors",336211292LL}}){
        auto path=QDir(engine).filePath("models/"+pair.first);CHECK(QDir().mkpath(QFileInfo(path).absolutePath()));
        QFile file(path);CHECK(file.open(QIODevice::WriteOnly));CHECK(file.resize(pair.second));
    }
    const auto python=QDir(root).filePath("venv/bin/python");
    CHECK(QFile::link("/usr/bin/python3",python));
    QFile fixture(QDir(engine).filePath("main.py"));CHECK(fixture.open(QIODevice::WriteOnly));
    fixture.write(R"PY(
import sys,json,struct,zlib,pathlib
from http.server import BaseHTTPRequestHandler,HTTPServer
port=int(sys.argv[sys.argv.index('--port')+1])
out=pathlib.Path(sys.argv[sys.argv.index('--output-directory')+1])
inp=pathlib.Path(sys.argv[sys.argv.index('--input-directory')+1])
assert '--offline' in sys.argv and '--disable-all-custom-nodes' in sys.argv
uid='5b71b819-7370-4bbb-ac99-d9418f069790'
def png():
 def c(t,v):return struct.pack('>I',len(v))+t+v+struct.pack('>I',zlib.crc32(t+v))
 return b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',8,8,8,2,0,0,0))+c(b'IDAT',zlib.compress((b'\0'+bytes([7,100,120])*8)*8))+c(b'IEND',b'')
class H(BaseHTTPRequestHandler):
 def send(self,j):
  d=json.dumps(j).encode();self.send_response(200);self.send_header('Content-Length',str(len(d)));self.end_headers();self.wfile.write(d)
 def do_GET(self):
  if self.path=='/api/system_stats':self.send({'system':{}})
  elif self.path=='/api/history/'+uid:self.send({uid:{'status':{'completed':True},'outputs':{'13':{'images':[{'filename':'fixture.png','subfolder':'','type':'output'}]}}}})
  else:self.send({})
 def do_POST(self):
  j=json.loads(self.rfile.read(int(self.headers['Content-Length'])))['prompt']
  assert j['24']['inputs']['conditioning']==['18',0] and j['25']['inputs']['conditioning']==['19',0]
  assert j['14']['inputs']['image']=='ref0.png' and j['21']['inputs']['image']=='ref1.png'
  assert (inp/'ref0.png').exists() and (inp/'ref1.png').exists()
  (out/'fixture.png').write_bytes(png());self.send({'prompt_id':uid})
HTTPServer(('127.0.0.1',port),H).serve_forever()
)PY");
    fixture.close();
    QImage a(8,16,QImage::Format_RGB32);a.fill(Qt::red);QImage b(16,8,QImage::Format_RGB32);b.fill(Qt::blue);
    CHECK(a.save(tmp.filePath("refA.png")));CHECK(b.save(tmp.filePath("refB.png")));
    ChatImage images;Desktop studio;CHECK(images.available());
    CHECK(images.shouldGenerate("Erstelle ein Bild eines Balls","automatic"));CHECK(!images.shouldGenerate("Erkläre mir ein Bildformat","automatic"));
    CHECK(images.addReference(QUrl::fromLocalFile(tmp.filePath("refA.png"))));
    CHECK(images.addReference(QUrl::fromLocalFile(tmp.filePath("refB.png"))));
    CHECK(!images.addReference(QUrl::fromLocalFile(tmp.filePath("refB.png"))));
    auto graph=ChatImage::graph("combine",{"one.png","two.png"},42);
    CHECK(graph["10"].toObject()["inputs"].toObject()["positive"].toArray().at(0).toString()=="24");
    QEventLoop loop;QTimer::singleShot(15000,&loop,&QEventLoop::quit);
    QString id;QObject::connect(&images,&ChatImage::completed,&studio,&Desktop::appendImageResult);
    QObject::connect(&images,&ChatImage::completed,&loop,[&](QString,QString result,int w,int h,double){if(w==8&&h==8)id=result;loop.quit();});
    CHECK(images.start("Combine these images","multi"));loop.exec();
    CHECK(!id.isEmpty());CHECK(images.imageUrl(id).isLocalFile());CHECK(studio.turns().size()==2);
    CHECK(studio.turns().last().toMap()["imageId"].toString()==id);
    auto dest=QUrl::fromLocalFile(tmp.filePath("export.png"));CHECK(images.save(id,dest));CHECK(!images.save(id,dest));
    CHECK(images.copy(id));CHECK(images.useResult(id));CHECK(images.references().size()==1);
    Desktop reloaded;CHECK(reloaded.turns().last().toMap()["imageId"].toString()==id);
    CHECK(QImage(tmp.filePath("refA.png"))==a && QImage(tmp.filePath("refB.png"))==b);
    QTextStream(stdout)<<"PASS local two-reference workflow, fixed graph, persisted inline image, copy/save, original preservation"<<Qt::endl;
}
