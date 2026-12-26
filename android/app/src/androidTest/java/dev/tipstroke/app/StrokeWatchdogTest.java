package dev.tipstroke.app;

import android.app.Instrumentation;
import android.app.UiAutomation;
import android.content.Context;
import android.content.Intent;
import android.graphics.Rect;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.accessibility.AccessibilityNodeInfo;

import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Assume;
import org.junit.Test;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.Assert.*;

/** Explicitly enabled on a disposable emulator only. No artwork or coordinates logged. */
public class StrokeWatchdogTest {
    private UiAutomation ui;
    private static final String TAG = "StrokeWatchdog";

    private AccessibilityNodeInfo find(AccessibilityNodeInfo node, String label) {
        if (node == null) return null;
        String text = node.getText() + "\n" + node.getContentDescription() + "\n" + node.getTooltipText();
        if (node.isVisibleToUser() &&
                (label == null ? node.isScrollable() : text.contains(label)) &&
                (!"Flat Bristle".equals(label) || text.contains("moves"))) return node;
        for (int i = 0; i < node.getChildCount(); ++i) {
            AccessibilityNodeInfo found = find(node.getChild(i), label);
            if (found != null) return found;
        }
        return null;
    }

    private void waitFor(String label, boolean click) {
        Log.i(TAG, "Waiting for " + label);
        for (int i = 0; i < (label.equals("Flat Bristle") ? 200 : 80); i++) {
            SystemClock.sleep(250);
            AccessibilityNodeInfo root = ui.getRootInActiveWindow();
            if (root != null && i % 12 == 0) {
                Log.i(TAG, "Window " + root.getPackageName() + " class " + root.getClassName());
            }
            AccessibilityNodeInfo node = find(root, label);
            if (node != null && (!label.equals("Undo") || node.isEnabled())) {
                if (!click) return;
                if ((label.equals("Viewport") || label.equals("Brush rendering")) && node.isClickable()
                        && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                    SystemClock.sleep(450);
                    return;
                }
                // A Flutter tooltip can be on an inner semantics node.
                // Use a real tap at the visible target after route transitions.
                Rect area = new Rect();
                node.getBoundsInScreen(area);
                if (!area.isEmpty()) {
                    SystemClock.sleep(350);
                    long down = SystemClock.uptimeMillis();
                    for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
                        MotionEvent tap = MotionEvent.obtain(down, SystemClock.uptimeMillis(),
                            action, area.exactCenterX(), area.exactCenterY(), 0);
                        tap.setSource(InputDevice.SOURCE_TOUCHSCREEN);
                        try { assertTrue(ui.injectInputEvent(tap, true)); } finally { tap.recycle(); }
                        SystemClock.sleep(45);
                    }
                    return;
                }
                while (node != null && !node.isClickable()) node = node.getParent();
                if (node != null && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return;
            }
            if ((label.equals("Viewport") || label.equals("Brush rendering") || label.equals("Flat Bristle")) && i % 4 == 3) {
                AccessibilityNodeInfo list = find(ui.getRootInActiveWindow(), null);
                if (list != null) list.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);
            }
        }
        StringBuilder nodes = new StringBuilder();
        collect(ui.getRootInActiveWindow(), nodes);
        Log.i(TAG, "Disposable fixture controls: " + nodes);
        fail("Missing editor control: " + label);
    }

    private void collect(AccessibilityNodeInfo node, StringBuilder nodes) {
        if (node == null || nodes.length() > 1400) return;
        if (node.getPackageName() != null && node.getPackageName().toString().equals("dev.tipstroke.app.debug")) {
            for (CharSequence s : new CharSequence[]{node.getViewIdResourceName(), node.getContentDescription(), node.getTooltipText()}) {
                if (s != null && s.length() > 0) nodes.append(s.subSequence(0, Math.min(55, s.length()))).append(" | ");
            }
        }
        for (int i = 0; i < node.getChildCount(); ++i) collect(node.getChild(i), nodes);
    }

    @Test public void viewportBurst() throws Exception {
        Instrumentation test = InstrumentationRegistry.getInstrumentation();
        Assume.assumeTrue("true".equals(InstrumentationRegistry.getArguments().getString("disposable")));
        Context context = test.getTargetContext();
        Path dir = context.getFilesDir().toPath().resolve("flutter-ink-lab");
        Files.createDirectories(dir);
        Path brushes = dir.resolve("brushes.json"), presets = dir.resolve("canvas-presets.json");
        byte[] oldBrushes = Files.exists(brushes) ? Files.readAllBytes(brushes) : null;
        byte[] oldPresets = Files.exists(presets) ? Files.readAllBytes(presets) : null;
        try {
            // Match the supported setting that keeps system navigation visible.
            // Fresh emulators can otherwise show Android's immersive tutorial
            // above the editor, taking over its accessibility window.
            Files.write(brushes, ("{\"gestures\":{\"focusedDrawing\":false}," +
                "\"penId\":\"paint-flat-bristle-v1\",\"presets\":" +
                "{\"paint-flat-bristle-v1\":{\"size\":512}},\"tipAdjustments\":{\"screenSize\":false}}").getBytes());
            Files.write(presets, ("{\"default\":\"Watchdog\",\"custom\":" +
                "[{\"name\":\"Watchdog\",\"width\":1536,\"height\":1536}]}").getBytes());
            ui = test.getUiAutomation();
            android.accessibilityservice.AccessibilityServiceInfo info = ui.getServiceInfo();
            info.flags |= android.accessibilityservice.AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS |
                    android.accessibilityservice.AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
            ui.setServiceInfo(info);
            test.startActivitySync(new Intent(context, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            waitFor("New drawing", true);
            waitFor("1536 × 1536", false);
            waitFor("Create", true);
            waitFor("Canvas actions", false);
            // Brush preferences are loaded on a separate isolate.
            SystemClock.sleep(2000);
            waitFor("Canvas actions", true);
            waitFor("Brush rendering", true);
            waitFor("Viewport", true);
            waitFor("Canvas actions", false);
            SystemClock.sleep(700);
            Rect bounds = new Rect();
            ui.getRootInActiveWindow().getBoundsInScreen(bounds);
            measure(bounds);
        } finally {
            if (oldBrushes == null) Files.deleteIfExists(brushes); else Files.write(brushes, oldBrushes);
            if (oldPresets == null) Files.deleteIfExists(presets); else Files.write(presets, oldPresets);
        }
    }

    private void pinch(Rect bounds) {
        long down = SystemClock.uptimeMillis();
        MotionEvent.PointerProperties[] ids = new MotionEvent.PointerProperties[2];
        MotionEvent.PointerCoords[] points = new MotionEvent.PointerCoords[2];
        for (int i = 0; i < 2; i++) {
            ids[i] = new MotionEvent.PointerProperties();
            ids[i].id = i;
            ids[i].toolType = MotionEvent.TOOL_TYPE_FINGER;
            points[i] = new MotionEvent.PointerCoords();
            points[i].pressure = 1;
        }
        int second = 1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT;
        for (int i = 0; i < 10; i++) {
            int action = i == 0 ? MotionEvent.ACTION_DOWN : i == 1 ? MotionEvent.ACTION_POINTER_DOWN | second :
                i == 8 ? MotionEvent.ACTION_POINTER_UP | second : i == 9 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE;
            for (int j = 0; j < 2; j++) {
                points[j].x = bounds.centerX() + (2 * j - 1) * (42 + 12 * i);
                points[j].y = bounds.centerY() + i * 5;
            }
            MotionEvent e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                i == 0 || i == 9 ? 1 : 2, ids, points, 0, 0, 1, 1, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
            try { assertTrue(ui.injectInputEvent(e, false)); } finally { e.recycle(); }
            SystemClock.sleep(16);
        }
    }

    private void measure(Rect bounds) throws InterruptedException {
        // A single outstanding heartbeat sees main-Looper stalls even when Android
        // suppresses ANR dialogs during instrumentation. No blocking input injection.
        Handler main = new Handler(Looper.getMainLooper());
        AtomicLong gap = new AtomicLong();
        AtomicLong last = new AtomicLong(SystemClock.uptimeMillis());
        Runnable pulse = new Runnable() {
            @Override public void run() {
                long now = SystemClock.uptimeMillis();
                gap.accumulateAndGet(now - last.getAndSet(now), Math::max);
                main.postDelayed(this, 50);
            }
        };
        main.post(pulse);
        long start = SystemClock.uptimeMillis();
        try {
            for (int stroke = 0; stroke < 8; stroke++) {
                long down = SystemClock.uptimeMillis();
                for (int i = 0; i <= 30; i++) {
                    int action = i == 0 ? MotionEvent.ACTION_DOWN :
                        i == 30 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE;
                    MotionEvent.PointerProperties pen = new MotionEvent.PointerProperties();
                    pen.toolType = MotionEvent.TOOL_TYPE_STYLUS;
                    pen.id = 0;
                    MotionEvent.PointerCoords p = new MotionEvent.PointerCoords();
                    float side = Math.min(bounds.width(), bounds.height());
                    p.x = bounds.centerX() + side * (i / 50f - .30f);
                    p.y = bounds.centerY() + side * ((stroke - 3.5f) / 18 + .08f * (float) Math.sin(i * .55));
                    p.pressure = action == MotionEvent.ACTION_UP ? 0 : .85f;
                    MotionEvent e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, 1,
                        new MotionEvent.PointerProperties[]{pen}, new MotionEvent.PointerCoords[]{p},
                        0, 0, 1, 1, 0, 0, InputDevice.SOURCE_STYLUS, 0);
                    try { assertTrue(ui.injectInputEvent(e, false)); } finally { e.recycle(); }
                    SystemClock.sleep(16);
                }
            }
            // Navigation must keep working while lifted stylus ink drains.
            pinch(bounds);
            waitFor("Undo", false);
            waitFor("Canvas actions", true);
            waitFor("Brush rendering", true);
            // Verify actual committed work from the selected mode's result.
            // The horizontal tip strip may be clipped on compact screens.
            waitFor("Flat Bristle", false);
            AccessibilityNodeInfo result = find(ui.getRootInActiveWindow(), "Flat Bristle");
            assertNotNull(result);
            String summary = result.getText() + " " + result.getContentDescription();
            Log.i(TAG, "Last mode result " + summary);
            assertTrue("Not the seeded 512 px Viewport trial: " + summary,
                summary.contains("Viewport") && summary.contains("512 px") && summary.contains("moves"));
            ui.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
            SystemClock.sleep(1000);
            CountDownLatch end = new CountDownLatch(1);
            main.post(end::countDown);
            assertTrue("Main Looper did not respond after drawing", end.await(5, TimeUnit.SECONDS));
        } finally {
            main.removeCallbacks(pulse);
            gap.accumulateAndGet(SystemClock.uptimeMillis() - last.get(), Math::max);
            Log.i(TAG, "Viewport 512px Flat Bristle 8x31 stylus target, elapsedMs=" +
                (SystemClock.uptimeMillis() - start) + " maxMainPulseGapMs=" + gap.get());
        }
        assertTrue("Main heartbeat missing or blocked for >=5s", gap.get() > 0 && gap.get() < 5000);
    }
}
