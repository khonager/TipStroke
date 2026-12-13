import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/share_activity.dart';
import 'package:ink_lab/studio_activity.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  test('Only successful app choices contribute to the recap', () {
    expect(shareDestination(ShareResult.unavailable), isNull);
    expect(
      shareDestination(const ShareResult('', ShareResultStatus.dismissed)),
      isNull,
    );
    expect(
      shareDestination(
        const ShareResult(
          'com.whatsapp/com.whatsapp.ContactPicker',
          ShareResultStatus.success,
        ),
      ),
      'WhatsApp',
    );
    expect(
      shareDestination(
        const ShareResult(
          'com.apple.UIKit.activity.AirDrop',
          ShareResultStatus.success,
        ),
      ),
      'AirDrop',
    );
    expect(
      shareDestination(
        const ShareResult(
          'com.example.app/Activity',
          ShareResultStatus.success,
        ),
      ),
      'com.example.app',
    );
    expect(
      shareDestination(
        const ShareResult('unexpected data', ShareResultStatus.success),
      ),
      'Other',
    );
  });
  test(
    'forgetting recipients keeps app counts and other years intact',
    () async {
      final root = await Directory.systemTemp.createTemp('usage');
      addTearDown(() => root.delete(recursive: true));
      final stats = await StudioActivity.open(root);
      for (final year in [2020, 2021]) {
        stats.record(['app:Mail', 'person:Sam · Mail'], at: DateTime(year));
      }
      stats.forgetRecipients(2020);
      await stats.drained;
      final saved = await StudioActivity.read(stats.file);
      expect(saved.totals(2020), {'app:Mail': 1});
      expect(saved.totals(2021)['person:Sam · Mail'], 1);
    },
  );
}
