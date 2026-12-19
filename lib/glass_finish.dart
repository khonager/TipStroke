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
  int? rimColor, highlightColor;

  Map<String, int> get accents => {
    if (rimColor != null) 'rimColor': rimColor!,
    if (highlightColor != null) 'highlightColor': highlightColor!,
  };

  Map<String, dynamic> get fields => {
    'body': body,
    'rim': rim,
    'shine': shine,
    'width': width,
    'angle': angle,
    'curve': curve,
    ...accents,
    if (tint != null) 'tint': tint,
  };
  factory GlassFinish.read(Map data) {
    double value(String key, double fallback, [double max = 1]) {
      final n = data[key];
      return n is num && n.isFinite ? n.toDouble().clamp(0, max) : fallback;
    }

    final color = data['tint'];
    int? accent(String key) {
      final value = data[key];
      return value is int && value >= 0xff000000 && value <= 0xffffffff
          ? value
          : null;
    }

    return GlassFinish(
        value('body', .09),
        value('rim', .68),
        value('shine', .9),
        value('width', .32),
        value('angle', 0, 360),
        value('curve', .5),
        color is int && color >= 0xff000000 && color <= 0xffffffff
            ? color
            : null,
      )
      ..rimColor = accent('rimColor')
      ..highlightColor = accent('highlightColor');
  }
}
