package dev.tipstroke.media;

import android.content.Intent;
import android.graphics.Rect;
import android.content.pm.ActivityInfo;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.PowerManager;
import android.util.Log;
import android.view.Display;
import android.view.OrientationEventListener;
import android.view.WindowManager;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import io.flutter.plugin.common.EventChannel;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import androidx.annotation.NonNull;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Android key events expose device identity that Flutter's KeyEvent discards. */
public class StylusActivity extends FlutterActivity {
    private MethodChannel stylus;
    private IncomingProjects projects;

    @Override protected void onNewIntent(@NonNull Intent intent) {
        super.onNewIntent(intent);
        projects.receive(intent);
    }

    private EventChannel rotationChannel;
    private OrientationEventListener orientationListener;
    private boolean editorActive, sizeRailVisible, penInRange;
    private final StylusKeyPolicy penButtons = new StylusKeyPolicy();
    private static final String INPUT_TAG = "TipStrokeInput";
    private final StylusHoverQueue<MotionEvent> hover = new StylusHoverQueue<>(
        task -> getWindow().getDecorView().postOnAnimation(task),
        MotionEvent::obtainNoHistory, MotionEvent::recycle,
        event -> super.dispatchGenericMotionEvent(event));
    private int penDevice = -1;
    private long penTime = -1;

