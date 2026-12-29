package dev.tipstroke.app;

import android.app.Instrumentation;
import android.app.UiAutomation;
import android.content.Context;
import android.content.Intent;
import android.graphics.Rect;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.os.Trace;
import android.util.Log;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.accessibility.AccessibilityNodeInfo;

import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Assume;
import org.junit.Test;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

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

    private AccessibilityNodeInfo waitFor(String label, boolean click) {
        Log.i(TAG, "Waiting for " + label);
        boolean resultWait = label.equals("Flat Bristle");
        long pickerAt = -1;
        String firstPending = "unknown";
        for (int i = 0; i < (resultWait ? 200 : 80); i++) {
            SystemClock.sleep(250);
            AccessibilityNodeInfo root = ui.getRootInActiveWindow();
            if (root != null && i % 12 == 0) {
                Log.i(TAG, "Window " + root.getPackageName() + " class " + root.getClassName());
            }
            if (resultWait) {
                // Sample the existing accessibility poll, never a second window.
                // A previous contact's result can still be listed while locked.
                boolean pending = find(root, "Finishing strokes") != null;
                if (pickerAt < 0 && (pending || find(root, "Run quick test") != null)) {
                    pickerAt = SystemClock.uptimeMillis();
                    firstPending = Boolean.toString(pending);
                }
                if (pending) continue;
            }
            AccessibilityNodeInfo node = find(root, label);
            if (node != null && (!label.equals("Undo") || node.isEnabled())) {
                if (resultWait) {
                    Log.i(TAG, "pickerObservedUptimeMs=" + pickerAt + " firstPending=" + firstPending
                        + " resultObservedUptimeMs=" + SystemClock.uptimeMillis());
                }
                if (!click) return node;
                if ((label.equals("Viewport") || label.equals("Brush rendering")) && node.isClickable()
                        && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                    SystemClock.sleep(450);
                    return node;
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
                    return node;
                }
                while (node != null && !node.isClickable()) node = node.getParent();
                if (node != null && node.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return node;
            }
            if ((label.equals("Viewport") || label.equals("Brush rendering") || resultWait) && i % 4 == 3) {
                AccessibilityNodeInfo list = find(ui.getRootInActiveWindow(), null);
                if (list != null) list.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);
            }
        }
        StringBuilder nodes = new StringBuilder();
        collect(ui.getRootInActiveWindow(), nodes);
        Log.i(TAG, "Disposable fixture controls: " + nodes);
        throw new AssertionError("Missing editor control: " + label);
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
            measure();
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

    // Trace sections are on the injector thread. Only the heartbeat runs on the
    // app main Looper. Its timestamps describe execution, not event delivery.
    private enum Phase { idle, flatBristle512, panPinch, menu, resultWait, closePicker }

    private static final class Heartbeat implements Runnable {
        final Handler main = new Handler(Looper.getMainLooper());
        private final long[] starts = new long[Phase.values().length];
        // 204 s at 50 ms per pulse, beyond the 120 s CI timeout.
        private final long[] ticks = new long[4096];
        private int count;
        private long last, maxGap;
        private boolean stopped;
        private Phase phase;

        Heartbeat() {
            begin(Phase.idle);
            last = starts[0];
            main.post(this);
        }

        void begin(Phase next) {
            if (phase != null) Trace.endSection();
            phase = next;
            starts[next.ordinal()] = SystemClock.uptimeMillis();
            Trace.beginSection("StrokeWatchdog/" + next);
        }

        @Override public synchronized void run() {
            if (stopped) return;
            long now = SystemClock.uptimeMillis();
            long gap = now - last;
            last = now;
            maxGap = Math.max(maxGap, gap);
            if (count < ticks.length) ticks[count++] = now;
            Trace.setCounter("StrokeWatchdog/looperGapMs", gap);
            main.postDelayed(this, 50);
        }

        long finish(int injected) {
            Trace.endSection();
            long end;
            synchronized (this) {
                stopped = true;
                main.removeCallbacks(this);
                end = SystemClock.uptimeMillis();
                // Retain the original watchdog's trailing wait on failure.
                maxGap = Math.max(maxGap, end - last);
            }
            // Report only observed intervals. A long stall counts in full in
            // every phase it overlaps, so a transition cannot hide its peak.
            long[] gaps = new long[count];
            for (Phase p : Phase.values()) {
                int i = p.ordinal();
                long from = starts[i], to = p == phase ? end : starts[i + 1];
                int n = 0;
                long peak = -1, peakAt = -1;
                for (int j = 1; j < count; j++) {
                    if (ticks[j] <= from || ticks[j - 1] >= to) continue;
                    long gap = ticks[j] - ticks[j - 1];
                    gaps[n++] = gap;
                    if (gap > peak) {
                        peak = gap;
                        peakAt = ticks[j - 1];
                    }
                }
                Arrays.sort(gaps, 0, n);
                Log.i(TAG, "phase=" + p + " startUptimeMs=" + from + " elapsedMs=" + (to - from)
                    + " observedGaps=" + n + " p95Ms=" + (n == 0 ? -1 : gaps[(95 * n - 1) / 100])
                    + " maxMs=" + peak + " maxStartUptimeMs=" + peakAt);
                if (p == phase) break;
            }
            long start = starts[Phase.flatBristle512.ordinal()];
            Log.i(TAG, "Viewport 512px Flat Bristle 8x31 stylus target, elapsedMs=" +
                (end - (start == 0 ? starts[0] : start)) + " maxMainPulseGapMs=" + maxGap +
                " injectedStylusEvents=" + injected + " tailMs=" + (end - last) +
                (count == ticks.length ? " phaseSamplesCapped" : ""));
            return maxGap;
        }
    }

    private void measure() throws InterruptedException {
        Heartbeat heartbeat = new Heartbeat();
        int injected = 0;
        long gap;
        try {
            SystemClock.sleep(700);
            Rect bounds = new Rect();
            ui.getRootInActiveWindow().getBoundsInScreen(bounds);
            heartbeat.begin(Phase.flatBristle512);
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
                    injected++; // Android accepted injection. Flutter may coalesce moves.
                    SystemClock.sleep(16);
                }
            }
            // Navigation must keep working while lifted stylus ink drains.
            heartbeat.begin(Phase.panPinch);
            pinch(bounds);
            heartbeat.begin(Phase.menu);
            waitFor("Undo", false);
            waitFor("Canvas actions", true);
            waitFor("Brush rendering", true);
            heartbeat.begin(Phase.resultWait);
            // Verify actual committed work from the selected mode's result.
            // The horizontal tip strip may be clipped on compact screens.
            AccessibilityNodeInfo result = waitFor("Flat Bristle", false);
            assertNotNull(result);
            String summary = result.getText() + " " + result.getContentDescription();
            Log.i(TAG, "Last mode result " + summary);
            assertTrue("Not the seeded 512 px Viewport trial: " + summary,
                summary.contains("Viewport") && summary.contains("512 px") && summary.contains("moves"));
            heartbeat.begin(Phase.closePicker);
            ui.performGlobalAction(android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
            SystemClock.sleep(1000);
            CountDownLatch end = new CountDownLatch(1);
            heartbeat.main.post(end::countDown);
            assertTrue("Main Looper did not respond after drawing", end.await(5, TimeUnit.SECONDS));
        } finally {
            gap = heartbeat.finish(injected);
        }
        assertTrue("Main heartbeat missing or blocked for >=5s", gap > 0 && gap < 5000);
    }
}
