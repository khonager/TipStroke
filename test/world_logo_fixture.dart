import 'dart:ui';

import 'package:ink_lab/vector_source.dart';
import 'package:ink_lab/world/world_book.dart';

const crop = Rect.fromLTWH(-176, -144, 352, 288);
const logoId = 'loop';
const origin = Offset(-112, -96);
const logoSize = Size(224, 192);
// Original overlapping ribbon. Both cubic arcs cross the world tile axes.
// Counter and surrounding paper stay transparent for the two pigments.
const logoSvg =
    '<svg viewBox="0 0 224 192">'
    '<path fill="#14263A" fill-rule="evenodd" d="'
    'M 22 103 C 22 43 89 18 135 57 L 196 112 '
    'C 232 145 167 190 123 148 L 61 90 '
    'C 40 71 31 126 78 136 L 74 154 '
    'C 43 149 22 129 22 103 Z '
    'M 83 76 L 135 132 C 161 158 197 144 181 127 '
    'L 125 74 C 110 61 90 64 83 76 Z"/></svg>';
Future<void> addLogo(WorldBook book) =>
    book.addLogo(logoId, VectorSource.importSvg(logoSvg, logoSize), origin);
