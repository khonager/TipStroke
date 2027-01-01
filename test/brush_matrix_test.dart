import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/layer_blend.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/viewport_ink.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'world_adaptive_test.dart' as grid;
import 'world_export_test.dart' as pixel;
import 'world_storage_test.dart' as fixture;

Future<List<LibraryBrush>> imported(String name) async =>
 (await convertProcreate(name,File('test/fixtures/procreate/$name').readAsBytesSync())).pack.brushes;

Future<Uint32List> read(WorldBook book) async {
 final w=AdaptiveWindow.fit(grid.crop,1,48);
 final a=(await book.prepareWash(w,()=>false))!.base;
 final out=Uint32List(65536);
 for(var i=0;i<out.length;i++){
  final p=w.grid.project(Offset((i%256).toDouble(),(i~/256).toDouble()));
  out[i]=a[p.dy~/128*w.grid.columns+p.dx~/128]?[(p.dy.toInt()%128)*128+p.dx.toInt()%128]??0;
 }
 return out;
}

Future<void> capture(List<Uint32List> rows,String key) async {
 if(!Platform.environment.containsKey('COMPARE_OUT'))return;
 final bytes=Uint8List(256*256*4*rows.length);
 for(final (j,row) in rows.indexed){
  for(final (i,p) in row.indexed){
   final k=((i~/256*rows.length+j)*256+i%256)*4;
   for(var c=0;c<3;c++)bytes[k+c]=(((p>>(16-8*c))&255)*(p>>24)/255).round();
   bytes[k+3]=p>>24;
  }
 }
 final done=Completer<Image>();
 decodeImageFromPixels(bytes,256*rows.length,256,PixelFormat.rgba8888,done.complete);
 final im=await done.future;
 final png=(await im.toByteData(format:ImageByteFormat.png))!.buffer.asUint8List();
 im.dispose();
 await File('${Platform.environment['COMPARE_OUT']}/$key.png').writeAsBytes(png);
}

