package dev.tipstroke.media;

import android.view.InputDevice;
import android.view.KeyEvent;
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
                                  String manufacturer, boolean recentSameDeviceContact) {
        if ((source & InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS) return true;
        boolean xiaomi = "Xiaomi".equalsIgnoreCase(manufacturer);
        String deviceName = name.toLowerCase(Locale.ROOT);
        boolean namedPen = deviceName.contains("stylus") || deviceName.contains("smartpen") ||
            deviceName.contains("smart pen") || deviceName.matches(".*(?:^|[^a-z])pen(?:[0-9]|[^a-z]|$).*");
        if (xiaomi && namedPen && !deviceName.contains("keyboard")) return true;
        if (alphabetic) return false;
        return (deviceSources & InputDevice.SOURCE_STYLUS) == InputDevice.SOURCE_STYLUS ||
            xiaomi && recentSameDeviceContact;
    }
}
