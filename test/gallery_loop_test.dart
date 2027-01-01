import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_loop.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late GalleryStore gallery;
  setUp(()async{
    support=await Directory.systemTemp.createTemp('loop-');
    gallery=GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    await gallery.initialize();
  });
  tearDown(()async{
    GalleryLoop.clear();
    await support.delete(recursive:true);
  });
  Future<GalleryProject> create(int count,{bool blank=false})=>gallery.create('Loop',initializeDrawing:(file)async{
    final doc=Sketch(width:192,height:128);
    for(int i=0;i<count;i++){
      if(i>0)doc.addFrame();
      if(!blank){
        doc..color=i.isEven?0xffea183b:0xff1869ea..size=34..start(Offset(i.isEven?43:149,64),1,0,0)..finish();
      }
      doc.setFrameMediaTiming(i,durationUs:i.isEven?180000:360000);
    }
    doc..addFrame()..setExposure(60);
    await SketchStore(file).save(doc);
    await saveGalleryThumbnail(doc,file);
  });

  test('unequal durations exclude blank final hold, bounded on 120 drawings',()async{
    for(final n in [0,2,120]){
      final item=await create(n==0?3:n,blank:n==0);
      final file=item.sketchFile;
      final before=await file.readAsBytes();
      final times=<int>[];
      await SketchStore(file).gallerySamples(active:()=>true,emit:(frame,us)async{times.add(us);});
      if(n==0)expect(times,isEmpty);
      if(n==2)expect(times,[180000,360000]);
      if(n==120)expect(times.length,12);
      expect(await file.readAsBytes(),before);
    }
  });
  testWidgets('gallery plays painted frames, uses cache and freezes for reduced motion',(t)async{
    final project=(await t.runAsync(()=>create(2)))!;
    final frames=find.descendant(of:find.byType(GalleryLoop),matching:find.byType(RawImage));
    final start=GalleryLoop.renders;
    final peak=ProcessInfo.currentRss;
    final timer=Stopwatch()..start();
    Future<void> pump()async{
      await t.pump(const Duration(milliseconds:110));
      await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:15)));
    }
    Future<void> launch(bool reduced)async{
      await t.pumpWidget(MaterialApp(home:MediaQuery(data:MediaQueryData(size:const Size(800,600),disableAnimations:reduced),
        child:GalleryPage(supportDirectory:support,editor:(_)=>const SizedBox()))));
      for(int i=0;i<200&&(frames.evaluate().isEmpty||GalleryLoop.cacheBytes==0);i++){await pump();}
      expect(find.byType(GalleryLoop),findsOneWidget);
      expect(frames,findsOneWidget);
      expect(GalleryLoop.renders-start,2);
    }
    await launch(false);
    final indices=<int>{};
    for(int i=0;i<42;i++){
      final image=t.widget<RawImage>(frames).image!;
      expect(image.width,128);
      final rgba=(await t.runAsync(()=>image.toByteData(format:ui.ImageByteFormat.rawRgba)))!;
      indices.add(rgba.getUint8((42*128+29)*4+1));
      await pump();
    }
    expect(indices.length,2);
    print('LOOP rendered=${GalleryLoop.renders-start} cached=${GalleryLoop.cacheBytes} elapsed=${timer.elapsedMilliseconds} rssDelta=${ProcessInfo.currentRss-peak}');
    await t.pumpWidget(const SizedBox());
    await launch(true);
    final still=t.widget<RawImage>(frames).image;
    for(int i=0;i<10;i++){await pump();}
    expect(t.widget<RawImage>(frames).image,still);
    expect(await t.runAsync(()=>project.sketchFile.exists()),isTrue);
    await t.pumpWidget(const SizedBox());
  });
}
