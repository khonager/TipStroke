// Run explicitly with flutter test tool/build_samples_test.dart on Linux.
// The app imports finished projects, never runs these brush passes at startup.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/media_import.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/page_exchange.dart';
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/vector_art.dart';

const ink = 0xff171521,
    paper = 0xfffff8df,
    red = 0xffed553c,
    gold = 0xffffbe38,
    teal = 0xff44c8bf;
const multiply = LayerBlendMode.multiply, screen = LayerBlendMode.screen;
late BrushPreferences shelf;
late Sketch doc;
final random = math.Random(24);

void layer(
  String title, {
  double opacity = 1,
  LayerBlendMode blend = LayerBlendMode.normal,
  bool add = true,
}) {
  if (add) expect(doc.addLayer(), true);
  final i = doc.activeLayer;
  doc.renameLayer(i, title);
  doc.setLayerOpacity(i, opacity);
  doc.setLayerBlendMode(i, blend);
}

void brush(String tip, double width, int color) {
  doc
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..libraryBrush = tip == 'direct'
        ? null
        : shelf.brushes.firstWhere((b) => b.id == '$tip-v1')
    ..size = width
    ..color = color;
}

void stroke(List<Offset> points, {bool taper = false}) {
  doc.start(points.first, taper ? 0.25 : 1, .3, .2);
  for (var i = 1; i < points.length; i++) {
    doc.extend(
      points[i],
      taper ? 0.2 + .75 * math.sin(math.pi * i / points.length) : 1,
      .3,
      .2,
    );
  }
  doc.finish();
}

String oval(num x, num y, num rx, num ry) =>
    'M${x - rx} $y a$rx $ry 0 1 0 ${rx * 2} 0 a$rx $ry 0 1 0 ${-rx * 2} 0Z';
String box(num x, num y, num w, num h) => 'M$x ${y}h${w}v${h}h${-w}Z';

List<List<Offset>> contours(String d) {
  final path = VectorFrame.parse(
    '<svg viewBox="0 0 768 768"><path d="$d"/></svg>',
  ).marks.first.path;
  return [
    for (final m in path.computeMetrics())
      [
        for (double s = 0; s < m.length; s += 2)
          m.getTangentForOffset(s)!.position,
        m.getTangentForOffset(m.length)!.position,
      ],
  ];
}

void line(String d, [double width = 4, int color = ink, String tip = 'ink']) {
  brush(tip, width, color);
  for (final points in contours(d)) {
    stroke(points, taper: tip == 'ink');
  }
}

// Lay down broad strokes through the same lasso mask as the editor.
void fill(String d, int color, [String tip = 'direct']) {
  brush(tip, 64, color);
  for (final points in contours(d)) {
    final mask = PixelSelection.polygon(
      points,
      Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()),
    );
    if (mask == null) continue;
    doc.region = mask;
    final b = mask.bounds;
    for (double y = b.top + 12; y < b.bottom + 16; y += 32) {
      stroke([Offset(b.left, y), Offset(b.right, y)]);
    }
    doc.region = null;
  }
}

void shape(String d, int color, [double width = 5]) {
  fill(d, color);
  line(d, width);
}

void stars(int n, int width, int height, int color) {
  for (int i = 0; i < n; i++) {
    int x = random.nextInt(width),
        y = random.nextInt(height),
        r = random.nextInt(5) + 2;
    line('M${x - r} ${y}h${2 * r}M$x ${y - r}v${2 * r}', 2, color, 'direct');
  }
}

