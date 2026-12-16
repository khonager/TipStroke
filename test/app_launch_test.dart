import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/main.dart';

void main() {
  for (final route in ['/', '/native-copy/from-host']) {
    testWidgets('App launches a single gallery for $route', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = route;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await tester.pumpWidget(const InkLab());
      final gallery = tester.widget<GalleryPage>(find.byType(GalleryPage));
      expect(gallery.initialRoute, route);
      expect(find.text('Drawings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
