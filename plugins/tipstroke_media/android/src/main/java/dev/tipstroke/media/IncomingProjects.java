package dev.tipstroke.media;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.ClipData;
import android.net.Uri;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayDeque;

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
                } catch (ProjectTooLarge e) {
                    result.error("open_project", "Project exceeds the 2 GiB limit.", null);
                } catch (IOException | RuntimeException e) {
                    result.error("open_project", "Could not open the attachment. Save a copy to Files, then choose Import → TipStroke project.", null);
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
        ClipData clip = intent.getClipData();
        if (uri == null && clip != null && clip.getItemCount() == 1) {
            uri = clip.getItemAt(0).getUri();
        }
        if (uri == null || !"content".equals(uri.getScheme())) return;
        // Don't re-import on activity recreation.
        intent.setAction(Intent.ACTION_MAIN);
        intent.setData(null);
        intent.removeExtra(Intent.EXTRA_STREAM);
        pending.add(uri);
        channel.invokeMethod("available", null);
    }

    private static final class ProjectTooLarge extends IOException {}

    private String stage(Uri uri) throws IOException {
        ContentResolver resolver = context.getContentResolver();
        // Providers can rename projects or deny metadata queries while still
        // granting read access. The shared importer validates the archive.
        File file = File.createTempFile("incoming-", ".tipstroke", context.getCacheDir());
        try (InputStream input = resolver.openInputStream(uri);
             FileOutputStream output = new FileOutputStream(file)) {
            if (input == null) throw new IOException("Missing attachment");
            byte[] buffer = new byte[65536];
            long size = 0;
            for (int n; (n = input.read(buffer)) != -1;) {
                size += n;
                if (size > (2L << 30)) throw new ProjectTooLarge();
                output.write(buffer, 0, n);
            }
            return file.getPath();
        } catch (IOException | RuntimeException e) {
            file.delete();
            throw e;
        }
    }
}