void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 test('matched Pixel and live Adaptive stroke matrix',()async{
 final prefs=await BrushPreferences.load(await fixture.temp());
 final tips=[...prefs.brushes,...await imported('DepthModes.brushset'),...await imported('Weave.brush')];
 final add=LibraryBrush.fromPackage(tips.firstWhere((b)=>b.name=='Moving').package())..stampBlend=LayerBlendMode.add;
 expect(adaptiveStampIssue(add),'Special blending');
 for(final b in tips){if(adaptiveStampIssue(b)!=null)print('BLOCK ${b.name} ${adaptiveStampIssue(b)}');}
 for(final name in ['Moving','Dry Rake','Watercolor Wash','Flat Bristle']){
 final tip=tips.firstWhere((b)=>b.name==name);
 expect(adaptiveStampIssue(tip),isNull);
 for(final (width,alpha) in [(16.0,1.0),(64.0,.55)]){
 final brush=LibraryBrush.fromPackage(tip.package())..opacity=alpha;
 final s=WorldStroke(brush:brush,samples:pixel.strokes.last.samples,seed:132,color:0xffbe271c,width:width);
 final under=pixel.strokes.first;
 final watch=Stopwatch()..start();
 final ref=pixel.native(1,commands:[under,s]);
 final pixelUs=watch.elapsedMicroseconds;
 final truth=Uint32List.fromList(List.generate(65536,(i)=>ref.layerPixel(0,i%256,i~/256)));
 final rows=[truth];
 for(final density in [1.0,.99,.5]){
 final folder=await fixture.temp();
 var book=await WorldBook.open(folder,adaptive:true);
 try{
 await book.wash(under,window:AdaptiveWindow.fit(grid.crop,1,48));
 final base=await read(book);
 final w=AdaptiveWindow.fit(grid.crop,density,width);
 watch.reset();
 final h=(await book.prepareWash(w,()=>false))!;
 final pts=s.samples.map(w.sample).toList();
 final live=ViewportInk.world(grid:w.grid,brush:s.brush,diameter:width/w.pitch,color:s.color,seed:s.seed,pigment:h.base,samples:pts,repaint:(){});
 try{
 Future<void> wait(bool Function() ready)async{
 final clock=Stopwatch()..start();
 while(!ready()){
 if(live.closed||clock.elapsed.inSeconds>8)fail('worker failed $name');
 await Future<void>.delayed(const Duration(milliseconds:1));
 }
 }
 await wait(()=>live.updates>0&&live.caughtUp(pts.length));
 final first=watch.elapsedMicroseconds;
 if(name=='Moving'&&width==16&&density==1){
 final raster=ViewportRaster(w.grid,s.brush,width,s.color,s.seed,null,pigment:h.base);
 raster.advance(pts,false,()=>false);
 final bytes=raster.dirty();
 print('RAW ${w.grid.origin} ${live.completedDabs} ${bytes.map((k,v)=>MapEntry(k,v.where((x)=>x!=0).length))}');
 final r=PictureRecorder();final cc=Canvas(r); live.paintWorld(cc);
 final picture=r.endRecording();final full=await picture.toImage(w.grid.width,w.grid.height);
 final bb=(await full.toByteData())!.buffer.asUint8List();
 print('FULL ${bb.where((x)=>x>0).length} ${bb.indexWhere((x)=>x>0)} ${bb.length}');
 full.dispose();picture.dispose();
 }
 final rec=PictureRecorder();
 final c=Canvas(rec);
 c.drawColor(const Color(0xffffffff),BlendMode.src);
 final baseBytes=Uint8List(256*256*4);
 for(final (i,p) in base.indexed){
 for(var j=0;j<3;j++)baseBytes[4*i+j]=(((p>>([16,8,0][j]))&255)*(p>>24)/255).round();
 baseBytes[4*i+3]=p>>24;
 }
 final ready=Completer<Image>();
 decodeImageFromPixels(baseBytes,256,256,PixelFormat.rgba8888,ready.complete);
 final prior=await ready.future;
 c.drawImage(prior,Offset.zero,Paint());
 c..scale(w.pitch)..translate(-w.grid.origin.dx,-w.grid.origin.dy);
 print('TRANS ${c.getTransform()}'); final painted=live.paintWorld(c);expect(painted,true);
 final pic=rec.endRecording();
 final im=await pic.toImage(256,256);
 final rgba=(await im.toByteData())!.buffer.asUint8List();
 im.dispose();pic.dispose();prior.dispose();
 watch.reset();
 live.advanceWorld(lifted:true);
 await wait(()=>live.hasPigment);
 h.finish(live.pigmentFor(w.grid));
 await book.wash(s,window:w,handoff:h);
 final lift=watch.elapsedMicroseconds;
 final out=await read(book);
 rows.add(out);
 int diff=0,liveDiff=0,err=0,changed=0;
 for(var i=0;i<65536;i++){
 if(out[i]!=truth[i])diff++;
 if(out[i]!=base[i])changed++;
 var bad=false;
 for(var j=0;j<4;j++){
 final shift=[16,8,0,24][j];
 int channel(int p)=>j==3?p>>24:(((p>>shift)&255)*(p>>24)/255).round();
 final actual=channel(out[i]);
 err+=(actual-channel(truth[i])).abs();
 if(j<3 && (actual+255-(out[i]>>24)-rgba[i*4+j]).abs()>1)bad=true;
 }
 if(bad){
 if(liveDiff==0)print('PROBE $i ${base[i].toRadixString(16)} ${out[i].toRadixString(16)} ${rgba.sublist(i*4,i*4+4)}');
 liveDiff++;
 }
 }
 print('RED ${[for(int i=0;i<65536;i++)if(rgba[i*4]>rgba[i*4+2])i].length}');
 print('PAIR $name $width $alpha pitch=${w.pitch} changed=$changed diff=$diff live=$liveDiff mae=${err/262144} pixelBothUs=$pixelUs readyUs=$first liftUs=$lift rss=${ProcessInfo.currentRss}');
 expect(changed,greaterThan(0));
 if(density==1)expect(diff,0);
 if(density==1 && !Platform.environment.containsKey('BASELINE'))expect(liveDiff,0);
 final png=await grid.export(book,grid.crop,1);
 await book.undo();expect(await read(book),base);
 await book.redo();await book.close();
 book=await WorldBook.open(folder,adaptive:true);
 expect(await read(book),out);
 expect(await grid.export(book,grid.crop,1),png);
 }finally{live.dispose();}
 }finally{await book.close();}
 }
 await capture(rows,'${name.replaceAll(' ','-')}-$width');
 }
 }
 },timeout:const Timeout(Duration(minutes:3)));
}
