import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/world/world_pad.dart';
import 'support/editor_document.dart';


void main(){
  testWidgets('first Pixel pen contact after a Watercolor canvas',(t)async{
    final support=Directory.systemTemp.createTempSync('route-tip-');
    final gallery=GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    final hybrid=await t.runAsync(()async{
      await gallery.initialize();
      await SampleLibrary(gallery).remove();
      await gallery.create('PixelStudy',initializeDrawing:(file)=>SketchStore(file).save(Sketch(width:256,height:256)));
      await File('${gallery.root.path}/brushes.json').writeAsString('{"penId":"pixel-line-v1","categories":{"Pixel art":["pixel-line-v1"]}}');
      return HybridProjects(gallery.root).create('WashStudy',adaptive:true);
    });
    Future<void> wait(bool Function() ok,String step)async{
      for(int i=0;i<1200;i++){
        await t.pump(const Duration(milliseconds:20));
        if(ok())return;
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:5)));
      }
      fail(step);
    }
    await t.pumpWidget(MaterialApp(home:GalleryPage(supportDirectory:support,editor:(p)=>DrawingPage(sketchFile:p.sketchFile,brushDirectory:gallery.root))));
    final card=find.byKey(ValueKey('gallery-hybrid:${hybrid!.id}'));
    final pixel=find.text('PixelStudy');
    final pad=find.byType(WorldPad);
    for(int run=0;run<2;run++){
      await wait(()=>card.evaluate().isNotEmpty,'gallery');
      await wait(()=>find.byType(LinearProgressIndicator).evaluate().isEmpty,'settle'); await t.pump(const Duration(milliseconds:450));
      await t.tap(card);
      await wait(()=>find.byKey(const ValueKey('hybrid-ready')).evaluate().isNotEmpty,'hybrid');
      await wait(()=>find.byType(LinearProgressIndicator).evaluate().isEmpty,'settle'); await t.pump(const Duration(milliseconds:450));
      await wait(()=>ModalRoute.of(t.element(pad))?.animation?.isCompleted==true && !t.state<WorldPadState>(pad).refreshing,'camera');
      if(run==0){await t.tap(find.byKey(const ValueKey('hybrid-wash')));await wait(()=>find.byType(LinearProgressIndicator).evaluate().isEmpty,'settle'); await t.pump(const Duration(milliseconds:450));}
      expect(t.widget<WorldPad>(pad).wash,isTrue);
      final book=t.widget<WorldPad>(pad).book;
      final length=book.length;
      final pen=await t.startGesture(t.getCenter(pad)-const Offset(60,0),kind:PointerDeviceKind.stylus);
      await pen.moveBy(const Offset(60,0));
      await pen.moveBy(const Offset(60,0));
      await pen.up();
      await wait(()=>book.length>length && !t.state<WorldPadState>(pad).pending && !t.widget<WorldPad>(pad).book.busy,'ink');
      await t.binding.handlePopRoute();
      await wait(()=>pad.evaluate().isEmpty && pixel.evaluate().isNotEmpty,'return');
      await wait(()=>find.byType(LinearProgressIndicator).evaluate().isEmpty,'settle'); await t.pump(const Duration(milliseconds:450));
      await t.tap(pixel);
      final surface=find.byKey(const ValueKey('drawing-surface'));
      await wait(()=>surface.evaluate().isNotEmpty,'pixel');
      final d=editorDocument(t);
      final dynamic editor=t.state(find.byType(DrawingPage));
      print('SWITCH ready ${d.activeBrush?.id} ${d.nib} ${d.size} ${d.tipOpacity}');
      await t.pump(const Duration(milliseconds:500));
      final center=t.getCenter(surface);
      Future<List<int>> contact()async{
        await t.dragFrom(center-const Offset(40,0),const Offset(80,0),kind:PointerDeviceKind.stylus);
        await wait(()=>d.undoCount>0,'contact');
        final pixels=[for(int y=0;y<256;y++) for(int x=0;x<256;x++) d.read(x,y)];
        print('SWITCH drawn ${d.activeBrush?.id} size=${d.size} ink=${pixels.where((v)=>v!=0).length}');
        d.undo();
        await t.pump();
        return pixels;
      }
      final first=await contact();
      await wait(()=>editor.brushPrefs!=null,'shelf');
      expect(d.activeBrush?.id,'pixel-line-v1');
      final next=await contact();
      if(run==0){
        final group=find.byKey(const ValueKey('tip-button-category:Pixel art'));
        await t.scrollUntilVisible(group,120,scrollable:find.descendant(of:find.byKey(const ValueKey('brush-shortcuts')),matching:find.byType(Scrollable)));
        await t.pumpAndSettle();
        await t.tap(group);
        await t.pumpAndSettle();
        final line=find.byKey(const ValueKey('group-tip-pixel-line-v1'));
        if(line.evaluate().isEmpty){await t.tap(group);await t.pumpAndSettle();}
        await t.tap(line);
        await t.pumpAndSettle();
        if(line.evaluate().isNotEmpty){await t.tap(group);await t.pumpAndSettle();}
        final reselected=await contact();
        expect(List.generate(first.length,(i)=>first[i]!=reselected[i]?1:0).reduce((a,b)=>a+b),0);
      }
      expect(first.where((p)=>p!=0),isNotEmpty);
      expect(List.generate(first.length,(i)=>first[i]!=next[i]?1:0).reduce((a,b)=>a+b),0);
      await t.binding.handlePopRoute();
      await wait(()=>surface.evaluate().isEmpty,'back');
    }
    await t.pumpWidget(const SizedBox());
    await t.runAsync(()=>support.delete(recursive:true));
  });
}