void manga(bool second) {
  doc = Sketch(width: 512, height: 704);
  final top = box(19, 18, 474, second ? 440 : 252),
      bottom = box(19, second ? 474 : 286, 474, second ? 211 : 399);
  layer('Layout · Pencil', add: false, opacity: .32);
  line(
    'M8 16L506 19M19 5L17 696M499 12L492 697M8 688L502 684M49 610 Q182 283 449 143',
    5,
    0xff5588cb,
    'pencil',
  );
  line(
    oval(second ? 254 : 265, second ? 195 : 450, 146, 109),
    4,
    0xff4578bd,
    'pencil',
  );
  doc.setLayerVisible(0, false);
  layer('Night · Ink wash');
  fill(second ? top : bottom, ink);
  if (second) {
    fill(oval(276, 183, 141, 141), 0xffffffff);
    // A stepped skyline, windows cut into the silhouettes.
    for (var x = 20; x < 478;) {
      final w = random.nextInt(29) + 16, h = random.nextInt(72) + 55;
      fill(box(x, 458 - h, math.min(w, 492 - x), h), 0xff080811);
      for (int y = 463 - h; y < 438; y += 10) {
        if (random.nextBool()) fill(box(x + 4, y, 6, 4), 0xffefefff);
      }
      x += w;
    }
  } else {
    fill(top, 0xffeeeeef);
  }
  layer('Tone · Manga dots 30%', blend: multiply, opacity: .78);
  fill(second ? 'M21 476H491V684H21Z' : top, ink, 'manga-dots-30');
  if (second)
    fill(
      'M141 192Q237 324 407 207Q367 342 239 319Q167 298 141 192',
      ink,
      'manga-hatch',
    );
  layer('Rain · Pencil', blend: screen, opacity: .68);
  for (int i = 0; i < 100; i++) {
    final x = random.nextInt(427) + 60,
        y = random.nextInt(second ? 375 : 327) + (second ? 24 : 292);
    line('M$x ${y}l-24 47', 3.8, 0xffdedff3, 'pencil');
  }
  layer('Silhouettes · Ink');
  if (!second) {
    // A cat asleep on the sill. The reflection wakes it.
    fill('M42 233Q77 128 193 141Q281 67 415 172Q451 201 457 239Z', ink);
    fill('M91 209L85 82L161 141Q216 126 237 143L299 79L286 215Z', ink);
    line(
      'M117 182Q141 205 167 181M212 180Q239 202 262 179M181 205L193 212L203 205',
      4,
      0xffffffff,
    );
    line('M339 189C499 83 433 272 284 219', 27, ink);
    line('M28 238L483 236M44 249L451 245', 5);
    fill('M34 669L55 361L188 425Q263 406 327 423L457 338L473 674Z', 0xff06060c);
    line('M59 553L72 395L154 439M365 427L444 368L452 511', 5, 0xffb5b4c9);
    for (final x in [166, 354]) {
      fill(oval(x, 524, 72, 61), 0xffffffff);
      fill(oval(x + 11, 519, 27, 62), ink);
      fill(oval(x - 8, 489, 13, 12), 0xffffffff);
      line('M${x - 70} 518q52 -97 142 -8', 7);
    }
    line(
      'M234 595L262 608L281 591ZM158 607L28 585M155 623L32 629M359 608L480 578M363 622L489 634',
      5,
      0xffffffff,
    );
  } else {
    // Carp swimming through the moon.
    final fish =
        'M91 204C127 129 244 112 322 176Q376 183 431 108Q430 163 393 199Q431 210 450 256Q390 248 325 213C203 315 115 251 91 204Z';
    shape('M171 158Q211 71 282 102L254 149Z', 0xffffffff);
    shape(fish, 0xffffffff, 8);
    fill(
      'M132 167Q168 181 187 150L225 143Q240 191 210 199Q152 229 132 167M267 159L314 177Q287 205 264 201Z',
      ink,
    );
    shape('M189 224Q258 208 273 284Q206 271 189 224', 0xffffffff);
    line(
      'M168 167Q196 211 157 239M100 213Q64 215 54 192M108 221Q78 242 62 224M333 190L408 143M356 207L422 232',
      4,
    );
    fill(oval(128, 194, 12, 12), ink);
    fill(oval(125, 190, 4, 4), 0xffffffff);
    for (int i = 0; i < 5; i++) {
      line('M${214 + i * 19} 193q19 10 0 21', 2.4);
    }
    fill('M147 682L132 520L201 562Q247 546 294 564L364 507L356 684Z', ink);
    line(
      'M187 612Q212 643 235 612M266 612Q291 643 316 612M235 645L251 652L265 644',
      4,
      0xffffffff,
    );
    for (int i = 0; i < 4; i++) {
      line(
        oval(73 + i * 12, 154 - i * 29, 5 + i * 2, 5 + i * 2),
        3,
        0xffffffff,
      );
    }
  }
  layer('Borders and highlights');
  line('$top $bottom', 4, ink, 'direct');
  if (!second) line('M62 47L76 93M89 33L99 72M333 49L314 84M307 42L299 70', 5);
  line(
    second
        ? 'M31 291L171 246M82 323L217 257M412 286L475 325'
        : 'M31 412L102 454M55 316L149 428M402 441L485 368',
    3,
    0xffffffff,
  );
}

late Directory dir;
Future<void> preview(String name) async {
  await File('build/$name.png')
      .writeAsBytes(await renderGalleryCover(doc, dir, 768));
  if (!name.endsWith('2'))
    await File('assets/samples/covers/$name.png')
        .writeAsBytes(await renderGalleryCover(doc, dir, 144));
}

