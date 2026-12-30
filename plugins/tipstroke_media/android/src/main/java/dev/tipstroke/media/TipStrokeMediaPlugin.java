package dev.tipstroke.media;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.KeyguardManager;
import android.view.Window;
import android.view.WindowManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.CancellationSignal;
import android.content.ContentResolver;
import android.content.BroadcastReceiver;
import android.content.Intent;
import android.os.Bundle;
import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.os.Build;
import android.content.ContentProviderOperation;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;
import android.graphics.Bitmap;
import android.media.MediaMetadataRetriever;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.os.Handler;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.util.HashMap;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry.ActivityResultListener;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;

/** The platform decodes one requested video frame at a time, off the UI thread. */
public final class TipStrokeMediaPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware, ActivityResultListener, io.flutter.plugin.common.PluginRegistry.RequestPermissionsResultListener {
    private MethodChannel channel;
    private MethodChannel.Result recoveryPermission;
    private String recoveryToken;
    @Override public boolean onRequestPermissionsResult(int code, String[] permissions, int[] grants) {
        if (code != VaultResetNotice.PERMISSION || recoveryPermission == null) return false;
        MethodChannel.Result result = recoveryPermission;
        recoveryPermission = null;
        if (grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED) {
            VaultResetNotice.post(context, recoveryToken, result);
        } else {
            result.error("notifications", "Allow notifications to start the 24-hour reset.", null);
        }
        recoveryToken = null;
        return true;
    }
    private long canvasLayerBytes;
    private ContentResolver resolver;
    private Context context;
    private ExecutorService worker;
    private final Handler ui = new Handler(Looper.getMainLooper());

    private static final int EXPORT_DOCUMENT = 0x5453;
    private ActivityPluginBinding activity;
    private MethodChannel.Result pendingExport;
    private File exportSource;
    private Long verifyExportBytes;
    private CancellationSignal vaultPrompt;
    private boolean vaultActive, addedSecureFlag;

    private void protectVaultWindow(boolean active) {
        if (activity == null) return;
        Window window = activity.getActivity().getWindow();
        int secure = WindowManager.LayoutParams.FLAG_SECURE;
        if (active && (window.getAttributes().flags & secure) == 0) {
            window.addFlags(secure);
            addedSecureFlag = true;
        } else if (!active && addedSecureFlag) {
            window.clearFlags(secure);
            addedSecureFlag = false;
        }
    }

    @Override public void onAttachedToActivity(ActivityPluginBinding binding) {
        activity = binding;
        protectVaultWindow(vaultActive);
        binding.addActivityResultListener(this);
        binding.addRequestPermissionsResultListener(this);
    }

    @Override public void onDetachedFromActivityForConfigChanges() {
        protectVaultWindow(false);
        if (vaultPrompt != null) vaultPrompt.cancel();
        if (activity != null) {
            activity.removeActivityResultListener(this);
            activity.removeRequestPermissionsResultListener(this);
        }
        activity = null;
    }

