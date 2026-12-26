#include "wanengine.h"
#include "picturebundle.h"
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QTimer>
#include <QEventLoop>
#include <QPainter>
#include <iostream>
#define CHECK(e) do{if(!(e)){std::cerr<<"FAIL line "<<__LINE__<<": " #e<<" status="<<wan.status().toStdString()<<'\n'<<wan.diagnostic().toStdString()<<'\n';return 1;}}while(false)
int main(int argc,char **argv){
 QGuiApplication app(argc,argv);WanEngine wan;QTemporaryDir tmp;CHECK(tmp.isValid());
 qputenv("HIKMETGAH_LINUX_DATA_DIR",tmp.path().toUtf8());
 PictureBundle bundle("wan");CHECK(bundle.total()==8180926784.0&&!bundle.installed());
 QImage reference(128,64,QImage::Format_RGB32);reference.fill(QColor("#deebfa"));
 {QPainter p(&reference);p.fillRect(0,40,128,24,QColor("#648e5c"));p.setBrush(QColor("#e79a32"));p.drawEllipse(20,20,20,20);}
 const auto ref=tmp.filePath("reference.png");CHECK(reference.save(ref));
 CHECK(!bundle.importPart("model",QUrl::fromLocalFile(ref))&&!bundle.installed());
 CHECK(wan.selectReference(QUrl::fromLocalFile(ref))&&!wan.reference().isEmpty());
 wan.clearReference();CHECK(wan.reference().isEmpty());
 CHECK(!wan.selectReference(QUrl::fromLocalFile(tmp.filePath("missing.png"))));
 if(app.arguments().size()<3){std::cout<<"PASS manifest exact total, invalid import/reference, reference snapshot, clear\n";return 0;}
 const QDir weights(app.arguments()[1]),out(app.arguments()[2]);
 auto wait=[&](){QEventLoop loop;QTimer timer;timer.setSingleShot(true);
 QObject::connect(&timer,&QTimer::timeout,&loop,&QEventLoop::quit);
 auto c=QObject::connect(&wan,&WanEngine::changed,&loop,[&](){if(!wan.running())loop.quit();});
 if(wan.running()){timer.start(20*60*1000);loop.exec();}QObject::disconnect(c);return !wan.running();};
 QObject::connect(&wan,&WanEngine::changed,&app,[&](){static QString previous;const auto state=wan.status();
 if(state!=previous){std::cout<<state.toStdString()<<" "<<wan.seconds()<<"s"<<std::endl;previous=state;}});
 CHECK(wan.checkDevice()&&wait()&&wan.status()=="ready"&&!wan.device().isEmpty());
 wan.selectWeight("model",QUrl::fromLocalFile(weights.filePath("Wan2.2-TI2V-5B-Q4_K_S.gguf")));
 wan.selectWeight("encoder",QUrl::fromLocalFile(weights.filePath("umt5-xxl-encoder-Q4_K_M.gguf")));
 wan.selectWeight("vae",QUrl::fromLocalFile(weights.filePath("wan2.2_vae.safetensors")));
 CHECK(wan.generate("Cancellation test only.",0));wan.cancel();CHECK(wait()&&wan.status()=="cancelled"&&wan.result().isEmpty());
 CHECK(wan.generate("A simple orange ball resting on green grass, sunny calm day.",0)&&wait()&&wan.status()=="done");
 CHECK(QFile::copy(wan.result().toLocalFile(),out.filePath("t2v.mp4")));
 std::cout<<"PASS T2V seconds "<<wan.seconds()<<" device "<<wan.device().toStdString()<<std::endl;
 CHECK(wan.selectReference(QUrl::fromLocalFile(ref)));
 CHECK(wan.generate("An orange ball rolls slowly on green grass.",0)&&wait()&&wan.status()=="done");
 CHECK(QFile::copy(wan.result().toLocalFile(),out.filePath("i2v.mp4")));
 std::cout<<"PASS I2V seconds "<<wan.seconds()<<" device "<<wan.device().toStdString()<<std::endl;
 return 0;
}
