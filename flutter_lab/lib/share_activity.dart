import 'dart:io';
import 'package:flutter/material.dart';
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

Future<void> noteArtworkShare(BuildContext context, ShareResult result) async {
  final app = shareDestination(result);
  if (app == null) return;
  final when = DateTime.now();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.of(context, rootNavigator: true);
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
  if (messenger == null || !messenger.mounted || !navigator.mounted) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text('Year in review · $app'),
      persist: false,
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
        label: 'Add recipient',
        onPressed: () async {
          final overlay = navigator.overlay;
          if (overlay == null) return;
          var label = '';
          final name = await showDialog<String>(
            context: overlay.context,
            builder: (ctx) => AlertDialog(
              title: const Text('Who did you share with?'),
              scrollable: true,
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Optional nickname for $app. Saved on this device for your year in review.',
                  ),
                  TextField(
                    autofocus: true,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: 'Name or group',
                    ),
                    onChanged: (v) => label = v,
                    onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, label.trim()),
                  child: const Text('Save'),
                ),
              ],
            ),
          );
          if (name != null && name.isNotEmpty)
            activity.record(['person:$name · $app'], at: when);
        },
      ),
    ),
  );
}