    @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding binding) {
        onAttachedToActivity(binding);
    }

    @Override public void onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges();
        vaultActive = false;
        if (recoveryPermission != null) recoveryPermission.error("cancelled", "Recovery request interrupted.", null);
        recoveryPermission = null;
        recoveryToken = null;
        if (pendingExport != null) pendingExport.success(false);
        pendingExport = null;
        exportSource = null;
    }

    @Override public boolean onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != EXPORT_DOCUMENT || pendingExport == null) return false;
        MethodChannel.Result result = pendingExport;
        File source = exportSource;
        Long expected = verifyExportBytes;
        pendingExport = null;
        exportSource = null;
        Uri uri = data == null ? null : data.getData();
        if (resultCode != Activity.RESULT_OK) {
            result.success(false);
            return true;
        }
        if (uri == null) {
            result.error("export_file", "The picker returned no document.", null);
            return true;
        }
        worker.execute(() -> {
            try {
                AndroidDocument document = new AndroidDocument(resolver, uri);
                if (expected != null) {
                    long size = VerifiedDocument.copy(source, expected, document);
                    if (size >= 0 && size != expected.longValue()) {
                        Map<String, Object> receipt = new HashMap<>();
                        receipt.put("verifiedBytes", expected);
                        receipt.put("reportedBytes", size);
                        ui.post(() -> result.success(receipt));
                        return;
                    }
                } else {
                    // Large artwork and video exports still stream only once.
                    VerifiedDocument.write(source, source.length(), document);
                }
            } catch (Exception e) {
                ui.post(() -> result.error("export_file", e.getMessage(), null));
                return;
            }
            ui.post(() -> result.success(true));
        });
        return true;
    }

    @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "dev.tipstroke/media");
        ActivityManager manager = binding.getApplicationContext().getSystemService(ActivityManager.class);
        canvasLayerBytes = (manager == null ? 256L : manager.getMemoryClass()) * 1024 * 1024 / 8;
        context = binding.getApplicationContext();
        resolver = context.getContentResolver();
        worker = Executors.newSingleThreadExecutor();
        channel.setMethodCallHandler(this);
    }

    @Override public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        worker.shutdown();
    }

    @Override public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        if (call.method.startsWith("vaultReset")) {
            if (!(call.arguments instanceof String)) { result.error("argument", "Missing recovery ID.", null); return; }
            String token = (String)call.arguments;
            switch (call.method) {
                case "vaultResetCheck":
                    result.success(VaultResetNotice.active(context, token) ? android.os.SystemClock.elapsedRealtime() : null);
                    return;
                case "vaultResetClear":
                    result.success(VaultResetNotice.clear(context, token));
                    return;
                case "vaultResetStart":
                    if (activity == null || recoveryPermission != null) {
                        result.error("unavailable", "Open TipStroke to request a reset.", null);
                    } else if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        recoveryToken = token;
                        recoveryPermission = result;
                        activity.getActivity().requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, VaultResetNotice.PERMISSION);
                    } else VaultResetNotice.post(context, token, result);
                    return;
                default: result.notImplemented(); return;
            }
        }
        if (call.method.equals("setVaultActive")) {
            vaultActive = Boolean.TRUE.equals(call.arguments);
            protectVaultWindow(vaultActive);
            result.success(null);
            return;
        }
        if (call.method.equals("authenticateVault")) {
            if (activity == null || vaultPrompt != null) {
                result.success(false);
                return;
            }
            Activity host = activity.getActivity();
            KeyguardManager keyguard = host.getSystemService(KeyguardManager.class);
            if (keyguard == null || !keyguard.isDeviceSecure()) {
                result.error("unavailable", "Set a device screen lock to use the vault.", null);
                return;
            }
            try {
                BiometricPrompt prompt = new BiometricPrompt.Builder(host)
                    .setTitle("Unlock TipStroke vault").setDeviceCredentialAllowed(true).build();
                CancellationSignal signal = new CancellationSignal();
                vaultPrompt = signal;
                prompt.authenticate(signal, host.getMainExecutor(), new BiometricPrompt.AuthenticationCallback() {
                    @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult auth) {
                        vaultPrompt = null;
                        result.success(!signal.isCanceled());
                    }
                    @Override public void onAuthenticationError(int code, CharSequence error) {
                        vaultPrompt = null;
                        if (code == BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED ||
                            code == BiometricPrompt.BIOMETRIC_ERROR_CANCELED) {
                            result.success(false);
                        } else {
                            result.error("authentication", error.toString(), null);
                        }
                    }
                });
            } catch (RuntimeException error) {
                vaultPrompt = null;
                result.error("authentication", error.getMessage(), null);
            }
            return;
        }
        if (call.method.equals("saveDownloadFromPath")) {
            String path = call.argument("path"), name = call.argument("name"), mime = call.argument("mime");
            Number expected = call.argument("verifyBytes");
            if (path == null || expected == null || expected.longValue() <= 0 || mime == null) {
                result.error("export_file", "Missing document or length.", null);
                return;
            }
            worker.execute(() -> {
                try {
                    AndroidDocument.Download doc = AndroidDocument.download(
                            resolver, new File(path), name, mime, expected.longValue());
                    Map<String, Object> receipt = new HashMap<>();
                    receipt.put("name", doc.name());
                    long bytes = doc.size();
                    if (bytes != expected.longValue()) throw new IOException("Unexpected download size.");
                    receipt.put("bytes", bytes);
                    ui.post(() -> result.success(receipt));
                } catch (Exception e) {
                    ui.post(() -> result.error("export_file", e.getMessage(), null));
                }
            });
            return;
        }
        if (call.method.equals("saveFileFromPath")) {
            if (activity == null || pendingExport != null) {
                result.error("export_file", "The document picker is unavailable.", null);
                return;
            }
            try {
                String path = call.argument("path"), name = call.argument("name"), mime = call.argument("mime");
                Number verify = call.argument("verifyBytes");
                verifyExportBytes = verify == null ? null : verify.longValue();
                exportSource = new File(path);
                pendingExport = result;
                Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(mime).putExtra(Intent.EXTRA_TITLE, name);
                activity.getActivity().startActivityForResult(intent, EXPORT_DOCUMENT);
            } catch (Exception e) {
                pendingExport = null;
                exportSource = null;
                result.error("export_file", e.getMessage(), null);
            }
            return;
        }
        if (call.method.equals("saveToLibrary") || call.method.equals("saveBatchToLibrary")) {
            worker.execute(() -> {
                try {
                    List<Map<String, String>> files;
                    if (call.method.equals("saveBatchToLibrary")) {
                        files = call.argument("files");
                    } else {
                        Map<String, String> file = new HashMap<>();
                        file.put("path", call.argument("path"));
                        file.put("name", call.argument("name"));
                        file.put("mime", call.argument("mime"));
                        files = Collections.singletonList(file);
                    }
                    saveToLibrary(files);
                    ui.post(() -> result.success(null));
                } catch (Exception e) {
                    ui.post(() -> result.error("save_media", e.getMessage(), null));
                }
            });
            return;
        }
        if (call.method.equals("readEditorLog") || call.method.equals("clearEditorLog") || call.method.equals("recordEditorError")) {
            Intent request = new Intent(call.method).setClassName(context.getPackageName(), "dev.tipstroke.app.FlutterDiagnosticsReceiver");
            String event = call.argument("event");
            if (event != null) request.putExtra("event", event);
            context.sendOrderedBroadcast(request, null, new BroadcastReceiver() {
                @Override public void onReceive(Context app, Intent completed) {
                    Bundle values = getResultExtras(false);
                    if (values != null && values.getBoolean("handled")) result.success(values.getString("report"));
                    else result.notImplemented();
                }
            }, ui, 0, null, null);
            return;
        }
        if (call.method.equals("diagnosticDevice")) {
            try {
                PackageInfo info = context.getPackageManager().getPackageInfo(context.getPackageName(), 0);
                result.success(Build.MODEL + " · Android " + Build.VERSION.RELEASE + " · "
                        + info.versionName + " (" + info.getLongVersionCode() + ")");
            } catch (PackageManager.NameNotFoundException e) {
                result.error("package_info", e.getMessage(), null);
            }
            return;
        }
        if (call.method.equals("canvasLayerBytes")) {
            result.success(canvasLayerBytes);
            return;
        }
        if (!call.method.equals("duration") && !call.method.equals("frame") &&
            !call.method.equals("videoInfo")) {
            result.notImplemented();
            return;
        }
        worker.execute(() -> {
            MediaMetadataRetriever source = new MediaMetadataRetriever();
            try {
                String path = call.argument("path");
                source.setDataSource(path);
                Object value;
                if (call.method.equals("duration")) {
                    value = Long.parseLong(source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION));
                } else {
                    int width = Integer.parseInt(source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH));
                    int height = Integer.parseInt(source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT));
                    String orientation = source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION);
                    int rotation = orientation == null ? 0 : Integer.parseInt(orientation);
                    if (rotation % 180 != 0) { int swap = width; width = height; height = swap; }
                    if (call.method.equals("videoInfo")) {
                        Map<String, Object> metadata = new HashMap<>();
                        metadata.put("width", width);
                        metadata.put("height", height);
                        long duration = Long.parseLong(source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION));
                        metadata.put("durationMs", duration);
                        String frames = source.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT);
                        if (duration > 0 && frames != null) {
                            try {
                                double fps = Long.parseLong(frames) * 1000.0 / duration;
                                if (fps > 0) metadata.put("frameRate", fps);
                            } catch (NumberFormatException ignored) {
                                // Some decoders provide dimensions and duration but no frame count.
                            }
                        }
                        value = metadata;
                    } else {
                        Number at = call.argument("ms"), edge = call.argument("maxEdge");
                        float scale = Math.min(1f, edge.intValue() / (float)Math.max(width, height));
                        int outWidth = Math.max(1, Math.round(width*scale)), outHeight = Math.max(1, Math.round(height*scale));
                        long requestedUs = Math.max(0, at.longValue()*1000);
                        Bitmap bitmap = source.getScaledFrameAtTime(requestedUs, MediaMetadataRetriever.OPTION_CLOSEST, outWidth, outHeight);
                        if (bitmap == null) {
                            long sampleUs = nearestVideoSample(path, requestedUs);
                            if (sampleUs >= 0) {
                                bitmap = source.getScaledFrameAtTime(sampleUs, MediaMetadataRetriever.OPTION_CLOSEST, outWidth, outHeight);
                            }
                        }
                        if (bitmap == null) throw new IllegalStateException("No image at requested time.");
                        try (ByteArrayOutputStream output = new ByteArrayOutputStream()) {
                            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
                                throw new IllegalStateException("Frame encoding failed.");
                            value = output.toByteArray();
                        } finally { bitmap.recycle(); }
                    }
                }
                ui.post(() -> result.success(value));
            } catch (Exception e) {
                ui.post(() -> result.error("decode", e.toString(), null));
            } finally {
                try { source.release(); } catch (Exception ignored) { }
            }
        });
    }
    // Container duration can include audio after the final video sample.
    // Retry at a real presentation timestamp without decoding the whole clip.
    private static long nearestVideoSample(String path, long requestedUs) throws IOException {
        MediaExtractor extractor = new MediaExtractor();
        try {
            extractor.setDataSource(path);
            for (int track = 0; track < extractor.getTrackCount(); track++) {
                MediaFormat format = extractor.getTrackFormat(track);
                String mime = format.getString(MediaFormat.KEY_MIME);
                if (mime == null || !mime.startsWith("video/")) continue;
                extractor.selectTrack(track);
                long seekUs = requestedUs;
                if (format.containsKey(MediaFormat.KEY_DURATION)) {
                    long durationUs = format.getLong(MediaFormat.KEY_DURATION);
                    if (durationUs > 0) seekUs = Math.min(requestedUs, durationUs - 1);
                }
                extractor.seekTo(seekUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC);
                long nearest = -1;
                for (long time = extractor.getSampleTime(); time >= 0; time = extractor.getSampleTime()) {
                    if (nearest < 0 || Math.abs(time - requestedUs) < Math.abs(nearest - requestedUs)) nearest = time;
                    if (time == requestedUs || (time > requestedUs && (extractor.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_SYNC) != 0)) break;
                    if (!extractor.advance()) break;
                }
                return nearest;
            }
            return -1;
        } finally {
            extractor.release();
        }
    }

    private void saveToLibrary(List<Map<String, String>> files) throws Exception {
        if (files == null || files.isEmpty()) throw new IOException("Missing media files.");
        List<Uri> staged = new ArrayList<>();
        boolean published = false;
        try {
            ArrayList<ContentProviderOperation> publish = new ArrayList<>();
            for (Map<String, String> file : files) {
                Uri entry = createPendingEntry(file.get("name"), file.get("mime"));
                staged.add(entry);
                try (OutputStream stream = resolver.openOutputStream(entry)) {
                    if (stream == null) throw new IOException("Gallery could not open this item.");
                    Files.copy(new File(file.get("path")).toPath(), stream);
                }
                publish.add(ContentProviderOperation.newUpdate(entry)
                        .withValue(MediaStore.MediaColumns.IS_PENDING, 0)
                        .withExpectedCount(1).build());
            }
            resolver.applyBatch(MediaStore.AUTHORITY, publish);
            published = true;
        } finally {
            if (!published) {
                for (Uri entry : staged) resolver.delete(entry, null, null);
            }
        }
    }

    private Uri createPendingEntry(String name, String mime) throws IOException {
        boolean video = "video/mp4".equals(mime);
        if (!video && (mime == null || !mime.startsWith("image/"))) {
            throw new IOException("Unsupported media format.");
        }
        Uri collection = video ? MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                               : MediaStore.Images.Media.EXTERNAL_CONTENT_URI;
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH,
                (video ? Environment.DIRECTORY_MOVIES : Environment.DIRECTORY_PICTURES) + "/TipStroke");
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri entry = resolver.insert(collection, values);
        if (entry == null) throw new IOException("Gallery could not create this item.");
        return entry;
    }
}
