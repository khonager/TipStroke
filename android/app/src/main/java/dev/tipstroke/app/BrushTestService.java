package dev.tipstroke.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.util.Log;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;

/** Keeps the existing Dart worker alive during a user-started batch. All
 * coordination runs on the main looper. No second renderer or Flutter engine. */
public final class BrushTestService extends Service {
    private static final String CHANNEL = "tipstroke.brush.tests";
    private static final int NOTICE = 4072;
    private static final String STOP = "dev.tipstroke.STOP_BRUSH_TEST";
    private static Host pending;

    public static final class Host {
        private final MethodChannel channel;
        private final Context app;
        private BrushTestService service;
        private MethodChannel.Result starting;
        private int total;

        public Host(Context context, BinaryMessenger messenger) {
            app = context.getApplicationContext();
            channel = new MethodChannel(messenger, "dev.tipstroke/brush-test");
            channel.setMethodCallHandler((call, reply) -> {
                switch (call.method) {
                    case "inkTraceStart":
                    case "inkTraceEnd":
                        boolean enabled = Build.VERSION.SDK_INT >= 29 && android.os.Trace.isEnabled();
                        if (enabled) {
                            android.os.Trace.beginSection("TipStroke/" + call.method);
                            android.os.Trace.endSection();
                        }
                        reply.success(enabled);
                        break;
                    case "thermal":
                        if (Build.VERSION.SDK_INT < 29) {
                            reply.success(null);
                        } else {
                            PowerManager power = app.getSystemService(PowerManager.class);
                            reply.success(power == null ? null : power.getCurrentThermalStatus());
                        }
                        break;
                    case "start":
                        if (pending != null || service != null) {
                            reply.success(false);
                            return;
                        }
                        total = ((Number) call.arguments).intValue();
                        pending = this;
                        starting = reply;
                        try {
                            Intent start = new Intent(app, BrushTestService.class);
                            if (app.startForegroundService(start) == null) answer(false);
                        } catch (RuntimeException error) {
                            Log.w(CHANNEL, "Could not start background test", error);
                            answer(false);
                        }
                        break;
                    case "progress":
                        if (service != null) service.progress(((Number) call.arguments).intValue());
                        reply.success(null);
                        break;
                    case "finish":
                        if (service != null) service.end(false);
                        reply.success(null);
                        break;
                    default:
                        reply.notImplemented();
                }
            });
        }

        private void answer(boolean running) {
            if (pending == this) pending = null;
            MethodChannel.Result reply = starting;
            starting = null;
            if (reply != null) reply.success(running);
        }

        public void detach() {
            if (pending == this) answer(false);
            if (service != null) service.end(false);
            channel.setMethodCallHandler(null);
        }
    }

    private Host host;
    private PowerManager.WakeLock cpu;
    private long updated;
    private final Handler timer = new Handler(Looper.getMainLooper());
    private final Runnable stalled = () -> end(true);

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && STOP.equals(intent.getAction())) {
            end(true);
            return START_NOT_STICKY;
        }
        host = pending;
        if (host == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        try {
            getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(CHANNEL, "Tip performance", NotificationManager.IMPORTANCE_LOW));
            startForeground(NOTICE, notification(0));
            cpu = getSystemService(PowerManager.class).newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK, "TipStroke:BrushTest");
            cpu.setReferenceCounted(false);
            heartbeat();
            updated = SystemClock.elapsedRealtime();
            host.service = this;
            host.answer(true);
        } catch (RuntimeException error) {
            Log.w(CHANNEL, "Background test unavailable", error);
            host.answer(false);
            end(false);
        }
        return START_NOT_STICKY;
    }

    private Notification notification(int completed) {
        PendingIntent stop = PendingIntent.getService(this, 0,
            new Intent(this, BrushTestService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
        Intent open = getPackageManager().getLaunchIntentForPackage(getPackageName());
        Notification.Builder builder = new Notification.Builder(this, CHANNEL)
            .setContentTitle("Testing tips")
            .setContentText(completed + " of " + host.total + " sizes")
            .setSmallIcon(R.drawable.brush_test_status)
            .setProgress(host.total, completed, false)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .addAction(new Notification.Action.Builder(null, "Stop", stop).build());
        if (open != null) {
            builder.setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE));
        }
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        }
        return builder.build();
    }

    // Only keep the CPU awake while trials are completing. This also covers
    // unexpected engine termination without keeping the display illuminated.
    private void heartbeat() {
        cpu.acquire(120000L);
        timer.removeCallbacks(stalled);
        timer.postDelayed(stalled, 90000L);
    }

    private void progress(int completed) {
        heartbeat();
        long now = SystemClock.elapsedRealtime();
        if (now - updated >= 1000) {
            updated = now;
            startForeground(NOTICE, notification(completed));
        }
    }

    private void release(boolean cancel) {
        timer.removeCallbacks(stalled);
        if (cpu != null && cpu.isHeld()) cpu.release();
        cpu = null;
        if (host != null) {
            host.service = null;
            if (cancel) host.channel.invokeMethod("stop", null);
            host = null;
        }
    }

    private void end(boolean cancel) {
        release(cancel);
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override public void onDestroy() {
        release(true);
        super.onDestroy();
    }
}
