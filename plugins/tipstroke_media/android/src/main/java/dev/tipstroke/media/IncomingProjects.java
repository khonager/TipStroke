package dev.tipstroke.media;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.ClipData;
import android.net.Uri;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.BufferedInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayDeque;

final class IncomingProjects {
    private final Context context;
    private final MethodChannel channel;
    private static final class Attachment {
        final Uri uri;
        final boolean brush;
        Attachment(Uri uri, String mime) {
            this.uri = uri;
            brush = "application/json".equals(mime) || "application/vnd.tipstroke.brush".equals(mime)
                    || "application/vnd.tipstroke.brushpack".equals(mime);
        }
    }

    private final ArrayDeque<Attachment> pending = new ArrayDeque<>();

    IncomingProjects(Context context, BinaryMessenger messenger) {
        this.context = context;
        channel = new MethodChannel(messenger, "dev.tipstroke/incoming-projects");
        channel.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("take")) {
                result.notImplemented();
                return;
            }
            Attachment item = pending.poll();
            if (item == null) {
                result.success(null);
                return;
            }
            if (!pending.isEmpty()) channel.invokeMethod("available", null);
            new Thread(() -> {
                try {
                    result.success(stage(item));
                } catch (BrushTooLarge e) {
                    result.error("open_tip", "Tip pack exceeds 32 MB.", null);
                } catch (ProjectTooLarge e) {
                    result.error("open_project", "Project exceeds the 2 GiB limit.", null);
                } catch (IOException | RuntimeException e) {
                    result.error("open_project", "Could not read the attachment. Check its access in Files and open it again.", null);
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
        Attachment item = new Attachment(uri, intent.getType());
        intent.setAction(Intent.ACTION_MAIN);
        intent.setData(null);
        intent.removeExtra(Intent.EXTRA_STREAM);
        intent.setClipData(null);
        pending.add(item);
        channel.invokeMethod("available", null);
    }

    private static final class ProjectTooLarge extends IOException {}

    private static final class BrushTooLarge extends IOException {}

    private String stage(Attachment item) throws IOException {
        ContentResolver resolver = context.getContentResolver();
        // Never derive a local path from provider metadata. Native projects are
        // ZIPs. Generic binary streams can also contain a renamed JSON brush.
        File file = null;
        try (InputStream raw = resolver.openInputStream(item.uri)) {
            if (raw == null) throw new IOException("Missing attachment");
            BufferedInputStream input = new BufferedInputStream(raw);
            input.mark(4);
            boolean project = !item.brush && input.read() == 'P' && input.read() == 'K'
                    && input.read() == 3 && input.read() == 4;
            input.reset();
            file = File.createTempFile("incoming-", project ? ".tipstroke" : ".tipbrush", context.getCacheDir());
            try (FileOutputStream output = new FileOutputStream(file)) {
                byte[] buffer = new byte[65536];
                long size = 0;
                for (int n; (n = input.read(buffer)) != -1;) {
                    if (n == 0) throw new IOException("No data");
                    size += n;
                    if (!project && size > (32L << 20)) throw new BrushTooLarge();
                    if (size > (2L << 30)) throw new ProjectTooLarge();
                    output.write(buffer, 0, n);
                }
            }
            return file.getPath();
        } catch (IOException | RuntimeException e) {
            if (file != null) file.delete();
            throw e;
        }
    }
}