Future<void> book(
  String id,
  String title,
  PageLayout direction,
  void Function(bool) draw,
) async {
  final root = await dir.createTemp();
  final pages = await PageBook.create(root, 512, 704, direction);
  for (final second in [false, true]) {
    if (second) await pages.edit('add');
    draw(second);
    await preview(second ? '${id}2' : id);
    final store = SketchStore(pages.artwork(pages.currentId));
    await store.open(Sketch());
    await store.save(doc);
  }
  await pages.select(0);
  await pages.finishSession();
  await writePageArchive(File('assets/samples/$id.tipstroke'), [
    (directory: root, title: title),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    dir = await Directory.systemTemp.createTemp('studio');
    shelf = await BrushPreferences(File('unused'), []).factoryShelf();
  });
  tearDownAll(() async {
    debugDefaultTargetPlatformOverride = null;
    await dir.delete(recursive: true);
  });
  test('manga', () => book('moon', 'Paper moon', PageLayout.left, manga));
  test('comic', () => book('garden', 'Moon garden', PageLayout.right, comic));
  test('pixel art', () => pixel(false));
  test('animation', () => pixel(true));
  test('photo', photo);
  test('GIF', () => media(false));
  test('video', () => media(true));
}

void comic(bool second) {
  doc = Sketch(width: 512, height: 704);
  final top = box(18, 18, 476, 388), base = box(18, 423, 476, 262);
  layer('Newsprint', add: false);
  fill(box(0, 0, 512, 704), paper);
  layer('Sky and sand');
  fill(top, second ? gold : teal);
  fill(base, second ? teal : red);
  fill('M19 327Q163 269 493 316V405H19Z', second ? 0xfff48b42 : gold);
  layer('Ben Day dots', blend: multiply, opacity: .42);
  fill('M19 326Q165 285 493 314V405H19Z $base', 0xff873057, 'manga-dots-30');
  layer('Spot colours');
  final head =
      'M58 141L197 119Q230 115 234 141L245 207Q246 234 223 238L77 252Q53 253 49 224L41 168Q40 144 58 141Z';
  final body = 'M91 253L184 245L191 318L98 327Z';
  final pot = 'M298 266H425L404 350H317Z';
  fill('$head $body $pot', red);
  fill(
    'M100 121L96 77H104L112 121M108 324L126 321V359H106ZM159 320L174 318L194 351H175Z',
    ink,
  );
  fill(oval(99, 78, 15, 15), gold);
  final visor = 'M72 161L210 144L221 211L79 229Z';
  fill(visor, ink);
  fill(box(290, 251, 143, 26), paper);
  if (second) {
    line('M361 251Q317 190 366 119', 18, ink, 'direct');
    line('M361 251Q317 190 366 119', 10, teal, 'direct');
    shape('M344 221Q306 218 284 180Q338 175 344 221Z', teal);
    shape('M350 211Q355 166 420 165Q397 214 350 211Z', teal);
    for (int i = 0; i < 11; i++) {
      final a = i * math.pi * 2 / 11;
      shape(
        oval(
          (361 + 57 * math.cos(a)).round(),
          (114 + 52 * math.sin(a)).round(),
          22,
          23,
        ),
        red,
        3,
      );
    }
    shape(oval(361, 114, 51, 48), paper);
    line('M337 110v-12M376 110v-12M343 128Q361 148 382 123', 7);
    // A flower for the little tin gardener.
    shape('M104 597Q201 448 384 515L389 684H125Z', red, 7);
    shape('M145 600Q223 517 354 550L362 681H162Z', ink);
    line('M229 532Q185 436 276 477', 7);
    shape(oval(280, 476, 16, 15), gold);
    for (int x in [214, 305]) {
      fill(
        'M$x 652q-61 -46 -21 -60q16 -5 21 13q19 -33 33 -6q11 16 -33 53',
        red,
      );
    }
    line('M236 658Q262 682 286 651', 5, paper);
  } else {
    shape('M197 267L254 258L275 203L287 212L305 270L223 304Z', paper);
    line('M286 215Q337 212 349 242', 6);
    fill(oval(348, 233, 6, 10), 0xff3278db);
    shape('M78 615Q227 573 443 622L432 685H88Z', ink);
    line('M254 620Q251 552 224 526', 16, ink);
    shape('M245 566Q183 582 128 498Q222 480 245 566Z', teal);
    shape('M248 578Q281 480 387 524Q323 605 248 578Z', teal);
    line('M188 529L254 582L339 539', 4);
    for (int x in [142, 183, 337, 390]) {
      line('M$x 614l${x < 250 ? -24 : 24} -21', 8, paper);
    }
  }
  layer('Form shadows', blend: multiply, opacity: .47);
  fill(
    'M53 222L238 204L226 234L69 248ZM96 257L122 254L124 319L99 321ZM302 278H422L418 298H338L349 347H320Z',
    0xff78488e,
  );
  layer('Key line · Ink');
  line(
    '$head $body $visor $pot ${box(290, 251, 143, 26)} ${oval(99, 78, 15, 15)}',
    6,
  );
  line(
    'M87 361L132 359M163 356L210 351M96 266Q46 267 55 310M74 324L55 308L39 326M184 268L231 284',
    10,
  );
  line('M115 276L160 273M116 289L155 287', 4);
  line(
    second
        ? 'M104 205q9 -52 33 -4M167 194q9 -52 33 -4'
        : 'M125 176L129 208M190 168L193 199',
    10,
    paper,
    'direct',
  );
  layer('Glints · Screen', blend: screen, opacity: .88);
  line('M65 174L64 157L123 149M311 302L319 333M134 261L159 258', 5, paper);
  layer('Panel rules and lettering');
  line('$top $base', 5, ink, 'direct');
  if (second) {
    line('M252 91L278 107M263 49L294 74M461 45L439 74M448 113L480 99', 6);
    line(
      'M43 526L125 578M80 468L155 540M430 466L380 532M467 519L406 563',
      7,
      paper,
    );
  } else {
    // POP!
    line(
      'M312 174L296 105Q348 76 344 116Q342 133 305 138M389 89C354 78 348 155 380 152C407 149 415 91 389 89M421 139L413 72Q453 51 452 82Q452 108 419 108M464 49L472 101M474 114L476 126',
      8,
      ink,
      'direct',
    );
    line(
      'M75 522L122 553M168 446L192 482M244 440L246 494M347 460L324 491M440 544L397 561',
      7,
      paper,
    );
  }
}

