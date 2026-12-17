package dev.tipstroke.media;

import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import java.util.HashMap;
import java.util.Locale;

final class StylusKeyPolicy {
    static String shortcut(int code, boolean penPage) {
        switch (code) {
            case KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY: return "primary";
            case KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY: return "secondary";
            case KeyEvent.KEYCODE_PAGE_UP: return penPage ? "primary" : null;
            case KeyEvent.KEYCODE_PAGE_DOWN: return penPage ? "secondary" : null;
            default: return null;
        }
    }

    static boolean pageKeyFromPen(int source, int deviceSources, boolean alphabetic, String name,
                                  String manufacturer, boolean recentSameDeviceContact, boolean internal) {
        if ((source & InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS) return true;
        boolean xiaomi = "Xiaomi".equalsIgnoreCase(manufacturer) ||
            "Redmi".equalsIgnoreCase(manufacturer) || "POCO".equalsIgnoreCase(manufacturer);
        String deviceName = name.toLowerCase(Locale.ROOT);
        boolean namedPen = deviceName.contains("stylus") || deviceName.contains("smartpen") ||
            deviceName.contains("smart pen") || deviceName.matches(".*(?:^|[^a-z])pen(?:[0-9]|[^a-z]|$).*");
        // Mi Pad exposes the two barrel keys on a separate Bluetooth HID
        // device. It has no stylus source and never receives pen motion.
        if (!alphabetic && deviceName.equals("xiaomi smart pen keyboard")) return true;
        if (deviceName.contains("keyboard")) return false;
        if (namedPen) return true;
        if (alphabetic) return false;
        return (deviceSources & InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS ||
            // On Mi Pad the built-in page keys can have a separate input ID
            // and arrive before the first hover or touch.
            xiaomi && (internal || recentSameDeviceContact);
    }

    // Flutter forwards the standard stylus bits on hover and contact, but
    // drops the older mouse-style bits some stylus drivers use instead.
    static int buttons(int state) {
        int primary = MotionEvent.BUTTON_STYLUS_PRIMARY | MotionEvent.BUTTON_PRIMARY |
            MotionEvent.BUTTON_SECONDARY;
        int secondary = MotionEvent.BUTTON_STYLUS_SECONDARY | MotionEvent.BUTTON_TERTIARY;
        return ((state & primary) != 0 ? 1 : 0) | ((state & secondary) != 0 ? 2 : 0);
    }

    private final HashMap<Long, Long> heldKeys = new HashMap<>();

    boolean pressKey(long key, long downTime, int repeatCount) {
        // A separately routed key-up can get lost. A new down time must
        // still work without turning auto-repeat into repeated actions.
        Long previous = heldKeys.put(key, downTime);
        return repeatCount == 0 && (previous == null || previous != downTime);
    }

    boolean releaseKey(long key) { return heldKeys.remove(key) != null; }
    void clearKeys() { heldKeys.clear(); volumeKeys = 0; }

    // Only claim a sequence that started over the size rail's active canvas.
    // Keep consuming its repeats and release if the pen leaves first.
    private int volumeKeys;
    String volumeKey(int code, int action, int repeat, boolean enabled) {
        int bit = code == KeyEvent.KEYCODE_VOLUME_UP ? 1 : 2;
        if (action == KeyEvent.ACTION_DOWN && repeat == 0) {
            if (enabled) volumeKeys |= bit;
            else volumeKeys &= ~bit;
        }
        if ((volumeKeys & bit) == 0) return null;
        if (action == KeyEvent.ACTION_UP) {
            volumeKeys &= ~bit;
            return "sizeFinished";
        }
        if (!enabled || action != KeyEvent.ACTION_DOWN) return "";
        return bit == 1 ? "sizeUp" : "sizeDown";
    }

    private int held;
    int motionPresses(int action, int state, int button) {
        if (action == MotionEvent.ACTION_CANCEL) {
            held = 0;
            return 0;
        }
        if (action == MotionEvent.ACTION_BUTTON_PRESS) state |= button;
        if (action == MotionEvent.ACTION_BUTTON_RELEASE) state &= ~button;
        int down = buttons(state);
        int fresh = down & ~held;
        held = down;
        if (action == MotionEvent.ACTION_BUTTON_PRESS) return fresh;
        return fresh & ~buttons(state & (MotionEvent.BUTTON_STYLUS_PRIMARY |
            MotionEvent.BUTTON_STYLUS_SECONDARY));
    }

    void reset() { held = 0; }
}
