package dev.tipstroke.media;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayDeque;
import java.util.Locale;

final class IncomingProjects {
    private final Context context;
    private final MethodChannel channel;
    private final ArrayDeque<Uri> pending = new ArrayDeque<>();

    IncomingProjects(Context context, BinaryMessenger messenger) {
        this.context = context;
        channel = new MethodChannel(messenger, "dev.tipstroke/incoming-projects");
        channel.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("take")) {
                result.notImplemented();
                return;
            }
            Uri uri = pending.poll();
            if (uri == null) {
                result.success(null);
                return;
            }
            if (!pending.isEmpty()) channel.invokeMethod("available", null);
            new Thread(() -> {
                try {
                    result.success(stage(uri));
                } catch (IOException | RuntimeException e) {
                    result.error("open_project", "Could not read this file. Choose a .tipstroke project.", null);
                }
            }, "TipStroke import").start();
        });
    }

    void close() {
        channel.setMethodCallHandler(null);
    }

    void receive(Intent intent) {
        if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return;
        Uri uri;
        if (Intent.ACTION_VIEW.equals(intent.getAction())) {
            uri = intent.getData();
        } else if (Intent.ACTION_SEND.equals(intent.getAction())) {
            Object stream = intent.getParcelableExtra(Intent.EXTRA_STREAM);
            uri = stream instanceof Uri ? (Uri) stream : null;
        } else return;
        if (uri == null || !"content".equals(uri.getScheme())) return;
        // Don't re-import on activity recreation.
        intent.setAction(Intent.ACTION_MAIN);
        intent.setData(null);
        intent.removeExtra(Intent.EXTRA_STREAM);
        pending.add(uri);
        channel.invokeMethod("available", null);
    }

    private String stage(Uri uri) throws IOException {
        ContentResolver resolver = context.getContentResolver();
        try (Cursor cursor = resolver.query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst()) {
                int column = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                String name = column < 0 ? null : cursor.getString(column);
                if (name != null && name.contains(".") && !name.toLowerCase(Locale.ROOT).endsWith(".tipstroke")) {
                    throw new IOException("Wrong extension");
                }
            }
        }
        File file = File.createTempFile("incoming-", ".tipstroke", context.getCacheDir());
        try (InputStream input = resolver.openInputStream(uri);
             FileOutputStream output = new FileOutputStream(file)) {
            if (input == null) throw new IOException("Missing attachment");
            byte[] buffer = new byte[65536];
            long size = 0;
            for (int n; (n = input.read(buffer)) != -1;) {
                size += n;
                if (size > (2L << 30)) throw new IOException("Project too large");
                output.write(buffer, 0, n);
            }
            return file.getPath();
        } catch (IOException | RuntimeException e) {
            file.delete();
            throw e;
        }
    }
}
