// A finish is optional so earlier glass ribbons retain their original shading.
class GlassFinish {
  GlassFinish(
    this.body,
    this.rim,
    this.shine,
    this.width,
    this.angle,
    this.curve, [
    this.tint,
  ]);
  double body, rim, shine, width, angle, curve;
  int? tint;
  Map<String, dynamic> get fields => {
    'body': body,
    'rim': rim,
    'shine': shine,
    'width': width,
    'angle': angle,
    'curve': curve,
    if (tint != null) 'tint': tint,
  };
  factory GlassFinish.read(Map data) {
    double value(String key, double fallback, [double max = 1]) {
      final n = data[key];
      return n is num && n.isFinite ? n.toDouble().clamp(0, max) : fallback;
    }

    final color = data['tint'];
    return GlassFinish(
      value('body', .09),
      value('rim', .68),
      value('shine', .9),
      value('width', .32),
      value('angle', 0, 360),
      value('curve', .5),
      color is int && color >= 0xff000000 && color <= 0xffffffff ? color : null,
    );
  }
}
