import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'gallery_resample.dart';
import 'sketch_store.dart';

typedef _Frame = ({ui.Image image, int end, int turns});

/// At most twelve 128-square images per item. Never write into project files.
class GalleryLoop extends StatefulWidget {
  const GalleryLoop({super.key,required this.file,required this.revision,
    required this.child,this.fit=BoxFit.cover});
  final File file;
  final String revision;
  final Widget child;
  final BoxFit fit;

  static int get cacheBytes => _Pool.instance.cache.values.fold<int>(0,(n,list)=>
    n+list.fold<int>(0,(v,f)=>v+f.image.width*f.image.height*4));
  static int get renders => _Pool.instance.renders;
  static void clear() => _Pool.instance.clear();
  @override
  State<GalleryLoop> createState()=>_LoopState();
}

class _Pool with WidgetsBindingObserver {
  static final instance=_Pool();
  final cache=LinkedHashMap<String,List<_Frame>>();
  final cards=<_LoopState>{};
  final clock=Stopwatch()..start();
  Timer? timer;
  bool running=false;
  int renders=0;
  int cooldown=0;
  int generation=0;
  void add(_LoopState card){
    if(cards.isEmpty){
      WidgetsBinding.instance.addObserver(this);
      SchedulerBinding.instance.addTimingsCallback(timings);
    }
    cards.add(card);
    wake();
  }
  void remove(_LoopState card){
    cards.remove(card);
    if(cards.isEmpty){
      timer?.cancel();
      timer=null;
      WidgetsBinding.instance.removeObserver(this);
      SchedulerBinding.instance.removeTimingsCallback(timings);
    }
  }
  void timings(List<ui.FrameTiming> frames){
    if(frames.any((f)=>f.buildDuration.inMilliseconds>30 || f.rasterDuration.inMilliseconds>30)) cooldown=5;
  }
  void wake(){
    if(timer!=null || cards.isEmpty || !foreground) return;
    timer=Timer.periodic(const Duration(milliseconds:100),tick);
  }
  bool get foreground => WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(foreground){wake();} else {timer?.cancel();timer=null;}
  }
  @override
  void didHaveMemoryPressure(){clear();cooldown=20;}
  void clear(){
    generation++;
    for(final entry in cache.values){for(final f in entry){f.image.dispose();}}
    cache.clear();
    for(final c in cards){c.reset();}
  }
  void tick(Timer t){
    if(cooldown>0){cooldown--;return;}
    var needed=false;
    int slots=0;
    final now=clock.elapsedMicroseconds;
    for(final c in cards){
      if(!c.visible || slots++>=8) {
        if(c.image!=null)c.reset();
        continue;
      }
      final frames=cache.remove(c.id);
      if(frames!=null){
        cache[c.id]=frames;
        if(frames.isEmpty) continue;
        if(!c.still && frames.length>1) needed=true;
        final phase=c.still?0:now%frames.last.end;
        c.show(frames.firstWhere((f)=>phase<f.end));
      } else {
        needed=true;
        if(!running) generate(c);
      }
    }
    if(!needed && !running){timer?.cancel();timer=null;}
  }
  Future<void> generate(_LoopState card) async {
    running=true;
    final id=card.id;
    final token=generation;
    bool active()=>card.mounted && card.id==id && foreground && card.visible && generation==token;
    final frames=<_Frame>[];
    try{
      await SketchStore(card.widget.file).gallerySamples(active:active,emit:(doc,us) async{
        final scale=math.min(1.0,128/math.max(doc.width,doc.height));
        final w=math.max(1,(doc.width*scale).round()),h=math.max(1,(doc.height*scale).round());
        final rgba=await resampleGallery(doc.snapshotForDisk(currentFrameOnly:true),w,h,null);
        if(!active())return;
        final image=await decodePreviewPixels(rgba,w,h);
        frames.add((image:image,end:(frames.isEmpty?0:frames.last.end)+us,turns:doc.galleryRotationQuarterTurns));
        renders++;
        if(frames.length==1 && active())card.show(frames.first);
        do {
          await Future<void>.delayed(const Duration(milliseconds:32));
        } while(active() && cooldown>0);
      });
    }catch(_){
      // An unavailable or unsupported preview must not affect editing.
      for(final f in frames){f.image.dispose();}
      frames.clear();
    }finally{
      if(active()){
        cache[id]=frames;
        while(cache.length>10){
          for(final f in cache.remove(cache.keys.first)!){f.image.dispose();}
        }
      }else{
        for(final f in frames){f.image.dispose();}
      }
      running=false;
    }
  }
}

class _LoopState extends State<GalleryLoop>{
  final pool=_Pool.instance;
  String get id=>'${widget.file.path}:${widget.revision}:128-v1';
  bool still=false,enabled=false;
  ScrollPosition? scroll;
  ui.Image? image;
  int turns=0;
  _Frame? last;
  bool get visible{
    if(!mounted||!enabled||scroll?.isScrollingNotifier.value==true)return false;
    final box=context.findRenderObject();
    if(box is! RenderBox||!box.attached||!box.hasSize||box.size.shortestSide<32)return false;
    final viewport=scroll?.context.notificationContext?.findRenderObject();
    if(viewport is! RenderBox || !viewport.hasSize)return false;
    return (box.localToGlobal(Offset.zero)&box.size).overlaps(viewport.localToGlobal(Offset.zero)&viewport.size);
  }
  @override
  void didChangeDependencies(){
    super.didChangeDependencies();
    enabled=TickerMode.of(context) && (ModalRoute.isCurrentOf(context)??true);
    still=MediaQuery.disableAnimationsOf(context);
    scroll?.removeListener(pool.wake);
    scroll?.isScrollingNotifier.removeListener(pool.wake);
    scroll=Scrollable.maybeOf(context)?.position;
    scroll?.addListener(pool.wake);
    scroll?.isScrollingNotifier.addListener(pool.wake);
    pool.add(this);
  }
  void reset(){image?.dispose();image=null;last=null;if(mounted)setState((){});}
  void show(_Frame frame){
    if(last?.image==frame.image)return;
    last=frame;
    image?.dispose();
    image=frame.image.clone();
    turns=frame.turns;
    setState((){});
  }
  @override
  void didUpdateWidget(GalleryLoop old){
    super.didUpdateWidget(old);
    if(widget.file.path!=old.file.path||widget.revision!=old.revision)reset();
    pool.wake();
  }
  @override
  void dispose(){
    scroll?.removeListener(pool.wake);
    scroll?.isScrollingNotifier.removeListener(pool.wake);
    pool.remove(this);
    image?.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>image==null?widget.child:RepaintBoundary(
    child:RotatedBox(quarterTurns:turns,child:RawImage(image:image,fit:widget.fit)));
}
