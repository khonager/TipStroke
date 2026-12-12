/// Maps displayed pixels back to the original tile grid, without resampling.
class PageOrientation {
  const PageOrientation(this.width, this.height, this.turns);
  final int width, height, turns;
  int get displayWidth => turns.isOdd ? height : width;
  int get displayHeight => turns.isOdd ? width : height;

  static int? fromFooter(String footer) {
    final match = RegExp(
      r'"galleryRotationQuarterTurns":(-?\d+)',
    ).firstMatch(footer);
    final value = int.tryParse(match?[1] ?? '');
    return value == null ? null : value % 4;
  }

  /// Destination index for renderers scanning the original rows.
  int destination(int x, int y) => switch (turns) {
    1 => x * height + height - 1 - y,
    2 => (height - 1 - y) * width + width - 1 - x,
    3 => (width - 1 - x) * height + y,
    _ => y * width + x,
  };

  (int, int) source(int x, int y) => switch (turns) {
    1 => (y, height - 1 - x),
    2 => (width - 1 - x, height - 1 - y),
    3 => (width - 1 - y, x),
    _ => (x, y),
  };
}
