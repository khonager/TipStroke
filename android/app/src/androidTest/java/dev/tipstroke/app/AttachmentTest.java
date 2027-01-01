package dev.tipstroke.app;

import android.app.UiAutomation;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Assume;
import org.junit.Test;

import java.io.File;
import java.nio.file.Files;
import java.util.Arrays;
import static org.junit.Assert.*;

/** Only run against the disposable emulator. Never exercise an installed user library. */
public final class AttachmentTest {
    private UiAutomation ui;
    private Context app;

    private AccessibilityNodeInfo find(AccessibilityNodeInfo node, String label) {
        if (node == null) return null;
        if (node.isVisibleToUser() && (label.contentEquals(String.valueOf(node.getText()))
                || label.contentEquals(String.valueOf(node.getContentDescription())))) return node;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo hit = find(node.getChild(i), label);
            if (hit != null) return hit;
        }
        return null;
    }

    private void control(String label, boolean click) {
        for (int i = 0; i < 100; i++) {
            SystemClock.sleep(200);
            AccessibilityNodeInfo node = find(ui.getRootInActiveWindow(), label);
            if (node == null) continue;
            if (!click) return;
            if (node.isEnabled() && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                SystemClock.sleep(650);
                return;
            }
        }
        fail("Missing attachment control: " + label);
    }

    private Intent open(String name, String type, boolean share) {
        Uri uri = new Uri.Builder().scheme("content").authority(app.getPackageName() + ".flutter.share_provider")
                .appendPath("cache").appendPath(name).build();
        Intent intent = new Intent(share ? Intent.ACTION_SEND : Intent.ACTION_VIEW)
                .setPackage(app.getPackageName())
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_GRANT_READ_URI_PERMISSION);
        if (share) {
            intent.setType(type).putExtra(Intent.EXTRA_STREAM, uri);
            intent.setClipData(ClipData.newRawUri("Attachment", uri));
        } else {
            intent.setDataAndType(uri, type);
        }
        return intent;
    }

    private boolean resolves(Intent intent) {
        return !app.getPackageManager().queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY).isEmpty();
    }

    @Test public void tips() throws Exception {
        Assume.assumeTrue("true".equals(InstrumentationRegistry.getArguments().getString("disposable")));
        app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        ui = InstrumentationRegistry.getInstrumentation().getUiAutomation();
        File cache = new File(app.getCacheDir(), "share_plus");
        byte[] pack = Files.readAllBytes(new File(cache, "synthetic.bin").toPath());
        File shelf = new File(app.getFilesDir(), "flutter-ink-lab/brushes.json");
        byte[] before = shelf.exists() ? Files.readAllBytes(shelf.toPath()) : null;
        String name = "Brushes (3).tipbrushpack (1).json";
        Files.write(new File(cache, name).toPath(), pack);
        assertFalse(resolves(open(name, "text/plain", false)));
        for (String mime : new String[]{"application/vnd.tipstroke.brush", "application/vnd.tipstroke.brushpack",
                "application/vnd.tipstroke", "application/octet-stream", "application/json"}) {
            assertTrue(resolves(open(name, mime, false)));
            assertTrue(resolves(open(name, mime, true)));
        }
        app.startActivity(open(name, "application/json", false));
        control("Split tip", false);
        control("Cancel", true);
        assertArrayEquals(before, shelf.exists() ? Files.readAllBytes(shelf.toPath()) : null);

        Files.write(new File(cache, "Paint.tipbrushpack.json").toPath(), pack);
        app.startActivity(open("Paint.tipbrushpack.json", "application/json", true));
        control("Import tip?", false);
        control("Import", true);
        byte[] after = null;
        for (int i = 0; i < 100; i++) {
            SystemClock.sleep(200);
            if (shelf.exists() && !Arrays.equals(before, Files.readAllBytes(shelf.toPath()))) {
                after = Files.readAllBytes(shelf.toPath());
                break;
            }
        }
        assertNotNull(after);
        assertTrue(new org.json.JSONObject(new String(after, java.nio.charset.StandardCharsets.UTF_8))
                .getJSONObject("categories").has("My screen tones"));
        Files.write(new File(cache, "1289").toPath(), new byte[]{123,125});
        app.startActivity(open("1289", "application/json", false));
        control("This attachment is not a valid TipStroke tip or pack.", false);
        assertArrayEquals(after, Files.readAllBytes(shelf.toPath()));

        File projects = new File(app.getFilesDir(), "flutter-ink-lab/projects");
        java.io.FileFilter published = f -> !f.isHidden() && new File(f, "sketch.bin").isFile();
        int count = projects.listFiles(published).length;
        app.startActivity(open("second.bin", "application/vnd.tipstroke", false));
        for (int i = 0; i < 100 && projects.listFiles(published).length == count; ++i) {
            SystemClock.sleep(200);
        }
        assertEquals(count + 1, projects.listFiles(published).length);
    }
}