    @Override public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        new FileTransfer(this, engine.getDartExecutor().getBinaryMessenger());
        projects = new IncomingProjects(getApplicationContext(), engine.getDartExecutor().getBinaryMessenger());
        projects.receive(getIntent());
        rotationChannel = new EventChannel(engine.getDartExecutor().getBinaryMessenger(), "dev.tipstroke/display-rotation");
        rotationChannel.setStreamHandler(new EventChannel.StreamHandler() {
            @Override public void onListen(Object arguments, EventChannel.EventSink sink) {
                stopOrientationListener();
                // Freeze the current window only for the stationary canvas.
                // Gallery routes use Android's normal rotation policy.
                setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_LOCKED);
                orientationListener = new OrientationEventListener(StylusActivity.this) {
                    private int lastTurns = -1;

                    @Override public void onOrientationChanged(int degrees) {
                        if (degrees == ORIENTATION_UNKNOWN) return;
                        int nearest = (degrees + 45) / 90;
                        // Keep the last reading face up or between two stable sides.
                        if (Math.abs(degrees - nearest * 90) > 30) return;
                        int displayTurns = getWindowManager().getDefaultDisplay().getRotation();
                        int turns = Math.floorMod(-nearest - displayTurns, 4);
                        if (turns != lastTurns) {
                            lastTurns = turns;
                            sink.success(turns);
                        }
                    }
                };
                orientationListener.enable();
            }
            @Override public void onCancel(Object arguments) { stopOrientationListener(); }
        });
        stylus = new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), "dev.tipstroke/stylus");
        stylus.setMethodCallHandler((call, result) -> {
            switch (call.method) {
                case "setPreviewHandle":
                    List<Integer> bounds = call.arguments();
                    List<Rect> handles = new ArrayList<>();
                    if (editorActive && bounds != null) {
                        for (int i = 0; i + 3 < bounds.size(); i += 4) {
                            handles.add(new Rect(bounds.get(i), bounds.get(i + 1),
                                    bounds.get(i + 2), bounds.get(i + 3)));
                        }
                    }
                    setPreviewHandles(handles);
                    result.success(null);
                    break;
                case "setSizeRailVisible":
                    sizeRailVisible = Boolean.TRUE.equals(call.arguments);
                    result.success(null);
                    break;
                case "setEditorActive":
                    editorActive = Boolean.TRUE.equals(call.arguments);
                    hover.discard();
                    setPreviewHandles(Collections.emptyList());
                    if (!editorActive) { sizeRailVisible = penInRange = false; penButtons.reset(); penDevice = -1; penTime = -1; restoreRefreshRate(); }
                    result.success(null);
                    break;
                case "hasWindowHandle":
                    result.success(hasWindowHandle());
                    break;
                case "setDrawingFocus":
                    setDrawingFocus((Boolean) call.arguments);
                    result.success(null);
                    break;
                case "legacyDrawingPreferences":
                    result.success(legacyDrawingPreferences());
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

    private boolean hasWindowHandle() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false;
        View decor = getWindow().getDecorView();
        WindowInsets insets = decor.getRootWindowInsets();
        if (insets == null) return false;
        int caption = WindowInsets.Type.captionBar();
        float density = getResources().getDisplayMetrics().density;
        int bars = WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars();
        boolean obstructed = insets.getDisplayCutout() != null || insets.getInsets(bars).top > 0;
        boolean centered = false;
        if (Build.VERSION.SDK_INT >= 35) {
            List<Rect> bounds = insets.getBoundingRects(caption);
            if (bounds.size() == 1) {
                Rect area = bounds.get(0);
                float center = decor.getWidth() / 2f;
                centered = !area.isEmpty() && area.left >= center - 40 * density
                        && area.right <= center + 40 * density;
            }
        }
        return WindowHandlePolicy.canSpan(isInMultiWindowMode(), Build.MANUFACTURER, Build.BRAND,
                insets.getInsets(caption).top / density, obstructed, centered);
    }

    @Override public void onMultiWindowModeChanged(boolean active, android.content.res.Configuration config) {
        super.onMultiWindowModeChanged(active, config);
        // Mode changes can precede the new insets or leave the window size unchanged.
        getWindow().getDecorView().postOnAnimation(() -> {
            if (editorActive && stylus != null) stylus.invokeMethod("windowModeChanged", null);
        });
    }

    // Flutter supplies physical pixels relative to the activity content.
    private void setPreviewHandles(List<Rect> handles) {
        View content = findViewById(android.R.id.content);
        if (content == null) return;
        content.removeOnLayoutChangeListener(canvasLayout);
        if (!editorActive) {
            content.setSystemGestureExclusionRects(Collections.emptyList());
        } else if (!handles.isEmpty()) {
            // Android can limit the height of exclusions. Prioritize the
            // tucked handle so it cannot fall outside the granted region.
            content.setSystemGestureExclusionRects(handles);
        } else {
            content.addOnLayoutChangeListener(canvasLayout);
            excludeCanvasEdges(content);
        }
    }

    private final View.OnLayoutChangeListener canvasLayout =
            (view, l, t, r, b, oldL, oldT, oldR, oldB) -> excludeCanvasEdges(view);

    private void excludeCanvasEdges(View content) {
        content.setSystemGestureExclusionRects(Collections.singletonList(
                new Rect(0, 0, content.getWidth(), content.getHeight())));
    }

    private void stopOrientationListener() {
        if (orientationListener == null) return;
        orientationListener.disable();
        orientationListener = null;
        setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
    }

    @Override public void cleanUpFlutterEngine(@NonNull FlutterEngine engine) {
        projects.close();
        stopOrientationListener();
        if (rotationChannel != null) rotationChannel.setStreamHandler(null);
        rotationChannel = null;
        if (stylus != null) stylus.setMethodCallHandler(null);
        stylus = null;
        editorActive = false;
        setPreviewHandles(Collections.emptyList());
        hover.contact(false);
        setDrawingFocus(null);
        restoreRefreshRate();
        penButtons.clearKeys();
        super.cleanUpFlutterEngine(engine);
    }

    private Map<String, Object> legacyDrawingPreferences() {
        Map<String, ?> gestures = getSharedPreferences("gesture-settings", MODE_PRIVATE).getAll();
        Map<String, Object> saved = new HashMap<>();
        String[][] keys = {
            {"focusedDrawing", "hide_navigation_bar"}, {"rotationLocked", "rotation_locked"},
            {"hover", "show_stylus_hover_preview"}, {"holdMs", "hold_delay"},
            {"fillAnimationMs", "fill_animation_ms"}, {"smudge", "smudge_strength"},
            {"imageSnapping", "image_snapping"}, {"imageSnapAngle", "image_snap_angle"},
            {"imageSnapStrength", "image_snap_strength"}
        };
        for (String[] key : keys) {
            Object value = gestures.get(key[1]);
            if (value instanceof Float) value = ((Float) value).doubleValue();
            if (value instanceof Boolean || value instanceof Number) saved.put(key[0], value);
        }
        for (String[] key : new String[][]{{"drag", "one_drag"}, {"hold", "one_hold"},
                {"two", "two_tap"}, {"three", "three_tap"}}) {
            Object action = gestures.get(key[1]);
            if (!(action instanceof String)) continue;
            String name = ((String) action).toLowerCase(java.util.Locale.ROOT);
            if (name.equals("pick_color")) name = "pick";
            if (name.equals("disabled") && !key[0].equals("drag")) name = "none";
            saved.put(key[0], name);
        }
        SharedPreferences drawing = getSharedPreferences("drawing-ui", MODE_PRIVATE);
        if (drawing.contains("hold-tool-picker"))
            saved.put("holdToolPicker", drawing.getBoolean("hold-tool-picker", true));
        return saved;
    }

    // null is the gallery; false is a canvas with navigation controls visible.
    private Boolean drawingFocus;
    private boolean drawingBarsApplied;
    private boolean previousStatusVisible;
    private boolean previousNavigationVisible;
    private int previousBarBehavior;
    private int previousLegacyFlags;

    @SuppressWarnings("deprecation")
    private void setDrawingFocus(Boolean focus) {
        drawingFocus = focus;
        boolean drawing = focus != null;
        if (!drawing && !drawingBarsApplied) return;
        View decor = getWindow().getDecorView();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowInsetsController controller = getWindow().getInsetsController();
            if (controller == null) return;
            int status = WindowInsets.Type.statusBars(), navigation = WindowInsets.Type.navigationBars();
            if (!drawingBarsApplied) {
                WindowInsets insets = decor.getRootWindowInsets();
                previousStatusVisible = insets == null || insets.isVisible(status);
                previousNavigationVisible = insets == null || insets.isVisible(navigation);
                previousBarBehavior = controller.getSystemBarsBehavior();
            }
            controller.setSystemBarsBehavior(drawing
                    ? WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE : previousBarBehavior);
            if (drawing || !previousStatusVisible) controller.hide(status);
            else controller.show(status);
            if (Boolean.TRUE.equals(focus) || !previousNavigationVisible) controller.hide(navigation);
            else controller.show(navigation);
        } else {
            int navigation = View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY;
            int mask = View.SYSTEM_UI_FLAG_FULLSCREEN | navigation;
            int flags = decor.getSystemUiVisibility();
            if (!drawingBarsApplied) previousLegacyFlags = flags & mask;
            int requested = previousLegacyFlags;
            if (drawing) requested |= View.SYSTEM_UI_FLAG_FULLSCREEN;
            if (Boolean.TRUE.equals(focus)) requested |= navigation;
            decor.setSystemUiVisibility((flags & ~mask) | requested);
        }
        drawingBarsApplied = drawing;
    }

    private float requestedRefreshRate;
    private float previousRefreshRate;
    private final Runnable releaseRefreshRate = this::restoreRefreshRate;

    private void requestInteractiveRefreshRate() {
        getWindow().getDecorView().removeCallbacks(releaseRefreshRate);
        if (requestedRefreshRate != 0) return;
        PowerManager power = getSystemService(PowerManager.class);
        if (power != null && power.isPowerSaveMode()) return;
        WindowManager.LayoutParams attrs = getWindow().getAttributes();
        if (attrs.preferredDisplayModeId != 0) return;
        Display display = getWindowManager().getDefaultDisplay();
        Display.Mode current = display.getMode();
        float highest = 0;
        for (Display.Mode mode : display.getSupportedModes()) {
            if (mode.getPhysicalWidth() == current.getPhysicalWidth()
                    && mode.getPhysicalHeight() == current.getPhysicalHeight()) {
                highest = Math.max(highest, mode.getRefreshRate());
            }
        }
        if (highest <= 60.5f || highest <= attrs.preferredRefreshRate) return;
        previousRefreshRate = attrs.preferredRefreshRate;
        requestedRefreshRate = highest;
        attrs.preferredRefreshRate = highest;
        getWindow().setAttributes(attrs);
    }

    private void restoreRefreshRate() {
        if (requestedRefreshRate == 0) return;
        getWindow().getDecorView().removeCallbacks(releaseRefreshRate);
        WindowManager.LayoutParams attrs = getWindow().getAttributes();
        if (attrs.preferredRefreshRate == requestedRefreshRate) {
            attrs.preferredRefreshRate = previousRefreshRate;
            getWindow().setAttributes(attrs);
        }
        requestedRefreshRate = 0;
    }

    private static boolean isPen(MotionEvent event) {
        if (event.getPointerCount() == 0) return false;
        int type = event.getToolType(event.getActionIndex());
        return type == MotionEvent.TOOL_TYPE_STYLUS || type == MotionEvent.TOOL_TYPE_ERASER ||
            (type == MotionEvent.TOOL_TYPE_UNKNOWN && event.isFromSource(InputDevice.SOURCE_STYLUS));
    }

    private void observePen(MotionEvent event) {
        if (!editorActive || stylus == null || !isPen(event)) return;
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_HOVER_ENTER:
            case MotionEvent.ACTION_HOVER_MOVE:
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
            case MotionEvent.ACTION_MOVE:
                penInRange = true;
                break;
            case MotionEvent.ACTION_HOVER_EXIT:
                // AndroidTouchProcessor only forwards HOVER_MOVE, never EXIT.
                stylus.invokeMethod("hoverExit", null);
                penInRange = false;
                break;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_POINTER_UP:
            case MotionEvent.ACTION_UP:
                penInRange = false;
                break;
        }
        if (penDevice != event.getDeviceId()) penButtons.reset();
        penDevice = event.getDeviceId();
        penTime = event.getEventTime();
        int fresh = penButtons.motionPresses(event.getActionMasked(), event.getButtonState(), event.getActionButton());
        if ((fresh & 1) != 0) shortcut("motionPrimary", penTime);
        if ((fresh & 2) != 0) shortcut("motionSecondary", penTime);
    }

    // Opt-in ADB diagnostics. No coordinates, content or device identifiers.
    private void traceInput(MotionEvent event) {
        if (event.getPointerCount() == 0 || !Log.isLoggable(INPUT_TAG, Log.DEBUG)) return;
        Log.d(INPUT_TAG, MotionEvent.actionToString(event.getAction()) +
            " tool=" + event.getToolType(event.getActionIndex()) +
            " count=" + event.getPointerCount() + " penInRange=" + penInRange);
    }

    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        int action = event.getActionMasked();
        // Track the entire contact sequence, even across route changes, mixed
        // tools and drivers reporting UNKNOWN. Always forward the touch itself.
        if (action != MotionEvent.ACTION_MOVE) {
            hover.contact(action != MotionEvent.ACTION_UP && action != MotionEvent.ACTION_CANCEL);
            traceInput(event);
        }
        observePen(event);
        if (editorActive) {
            if (action == MotionEvent.ACTION_DOWN) {
                requestInteractiveRefreshRate();
            } else if ((action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL)
                    && requestedRefreshRate != 0) {
                // Keep the hint through the short pinch-to-fit and release animations.
                getWindow().getDecorView().postDelayed(releaseRefreshRate, 400);
            }
        }
        return super.dispatchTouchEvent(event);
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (isPen(event)) {
            observePen(event);
            if (event.getActionMasked() == MotionEvent.ACTION_HOVER_MOVE) {
                if (hover.consume(event, event.getButtonState())) {
                    if (editorActive && stylus != null && hover.needsHeartbeat(event.getEventTime())) {
                        stylus.invokeMethod("hoverAlive", null);
                    }
                    return true;
                }
            } else {
                // In particular, never replay a pending move after HOVER_EXIT.
                hover.discard();
                traceInput(event);
            }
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
        if (hasFocus && drawingFocus != null) setDrawingFocus(drawingFocus);
        if (!hasFocus && editorActive && stylus != null) stylus.invokeMethod("hoverExit", null);
        if (!hasFocus) { hover.contact(false); penInRange = false; penButtons.clearKeys(); penButtons.reset(); penDevice = -1; penTime = -1; restoreRefreshRate(); }
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        long key = ((long)event.getDeviceId() << 32) | (code & 0xffffffffL);
        if (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN) {
            String resize = penButtons.volumeKey(code, event.getAction(), event.getRepeatCount(),
                editorActive && sizeRailVisible && penInRange && stylus != null);
            if (resize == null) return super.dispatchKeyEvent(event);
            if (!resize.isEmpty() && editorActive && stylus != null) shortcut(resize, event.getEventTime());
            return true;
        }
        if (event.getAction() == KeyEvent.ACTION_UP && penButtons.releaseKey(key)) return true;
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
                Build.MANUFACTURER, recentContact, device == null || !device.isExternal());
        }
        String action = StylusKeyPolicy.shortcut(code, penPage);
        if (action == null) return super.dispatchKeyEvent(event);
        if (penButtons.pressKey(key, event.getDownTime(), event.getRepeatCount())) {
            shortcut(action, event.getEventTime());
        }
        return true;
    }

}
