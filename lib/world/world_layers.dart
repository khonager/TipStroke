part of 'world_book.dart';

/// Display properties of the two existing world planes. The order and keys
/// are intrinsic: a wash can sample pigment, never the geometry above it.
enum WorldPlane { pigment, paths }

class PlaneStyle {
  const PlaneStyle(this.name, {this.visible = true, this.opacity = 1});
  final String name;
  final bool visible;
  final double opacity;
  double get alpha => visible ? opacity : 0;
  PlaneStyle copyWith({String? name, bool? visible, double? opacity}) =>
      PlaneStyle(
        name ?? this.name,
        visible: visible ?? this.visible,
        opacity: opacity ?? this.opacity,
      );
  Map<String, Object> toJson() => {
    'name': name,
    'visible': visible,
    'opacity': opacity,
  };
  factory PlaneStyle.read(Object? input) {
    if (input
        case {
          'name': final String label,
          'visible': final bool shown,
          'opacity': final num value,
        }
        when label.trim().isNotEmpty &&
            label.length <= 1024 &&
            value >= 0 &&
            value <= 1) {
      return PlaneStyle(label, visible: shown, opacity: value.toDouble());
    }
    throw const FormatException('Invalid Hybrid layer settings');
  }
}

class WorldLayers {
  const WorldLayers({
    this.pigment = const PlaneStyle('Pigment'),
    this.paths = const PlaneStyle('Paths'),
  });
  final PlaneStyle pigment, paths;
  PlaneStyle operator [](WorldPlane plane) =>
      plane == WorldPlane.paths ? paths : pigment;
  WorldLayers withPlane(WorldPlane plane, PlaneStyle style) =>
      plane == WorldPlane.paths
      ? WorldLayers(paths: style, pigment: pigment)
      : WorldLayers(paths: paths, pigment: style);
  Map<String, Object> toJson() => {
    'version': 1,
    'pigment': pigment.toJson(),
    'paths': paths.toJson(),
  };
  static Future<WorldLayers> read(_Disk disk) async {
    final file = disk._file('layers.json');
    if (!await file.exists()) return const WorldLayers();
    if (await file.length() > 16384)
      throw const FormatException('Invalid layer settings');
    final data = jsonDecode(await file.readAsString());
    if (data is! Map || data['version'] != 1)
      throw const FormatException('Unknown layer settings');
    return WorldLayers(
      pigment: PlaneStyle.read(data['pigment']),
      paths: PlaneStyle.read(data['paths']),
    );
  }
}
