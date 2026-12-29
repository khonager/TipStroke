package dev.tipstroke.media;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.SystemClock;
import io.flutter.plugin.common.MethodChannel;

public final class VaultResetNotice extends BroadcastReceiver {
    static final int PERMISSION = 27844;
    private static final String CHANNEL = "tipstroke-vault-recovery";
    private static final int NOTICE = 27845;
    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE);
    }
    static boolean clear(Context context, String token) {
        if (!token.equals(prefs(context).getString("request", null))) return false;
        if (!prefs(context).edit().remove("request").commit()) return false;
        context.getSystemService(NotificationManager.class).cancel(NOTICE);
        return true;
    }
    @Override public void onReceive(Context context, Intent intent) {
        if (Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            String token = prefs(context).getString("request", null);
            if (token != null) {
                try {
                    publish(context, token);
                } catch (RuntimeException error) {
                    clear(context, token);
                }
            }
            return;
        }
        Uri data = intent.getData();
        if (data != null && data.getLastPathSegment() != null) clear(context, data.getLastPathSegment());
    }
    static boolean active(Context context, String token) {
        return token.equals(prefs(context).getString("request", null));
    }
    private static void publish(Context context, String token) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        NotificationChannel channel = new NotificationChannel(CHANNEL, "Vault passcode recovery", NotificationManager.IMPORTANCE_DEFAULT);
        manager.createNotificationChannel(channel);
        if (!manager.areNotificationsEnabled() || manager.getNotificationChannel(CHANNEL).getImportance() == NotificationManager.IMPORTANCE_NONE) {
            throw new IllegalStateException("Enable vault recovery notifications in system settings to start the timer.");
        }
        Intent cancel = new Intent(context, VaultResetNotice.class)
                .setData(new Uri.Builder().scheme("tipstroke").authority("vault-reset").appendPath(token).build());
        PendingIntent action = PendingIntent.getBroadcast(context, NOTICE, cancel, PendingIntent.FLAG_IMMUTABLE);
        Notification notice = new Notification.Builder(context, CHANNEL)
                .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
                .setContentTitle("TipStroke vault passcode reset")
                .setContentText("A new passcode can be chosen after 24 hours. Cancel if this was unexpected.")
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setDeleteIntent(action).setOngoing(true).setOnlyAlertOnce(true)
                .addAction(new Notification.Action.Builder(null, "Cancel reset", action).build()).build();
        manager.notify(NOTICE, notice);
    }
    static void post(Context context, String token, MethodChannel.Result result) {
        if (!prefs(context).edit().putString("request", token).commit()) {
            result.error("storage", "Could not save the recovery request.", null);
            return;
        }
        try {
            publish(context, token);
            result.success(SystemClock.elapsedRealtime());
        } catch (RuntimeException error) {
            clear(context, token);
            result.error("notifications", "Could not post the recovery notification.", null);
        }
    }
}
