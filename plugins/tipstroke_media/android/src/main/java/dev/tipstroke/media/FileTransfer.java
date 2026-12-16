package dev.tipstroke.media;

import android.app.Activity;
import android.content.ClipData;
import android.database.Cursor;
import android.net.Uri;
import android.provider.OpenableColumns;
import android.view.DragAndDropPermissions;
import android.view.DragEvent;
import android.view.View;
import android.webkit.MimeTypeMap;
import android.widget.ImageView;
import androidx.core.content.FileProvider;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.io.*;
import java.util.ArrayList;
import java.util.UUID;

final class FileTransfer {
    private final Activity host;
    private final MethodChannel channel;

    FileTransfer(Activity activity, BinaryMessenger messenger) {
        host = activity;
        channel = new MethodChannel(messenger, "dev.tipstroke/files");
        View view = host.getWindow().getDecorView();
        view.setOnDragListener((v, event) -> {
            if (event.getLocalState() == this) return false;
            if (event.getAction() == DragEvent.ACTION_DRAG_STARTED)
                return !event.getClipDescription().hasMimeType("text/plain") ||
                    event.getClipDescription().getMimeTypeCount() > 1;
            if (event.getAction() != DragEvent.ACTION_DROP) return true;
            ClipData data = event.getClipData();
            if (data == null || data.getItemCount() > 64) return false;
            DragAndDropPermissions permission = host.requestDragAndDropPermissions(event);
            new Thread(() -> receive(data, permission), "TipStroke drop").start();
            return true;
        });
        channel.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("drag")) { result.notImplemented(); return; }
            try {
                File file = new File((String) call.argument("path"));
                Uri uri = FileProvider.getUriForFile(host, host.getPackageName()+".tipstroke.drag", file);
                ClipData data = new ClipData(file.getName(), new String[]{(String) call.argument("mime")}, new ClipData.Item(uri));
                ImageView icon = new ImageView(host);
                icon.setImageResource(android.R.drawable.ic_menu_share);
                int side = (int)(64 * host.getResources().getDisplayMetrics().density);
                icon.layout(0, 0, side, side);
                result.success(view.startDragAndDrop(data, new View.DragShadowBuilder(icon), this,
                        View.DRAG_FLAG_GLOBAL | View.DRAG_FLAG_GLOBAL_URI_READ));
            } catch (RuntimeException e) {
                result.error("drag", "Cannot start drag", null);
            }
        });
    }

    private void receive(ClipData data, DragAndDropPermissions permission) {
        ArrayList<String> paths = new ArrayList<>();
        boolean success = false;
        try {
            long remaining = 2L << 30;
            for (int i = 0; i < data.getItemCount(); i++) {
                Uri uri = data.getItemAt(i).getUri();
                if (uri == null || !"content".equals(uri.getScheme())) continue;
                String name = null;
                try (Cursor c = host.getContentResolver().query(uri,
                        new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
                    if (c != null && c.moveToFirst()) name = c.getString(0);
                }
                if (name == null || !name.contains(".")) {
                    String mime = host.getContentResolver().getType(uri);
                    String ext = "application/vnd.tipstroke".equals(mime) ? "tipstroke" :
                            MimeTypeMap.getSingleton().getExtensionFromMimeType(mime);
                    name = "Imported." + ext;
                }
                File dir = new File(host.getCacheDir(), "drop-" + UUID.randomUUID());
                if (name.equals(".") || name.equals("..") || !dir.mkdir()) throw new IOException();
                File out = new File(dir, name.replace('/', '_'));
                paths.add(out.getPath());
                try (InputStream input = host.getContentResolver().openInputStream(uri);
                     FileOutputStream output = new FileOutputStream(out)) {
                    if (input == null) throw new IOException();
                    byte[] buffer = new byte[65536];
                    for (int n; (n = input.read(buffer)) != -1;) {
                        remaining -= n;
                        if (remaining < 0) throw new IOException();
                        output.write(buffer, 0, n);
                    }
                }
            }
            success = !paths.isEmpty();
        } catch (IOException | RuntimeException ignored) {
            // Report one failure without importing a truncated file.
        } finally {
            final String method = success ? "drop" : "failed";
            host.runOnUiThread(() -> {
                if (permission != null) permission.release();
                channel.invokeMethod(method, paths, new MethodChannel.Result() {
                    public void success(Object value) { cleanup(); }
                    public void error(String code, String message, Object details) { cleanup(); }
                    public void notImplemented() { cleanup(); }
                    private void cleanup() {
                        new Thread(() -> {
                            for (String path : paths) {
                                File file = new File(path);
                                file.delete();
                                file.getParentFile().delete();
                            }
                        }).start();
                    }
                });
            });
        }
    }
}