Future<void> package(String id, String title) async {
  await preview(id);
  final file = File('assets/samples/$id.tipstroke');
  writeNativePackages(file, [(name: title, drawing: doc.snapshotForDisk())]);
}

Future<void> pixel(bool animated) async {
  doc = Sketch(width: 64, height: 64)..choosePixelTip(PixelTip.pencil);
  if (animated) {
    doc.configureImportedTimeline(
      [for (int i = 0; i < 12; i++) (id: 'wisp-$i', exposure: 1)],
      fps: 12,
      mode: PlaybackMode.loop,
      selected: 0,
    );
  }
  // Paint each horizontal colour run with Pixel pencil.
  Future<void> paint(String name, int count) async {
    final sheet = img.decodePng(
      await File('tool/samples/$name.png').readAsBytes(),
    )!;
    for (int i = 0; i < count; i++) {
      doc.selectFrame(i);
      for (int y = 0; y < 64; y++) {
        int argb(int x) {
          final p = sheet.getPixel(x, y + i * 64);
          return p.a.toInt() << 24 |
              p.r.toInt() << 16 |
              p.g.toInt() << 8 |
              p.b.toInt();
        }

        for (int x = 0; x < 64;) {
          final start = x;
          final color = argb(x++);
          while (x < 64 && argb(x) == color) {
            x++;
          }
          if (color >>> 24 == 0) continue;
          doc.color = color;
          stroke([Offset(start + .5, y + .5), Offset(x - .5, y + .5)]);
        }
      }
    }
  }

  if (animated) {
    layer('Night sky', add: false);
    await paint('night', 1);
    doc.setTimelineBackground(0, true);
    layer('Wisp');
    await paint('wisp', 12);
    layer('Firefly trails', opacity: .65, blend: screen);
    doc.choosePixelTip(PixelTip.dither);
    for (int i = 0; i < 12; i++) {
      doc.selectFrame(i);
      doc.color = gold;
      final a = i * math.pi / 6;
      stroke([
        for (double b = a - .65; b < a; b += .08)
          Offset(32 + 23 * math.cos(b), 23 + 16 * math.sin(b)),
      ]);
    }
    doc.selectFrame(0);
    await package('wisp', 'Will-o’-the-wisp');
  } else {
    layer('Sunset', add: false);
    await paint('lake', 1);
    layer('Shimmer · Dither', opacity: .52, blend: screen);
    doc.choosePixelTip(PixelTip.dither);
    doc.color = 0xffffad6d;
    doc.size = 3;
    for (double y = 44; y < 60; y += 3) {
      stroke([Offset(35, y), Offset(49, y)]);
    }
    doc.choosePixelTip(PixelTip.pencil);
    doc.size = 1;
    layer('Pines');
    await paint('pines', 1);
    layer('Evening star', opacity: .87, blend: LayerBlendMode.add);
    line('M17 7v6M14 10h6M20 16h1', 1, paper, 'direct');
    await package('lake', 'Still water');
  }
}

