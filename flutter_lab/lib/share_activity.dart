import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'studio_activity.dart';

/// Store only an app label. Android supplies a flattened component name,
/// Apple supplies an activity identifier. Never retain the complete payload.
String? shareDestination(ShareResult result) {
  if (result.status != ShareResultStatus.success) return null;
  final id = result.raw.split('/').first.toLowerCase();
  if (!RegExp(r'^[a-z0-9_-]+(\.[a-z0-9_-]+)+$').hasMatch(id) || id.length > 128)
    return 'Other';
  const apps = {
    'com.whatsapp.w4b': 'WhatsApp Business',
    'net.whatsapp.whatsapp': 'WhatsApp',
    'com.whatsapp': 'WhatsApp',
    'com.apple.uikit.activity.airdrop': 'AirDrop',
    'com.apple.uikit.activity.message': 'Messages',
    'com.apple.uikit.activity.mail': 'Mail',
    'com.apple.uikit.activity.savetocameraroll': 'Photos',
    'com.apple.uikit.activity.copytopasteboard': 'Clipboard',
    'com.apple.documentmanager': 'Files',
    'com.google.android.apps.messaging': 'Messages',
    'com.google.android.gm': 'Gmail',
    'com.google.gmail': 'Gmail',
    'com.google.android.apps.docs': 'Google Drive',
    'org.telegram.messenger': 'Telegram',
    'ph.telegra.telegraph': 'Telegram',
    'org.thoughtcrime.securesms': 'Signal',
    'org.whispersystems.signal': 'Signal',
    'com.instagram': 'Instagram',
    'com.hammerandchisel.discord': 'Discord',
    'com.discord': 'Discord',
  };
  for (final entry in apps.entries) {
    if (id == entry.key || id.startsWith('${entry.key}.')) return entry.value;
  }
  return id;
}

Future<void> noteArtworkShare(ShareResult result) async {
  final app = shareDestination(result);
  if (app == null) return;
  final when = DateTime.now();
  late final StudioActivity activity;
  try {
    final support = await getApplicationSupportDirectory();
    activity = await StudioActivity.open(
      Directory('${support.path}/flutter-ink-lab'),
    );
  } catch (_) {
    // Recap storage must never change the result of an export.
    return;
  }
  activity.record(['app:$app'], at: when);
}
