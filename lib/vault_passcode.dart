import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Stored separately from the artwork so project copies never include credentials.
class VaultPasscode {
  VaultPasscode(Directory gallery)
    : file = File('${gallery.path}/vault-passcode.json');

  final File file;
  // These desktops have no native device-authentication or recovery host.
  static bool get localOnly =>
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  static final _digits = RegExp(r'^[0-9]{6,12}$');
  static const _scheme = 'argon2id-19m-2-v1';

  Future<bool> get enabled => file.exists();

  Future<Map<String, dynamic>> _read() async {
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic> ||
        data['scheme'] != _scheme ||
        data['salt'] is! String ||
        data['hash'] is! String ||
        base64Decode(data['salt']).length != 16 ||
        base64Decode(data['hash']).length != 32) {
      throw const FormatException('Could not read the vault passcode.');
    }
    return data;
  }

  static Future<List<int>> _derive((String, List<int>) input) async {
    final key = await Argon2id(
      memory: 19 * 1024,
      iterations: 2,
      parallelism: 1,
      hashLength: 32,
    ).deriveKey(secretKey: SecretKey(utf8.encode(input.$1)), nonce: input.$2);
    return key.extractBytes();
  }

  Future<bool> verify(String pin) async {
    final data = await _read();
    if (!_digits.hasMatch(pin)) return false;
    final actual = await compute(_derive, (pin, base64Decode(data['salt'])));
    return Mac(actual) == Mac(base64Decode(data['hash']));
  }

  Future<Map<String, dynamic>> _credential(String pin) async {
    if (!_digits.hasMatch(pin))
      throw const FormatException('Use 6 to 12 digits.');
    final random = Random.secure();
    final salt = List.generate(16, (_) => random.nextInt(256));
    final hash = await compute(_derive, (pin, salt));
    return {
      'scheme': _scheme,
      'salt': base64Encode(salt),
      'hash': base64Encode(hash),
    };
  }

  Future<void> _save(Map<String, dynamic> data) async {
    final temp = File('${file.path}.tmp');
    try {
      await temp.writeAsString(jsonEncode(data), flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  // Serialise settings changes even if the screen is reopened mid-save.
  static Future<void> _pending = Future.value();
  Future<T> _edit<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> enable(String pin) => _edit(() async {
    if (await enabled) throw StateError('A vault passcode already exists.');
    await _save(await _credential(pin));
  });

  Future<bool> change(String current, String replacement) => _edit(() async {
    if (!await verify(current)) return false;
    final data = await _read();
    await _save(await _credential(replacement));
    await _clearNotice(data);
    return true;
  });

  Future<bool> remove(String current) => _edit(() async {
    if (!await verify(current)) return false;
    final data = await _read();
    await file.delete();
    await _clearNotice(data);
    return true;
  });

  static const _host = MethodChannel('dev.tipstroke/media');
  static const delay = Duration(hours: 24);

  Future<void> _clearNotice(Map<String, dynamic> data) async {
    final token = data['reset']?['token'] as String?;
    if (token != null) await _host.invokeMethod<bool>('vaultResetClear', token);
  }

  Future<Duration?> _remaining(Map<String, dynamic> data) async {
    final reset = data['reset'] as Map<String, dynamic>?;
    if (reset == null) return null;
    final now = await _host.invokeMethod<int>(
      'vaultResetCheck',
      reset['token'],
    );
    if (now == null) {
      data.remove('reset');
      await _save(data);
      return null;
    }
    final last = reset['uptime'] as int;
    // Both clocks include sleep. Following a reboot only elapsed uptime is
    // credited. Changing the displayed date cannot advance recovery.
    final elapsed = now >= last ? now - last : now;
    final remaining = max(0, (reset['remaining'] as int) - elapsed);
    if (elapsed > 0 && reset['remaining'] != 0) {
      reset['remaining'] = remaining;
      reset['uptime'] = now;
      await _save(data);
    }
    return Duration(milliseconds: remaining);
  }

  Future<Duration?> remaining() => _edit(() async => _remaining(await _read()));

  Future<Duration> startRecovery() => _edit(() async {
    final data = await _read();
    final pending = await _remaining(data);
    if (pending != null) return pending;
    final random = Random.secure();
    final token = base64UrlEncode(
      List.generate(24, (_) => random.nextInt(256)),
    );
    final now = await _host.invokeMethod<int>('vaultResetStart', token);
    if (now == null) throw StateError('Could not start the recovery notice.');
    data['reset'] = {
      'token': token,
      'uptime': now,
      'remaining': delay.inMilliseconds,
    };
    try {
      await _save(data);
    } catch (_) {
      await _clearNotice(data);
      rethrow;
    }
    return delay;
  });

  Future<void> cancelRecovery() => _edit(() async {
    final data = await _read();
    await _clearNotice(data);
    data.remove('reset');
    await _save(data);
  });

  Future<bool> recover(String pin) => _edit(() async {
    final data = await _read();
    if (await _remaining(data) != Duration.zero) return false;
    final replacement = await _credential(pin);
    // Cancellation from the notification can race hashing the new passcode.
    if (await _host.invokeMethod<bool>(
          'vaultResetClear',
          data['reset']['token'],
        ) !=
        true)
      return false;
    await _save(replacement);
    return true;
  });
}
