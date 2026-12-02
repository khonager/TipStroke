package dev.tipstroke.media;

import android.content.SharedPreferences;
import android.os.Build;
import android.hardware.display.DisplayManager;
import android.view.Display;
import android.view.Surface;
import io.flutter.plugin.common.EventChannel;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/** Android key events expose device identity that Flutter's KeyEvent discards. */
public final class StylusActivity extends FlutterActivity {
    private MethodChannel stylus;
    private EventChannel rotationChannel;
    private DisplayManager.DisplayListener rotationListener;

    private void stopDisplayListener() {
        if (rotationListener != null) {
            ((DisplayManager) getSystemService(DISPLAY_SERVICE)).unregisterDisplayListener(rotationListener);
            rotationListener = null;
        }
    }
    private boolean editorActive;
    private int penDevice = -1;
    private long penTime = -1;
    private final Set<Long> heldKeys = new HashSet<>();

    @Override public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        rotationChannel = new EventChannel(engine.getDartExecutor().getBinaryMessenger(), "dev.tipstroke/display-rotation");
        rotationChannel.setStreamHandler(new EventChannel.StreamHandler() {
            @Override public void onListen(Object arguments, EventChannel.EventSink sink) {
                stopDisplayListener();
                Display display = getWindowManager().getDefaultDisplay();
                rotationListener = new DisplayManager.DisplayListener() {
                    @Override public void onDisplayChanged(int id) {
                        if (id == display.getDisplayId()) sink.success(display.getRotation() == Surface.ROTATION_270);
                    }
                    @Override public void onDisplayAdded(int id) {}
                    @Override public void onDisplayRemoved(int id) {}
                };
                ((DisplayManager) getSystemService(DISPLAY_SERVICE)).registerDisplayListener(rotationListener, null);
                sink.success(display.getRotation() == Surface.ROTATION_270);
            }
            @Override public void onCancel(Object arguments) { stopDisplayListener(); }
        });
        stylus = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "dev.tipstroke/stylus");
        stylus.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "setEditorActive":
                    editorActive = Boolean.TRUE.equals(call.arguments);
                    if (!editorActive) { penDevice = -1; penTime = -1; }
                    result.success(null);
                    break;
                case "legacyButtons":
                    SharedPreferences prefs = getSharedPreferences("gesture-settings", MODE_PRIVATE);
                    Map<String, String> actions = new HashMap<>();
                    for (String button : new String[]{"primary", "secondary"}) {
                        Object action = prefs.getAll().get("stylus_" + button);
                        if ("TOGGLE_ERASER".equals(action)) actions.put(button, "eraser");
                        else if ("UNDO".equals(action)) actions.put(button, "undo");
                        else if ("REDO".equals(action)) actions.put(button, "redo");
                        else if ("DISABLED".equals(action)) actions.put(button, "none");
                    }
                    result.success(actions);
                    break;
                default: result.notImplemented();
            }
        });
    }

    @Override public void cleanUpFlutterEngine(@NonNull FlutterEngine engine) {
        stopDisplayListener();
        if (rotationChannel != null) rotationChannel.setStreamHandler(null);
        rotationChannel = null;
        if (stylus != null) stylus.setMethodCallHandler(null);
        stylus = null;
        editorActive = false;
        heldKeys.clear();
        super.cleanUpFlutterEngine(engine);
    }

    private boolean rememberPen(MotionEvent event) {
        if (!editorActive || event.getPointerCount() == 0) return false;
        int type = event.getToolType(event.getActionIndex());
        if (type != MotionEvent.TOOL_TYPE_STYLUS && type != MotionEvent.TOOL_TYPE_ERASER) return false;
        penDevice = event.getDeviceId();
        penTime = event.getEventTime();
        return true;
    }

    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        // Normal contact, pressure, tilt and motion button events stay in Flutter.
        rememberPen(event);
        return super.dispatchTouchEvent(event);
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        // The embedding converts hover/move but does not forward standalone
        // ACTION_BUTTON_PRESS from a stationary pen.
        if (rememberPen(event) && stylus != null && event.getActionMasked() == MotionEvent.ACTION_BUTTON_PRESS) {
            int button = event.getActionButton();
            if (button == MotionEvent.BUTTON_STYLUS_PRIMARY || button == MotionEvent.BUTTON_PRIMARY || button == MotionEvent.BUTTON_SECONDARY)
                shortcut("motionPrimary", event.getEventTime());
            else if (button == MotionEvent.BUTTON_STYLUS_SECONDARY || button == MotionEvent.BUTTON_TERTIARY)
                shortcut("motionSecondary", event.getEventTime());
        }
        return super.dispatchGenericMotionEvent(event);
    }

    private void shortcut(String action, long timeMs) {
        Map<String, Object> input = new HashMap<>();
        input.put("action", action);
        input.put("timeMs", timeMs); // The same uptime clock as AndroidTouchProcessor uses for pointers.
        stylus.invokeMethod("shortcut", input);
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus) { heldKeys.clear(); penDevice = -1; penTime = -1; }
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        long key = ((long)event.getDeviceId() << 32) | (code & 0xffffffffL);
        if (event.getAction() == KeyEvent.ACTION_UP && heldKeys.remove(key)) return true;
        if (!editorActive || stylus == null || event.getAction() != KeyEvent.ACTION_DOWN)
            return super.dispatchKeyEvent(event);
        boolean penPage = false;
        if (code == KeyEvent.KEYCODE_PAGE_UP || code == KeyEvent.KEYCODE_PAGE_DOWN) {
            InputDevice device = event.getDevice();
            int sources = device == null ? 0 : device.getSources();
            String name = device == null ? "" : device.getName();
            boolean alphabetic = device != null && device.getKeyboardType() == InputDevice.KEYBOARD_TYPE_ALPHABETIC;
            boolean recentContact = penDevice >= 0 && penDevice == event.getDeviceId() &&
                event.getEventTime() >= penTime && event.getEventTime() - penTime < 1500;
            penPage = StylusKeyPolicy.pageKeyFromPen(event.getSource(), sources, alphabetic, name,
                Build.MANUFACTURER, recentContact);
        }
        String action = StylusKeyPolicy.shortcut(code, penPage);
        if (action == null) return super.dispatchKeyEvent(event);
        if (heldKeys.add(key) && event.getRepeatCount() == 0) shortcut(action, event.getEventTime());
        return true;
    }

}
