import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

Sketch editorDocument(WidgetTester tester) {
  final dynamic paper = tester.state(
    find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_Paper'),
  );
  return paper.widget.doc as Sketch;
}
