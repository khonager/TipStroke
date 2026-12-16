package dev.tipstroke.media;

import android.view.InputDevice;
import android.view.KeyEvent;
import org.junit.Test;
import static org.junit.Assert.*;

public class StylusKeyPolicyTest {
    private static final int KEY = InputDevice.SOURCE_KEYBOARD;
    private static final int PEN = InputDevice.SOURCE_STYLUS;

    @Test public void dedicatedKeysAndQualifiedPageKeysMapToTheSameButtons() {
        assertEquals("primary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY, false));
        assertEquals("secondary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY, false));
        assertEquals("primary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_UP, true));
        assertEquals("secondary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_DOWN, true));
        assertNull(StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_UP, false));
        assertNull(StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_DOWN, false));
        assertNull(StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_A, true));
    }

    @Test public void keyboardsKeepTheirPageKeysEvenOnXiaomiTablets() {
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Smart keyboard", "Xiaomi", true));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY | PEN, true, "Keyboard", "Xiaomi", false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Bluetooth remote", "Xiaomi", false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Open Pad", "Xiaomi", false));
    }

    @Test public void identifiedPenSourcesAndXiaomiKeyDevicesAreAccepted() {
        assertTrue(StylusKeyPolicy.pageKeyFromPen(PEN, 0, true, "Composite HID", "generic", false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, InputDevice.SOURCE_BLUETOOTH_STYLUS, false, "", "generic", false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Xiaomi Smart Pen 2", "Xiaomi", false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Xiaomi Smart Pen 2", "Xiaomi", false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Pen Keyboard", "Xiaomi", false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "touch_panel", "Xiaomi", true));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "touch_panel", "Xiaomi", false));
    }
}