Future<void> photo() async {
  doc = await photoDrawingBytes(
    await File('tool/samples/station.jpg').readAsBytes(),
    'ISS · NASA',
  );
  layer(
    'Ultramarine wash',
    add: false,
    blend: LayerBlendMode.softLight,
    opacity: .76,
  );
  fill(box(0, 0, 768, 432), 0xff3533cf);
  layer('Aurora · Airbrush', blend: screen, opacity: .74);
  line('M0 210Q260 93 541 175M8 213Q235 167 432 156', 90, teal, 'airbrush');
  layer('Star chart · Pencil', opacity: .84);
  line(
    'M59 121L126 58L189 98L270 45L328 114L398 78M126 58L182 151L189 98L328 114',
    5,
    paper,
    'pencil',
  );
  layer('Constellation · Ink');
  for (final (x, y) in [
    (59, 121),
    (126, 58),
    (189, 98),
    (270, 45),
    (328, 114),
    (398, 78),
    (182, 151),
  ]) {
    line('M${x - 12} ${y}h24M$x ${y - 16}v32', 4, paper);
    fill(oval(x, y, 4, 4), gold);
  }
  line('M48 346Q109 234 302 219M274 209L309 219L280 236', 4, ink);
  line('M73 337Q107 244 303 222', 3, paper);
  await package('chart', 'Star chart');
}

Future<void> media(bool video) async {
  final name = video ? 'orbit.mp4' : 'tide.gif';
  final clip = await ImportedClip.read(File('tool/samples/$name'), name);
  await clip.copyInto(dir);
  doc = clip.newDrawing()..videoDirectory = dir;
  if (video) {
    layer('Stars · Screen', add: false, blend: screen, opacity: .69);
    stars(44, 768, 79, paper);
    doc.setTimelineBackground(0, true);
    layer('Flight path · Pencil', opacity: .78);
    for (int i = 0; i < 22; i++) {
      final x = i * 30 + 24, y = (142 - 87 * math.sin(x * .004)).round();
      line('M$x ${y}l15 -2', 4, 0xffffe693, 'pencil');
    }
    doc.setTimelineBackground(1, true);
    layer('Paper plane · Ink');
    for (int i = 0; i < 14; i++) {
      if (i > 0) {
        doc.seekVideo(i * 500000);
        expect(doc.addMediaDrawing(), true);
      }
      doc.setMediaDurationTicks(doc.fps ~/ 2);
      final x = 100 + 39 * i, y = (146 - 87 * math.sin(x * .004)).round();
      shape('M${x - 56} ${y - 22}l118 -4l-80 52l-4 -24Z', paper, 3);
      shape('M${x - 22} ${y + 2}l84 -28l-71 39l-9 13Z', red, 2);
      line('M${x - 61} ${y - 8}l-27 4M${x - 54} ${y + 4}l-16 4', 3, paper);
    }
    doc.seekVideo(0);
    await package('orbit', 'In orbit');
  } else {
    doc.setMediaDurationTicks(
      (clip.asset.durationUs * doc.fps / 1000000).ceil(),
    );
    layer('Sea glow · Airbrush', add: false, opacity: .6, blend: screen);
    line('M55 362Q160 178 335 350', 112, 0xff32faca, 'airbrush');
    layer('Reef · Ink');
    for (final x in [4, 30, 54, 93, 302, 342, 370]) {
      final h = random.nextInt(114) + 42;
      line('M$x 391q-31 -46 0 -${h ~/ 2}t-6 -${h ~/ 2}', 21, 0xff07192d);
    }
    layer('Bubbles', blend: screen, opacity: .82);
    for (final (x, y, size) in [
      (48, 145, 25),
      (66, 116, 14),
      (42, 92, 11),
      (323, 203, 26),
      (344, 166, 16),
      (335, 129, 11),
    ]) {
      brush('experimental-bubbles', size.toDouble(), 0xff73ddff);
      stroke([Offset(x.toDouble(), y.toDouble())]);
    }
    await package('tide', 'High tide');
  }
}
