#include "videoengine.h"
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QFile>
#include <QFileInfo>
#include <QEventLoop>
#include <QTimer>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QCryptographicHash>
#include <QProcess>
#include <iostream>
#define CHECK(e) do { if(!(e)){std::cerr<<"FAIL line "<<__LINE__<<": " #e<<" status="<<video.status().toStdString()<<'\n';return 1;} }while(false)
int main(int argc,char **argv){
 QCoreApplication app(argc,argv); VideoEngine video;
 if(!video.toolsAvailable()){std::cout<<"SKIP: host FFmpeg tools unavailable\n";return 77;}
 QTemporaryDir tmp;CHECK(tmp.isValid());
 auto run=[](QString tool,QStringList args,QByteArray *output=nullptr){
   QProcess p;p.start(tool,args);if(!p.waitForStarted(3000)||!p.waitForFinished(30000)){p.kill();return false;}
   if(output)*output=p.readAllStandardOutput();
   if(p.exitCode()!=0)std::cerr<<p.readAllStandardError().constData()<<'\n';
   return p.exitCode()==0;
 };
 const auto base=tmp.filePath("base.mp4"),input=tmp.filePath("rotated.mp4"),output=tmp.filePath("clip.mp4");
 CHECK(run("/usr/bin/ffmpeg",{"-v","error","-f","lavfi","-i","testsrc2=size=320x240:rate=25","-f","lavfi","-i","sine=frequency=440:sample_rate=48000","-t","4","-c:v","libx264","-pix_fmt","yuv420p","-c:a","aac","-threads","2",base}));
 CHECK(run("/usr/bin/ffmpeg",{"-v","error","-display_rotation","90","-i",base,"-c","copy",input}) ||
       run("/usr/bin/ffmpeg",{"-v","error","-i",base,"-c","copy","-metadata:s:v:0","rotate=90",input}));
 auto hash=[](const QString &path){QFile f(path);f.open(QIODevice::ReadOnly);return QCryptographicHash::hash(f.readAll(),QCryptographicHash::Sha256);};
 const auto before=hash(input);
 auto wait=[&](){QEventLoop loop;QTimer deadline;deadline.setSingleShot(true);
 QObject::connect(&deadline,&QTimer::timeout,&loop,&QEventLoop::quit);
 auto c=QObject::connect(&video,&VideoEngine::changed,&loop,[&](){if(!video.busy())loop.quit();});
 if(video.busy()){deadline.start(30000);loop.exec();}QObject::disconnect(c);return !video.busy();};
 CHECK(video.select(QUrl::fromLocalFile(input))&&wait()&&video.status()=="ready"&&video.duration()==4000);
 CHECK(!video.exportClip(1000,3000,QUrl::fromLocalFile(input)));
 CHECK(video.exportClip(1000,3000,QUrl::fromLocalFile(output))&&wait()&&video.status()=="saved");
 CHECK(hash(input)==before);
 QByteArray info;CHECK(run("/usr/bin/ffprobe",{"-v","error","-show_entries","format=duration:stream=codec_type,width,height","-of","json",output},&info));
 const auto json=QJsonDocument::fromJson(info).object();
 const double seconds=json["format"].toObject()["duration"].toString().toDouble();
 CHECK(qAbs(seconds-2.0)<0.05);
 bool audio=false,portrait=false;
 for(const auto &item:json["streams"].toArray()){const auto s=item.toObject();if(s["codec_type"].toString()=="audio")audio=true;
   if(s["codec_type"].toString()=="video"&&s["width"].toInt()==240&&s["height"].toInt()==320)portrait=true;}
 CHECK(audio&&portrait);
 const auto gif=tmp.filePath("clip.gif");
 CHECK(video.exportGif(1000,3000,QUrl::fromLocalFile(gif))&&wait()&&video.status()=="saved");
 CHECK(hash(input)==before);
 QByteArray gifInfo;CHECK(run("/usr/bin/ffprobe",{"-v","error","-show_entries","format=duration:stream=codec_type,width,height,nb_frames","-of","json",gif},&gifInfo));
 const auto gifJson=QJsonDocument::fromJson(gifInfo).object();
 const double gifSeconds=gifJson["format"].toObject()["duration"].toString().toDouble();CHECK(qAbs(gifSeconds-2.0)<0.15);
 const auto streams=gifJson["streams"].toArray();CHECK(streams.size()==1);
 const auto gifVideo=streams.first().toObject();CHECK(gifVideo["codec_type"].toString()=="video"&&gifVideo["width"].toInt()==360&&gifVideo["height"].toInt()==480&&gifVideo["nb_frames"].toString().toInt()==20);
 QFile gifFile(gif);CHECK(gifFile.open(QIODevice::ReadOnly)); const auto gifBytes=gifFile.readAll(); CHECK(gifBytes.startsWith("GIF89a")&&gifBytes.contains("NETSCAPE2.0"));
 std::cout<<"PASS GIF: "<<gifSeconds<<" seconds, 360x480, 20 frames, loop extension, no audio, source unchanged\n";
 const auto cancelled=tmp.filePath("cancelled.mp4");
 CHECK(video.exportClip(0,4000,QUrl::fromLocalFile(cancelled)));
 video.cancel();CHECK(wait()&&video.status()=="cancelled"&&!QFileInfo::exists(cancelled)&&hash(input)==before);
 std::cout<<"PASS 1–3s clip: duration="<<seconds<<", 240x320 orientation and audio preserved, original SHA-256 unchanged, cancellation left no output\n";
 return 0;
}
