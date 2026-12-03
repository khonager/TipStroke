import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/vault_passcode.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'the 24-hour reset survives a restart and notification cancellation wins at confirmation',
    () async {
      final dir = await Directory.systemTemp.createTemp('vault-reset');
      addTearDown(() => dir.delete(recursive: true));
      const host = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var now = 123456, starts = 0;
      String? active;
      bool cancelAtClaim = false, denyPermission = false;
      messenger.setMockMethodCallHandler(host, (call) async {
        final token = call.arguments as String;
        switch (call.method) {
          case 'vaultResetStart':
            if (denyPermission) throw PlatformException(code: 'notifications');
            active = token;
            starts++;
            return now;
          case 'vaultResetCheck':
            return active == token ? now : null;
          case 'vaultResetClear':
            if (cancelAtClaim) active = null;
            if (active != token) return false;
            active = null;
            return true;
        }
        fail('Unexpected host operation');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(host, null));
      final code = VaultPasscode(dir);
      await code.enable('135790');
      denyPermission = true;
      await expectLater(
        code.startRecovery(),
        throwsA(isA<PlatformException>()),
      );
      expect(await code.remaining(), isNull);
      denyPermission = false;
      expect(await code.startRecovery(), const Duration(hours: 24));
      now += const Duration(hours: 2).inMilliseconds;
      final reopened = VaultPasscode(dir);
      expect(await reopened.startRecovery(), const Duration(hours: 22));
      expect(starts, 1);
      expect(await reopened.recover('246802'), isFalse);
      now = const Duration(minutes: 5).inMilliseconds;
      expect(
        await reopened.remaining(),
        const Duration(hours: 21, minutes: 55),
      );
      active = null; // Notification cancelled while the app was closed.
      expect(await reopened.remaining(), isNull);
      await reopened.startRecovery();
      now += const Duration(hours: 24).inMilliseconds;
      cancelAtClaim = true;
      expect(await reopened.recover('246802'), isFalse);
      expect(await reopened.verify('135790'), isTrue);
      cancelAtClaim = false;
      await reopened.startRecovery();
      await reopened.cancelRecovery();
      expect(await reopened.remaining(), isNull);
      await reopened.startRecovery();
      now += const Duration(hours: 24).inMilliseconds;
      expect(await reopened.recover('246802'), isTrue);
      expect(await reopened.verify('246802'), isTrue);
      expect(await reopened.verify('135790'), isFalse);
      expect(active, isNull);
      expect(await reopened.remaining(), isNull);
    },
  );
  test(
    'vault passcode survives reopening, requires the current code for changes and preserves artwork',
    () async {
      final root = await Directory.systemTemp.createTemp('vault-pin');
      addTearDown(() => root.delete(recursive: true));
      final art = File('${root.path}/drawing')..writeAsBytesSync([5, 6, 8]);
      final code = VaultPasscode(root);
      expect(await code.enabled, isFalse);
      await expectLater(code.enable('123'), throwsFormatException);
      await Future.wait([
        code.enable('012345'),
        expectLater(code.enable('999999'), throwsStateError),
      ]);
      final first = jsonDecode(await code.file.readAsString());
      expect(first.values, isNot(contains('012345')));
      final reopened = VaultPasscode(root);
      expect(await reopened.verify('012345'), isTrue);
      expect(await reopened.change('888888', '123456'), isFalse);
      expect(await reopened.remove('888888'), isFalse);
      expect(await reopened.change('012345', '123456'), isTrue);
      final second = jsonDecode(await code.file.readAsString());
      expect(first['salt'], isNot(second['salt']));
      expect(await reopened.verify('012345'), isFalse);
      expect(await reopened.remove('123456'), isTrue);
      expect(await code.enabled, isFalse);
      await code.file.writeAsString('{}');
      expect(await code.enabled, isTrue);
      await expectLater(code.verify('123456'), throwsFormatException);
      expect(await art.readAsBytes(), [5, 6, 8]);
    },
  );
}
