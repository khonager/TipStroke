package dev.tipstroke.media;

import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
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

    @Test public void smartPenKeyboardOnMiPadIsNotTheTypingKeyboard() {
        boolean pen = StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false,
            "Xiaomi Smart Pen Keyboard", "Xiaomi", false, false);
        assertEquals("primary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_UP, pen));
        assertEquals("secondary", StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_PAGE_DOWN, pen));
        assertNull(StylusKeyPolicy.shortcut(KeyEvent.KEYCODE_DPAD_UP, pen));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true,
            "Xiaomi Keyboard", "Xiaomi", true, false));
    }

    @Test public void keyboardsKeepTheirPageKeysEvenOnXiaomiTablets() {
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Smart keyboard", "Xiaomi", true, false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY | PEN, true, "Keyboard", "Xiaomi", false, false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Bluetooth remote", "Xiaomi", false, false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Open Pad", "Xiaomi", false, false));
    }

    @Test public void identifiedPenSourcesAndXiaomiKeyDevicesAreAccepted() {
        assertTrue(StylusKeyPolicy.pageKeyFromPen(PEN, 0, true, "Composite HID", "generic", false, false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, InputDevice.SOURCE_BLUETOOTH_STYLUS, false, "", "generic", false, false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "Xiaomi Smart Pen 2", "Xiaomi", false, false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Xiaomi Smart Pen 2", "Xiaomi", false, false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Pen Keyboard", "Xiaomi", false, false));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "touch_panel", "Xiaomi", true, false));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "touch_panel", "Xiaomi", false, false));
    }

    @Test public void miPadSeparateBuiltInPageKeysWorkBeforeFirstContact() {
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "gpio-keys", "Xiaomi", false, true));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "", "Redmi", false, true));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Internal keyboard", "Xiaomi", false, true));
        assertFalse(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, false, "gpio-keys", "generic", false, true));
        assertTrue(StylusKeyPolicy.pageKeyFromPen(KEY, KEY, true, "Active Pen", "generic", false, false));
    }

    @Test public void volumeNeedsBothTheOpenRailAndAPenAtKeyDown() {
        StylusKeyPolicy policy = new StylusKeyPolicy();
        int up = KeyEvent.KEYCODE_VOLUME_UP, down = KeyEvent.KEYCODE_VOLUME_DOWN;
        assertNull(policy.volumeKey(up, KeyEvent.ACTION_DOWN, 0, false));
        assertNull(policy.volumeKey(up, KeyEvent.ACTION_DOWN, 1, true));
        assertNull(policy.volumeKey(up, KeyEvent.ACTION_UP, 0, true));
        assertEquals("sizeUp", policy.volumeKey(up, KeyEvent.ACTION_DOWN, 0, true));
        assertEquals("sizeUp", policy.volumeKey(up, KeyEvent.ACTION_DOWN, 1, true));
        assertEquals("", policy.volumeKey(up, KeyEvent.ACTION_DOWN, 2, false));
        assertEquals("sizeFinished", policy.volumeKey(up, KeyEvent.ACTION_UP, 0, false));
        assertEquals("sizeDown", policy.volumeKey(down, KeyEvent.ACTION_DOWN, 0, true));
        policy.clearKeys();
        assertNull(policy.volumeKey(down, KeyEvent.ACTION_UP, 0, true));
    }

    @Test public void missingKeyUpDoesNotDisableTheNextPress() {
        StylusKeyPolicy policy = new StylusKeyPolicy();
        assertTrue(policy.pressKey(9, 100, 0));
        assertFalse(policy.pressKey(9, 100, 0));
        assertFalse(policy.pressKey(9, 100, 1));
        assertTrue(policy.pressKey(9, 900, 0));
        assertTrue(policy.releaseKey(9));
        assertFalse(policy.releaseKey(9));
    }

    @Test public void legacyButtonsFireOnceAcrossHoverPressAndContact() {
        StylusKeyPolicy policy = new StylusKeyPolicy();
        int a = MotionEvent.BUTTON_SECONDARY, b = MotionEvent.BUTTON_TERTIARY;
        assertEquals(1, policy.motionPresses(MotionEvent.ACTION_HOVER_MOVE, a, 0));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_BUTTON_PRESS, a, a));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_DOWN, a, 0));
        assertEquals(2, policy.motionPresses(MotionEvent.ACTION_MOVE, a | b, 0));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_BUTTON_RELEASE, a | b, a));
        assertEquals(1, policy.motionPresses(MotionEvent.ACTION_MOVE, a | b, 0));
        policy.reset();
        assertEquals(1, policy.motionPresses(MotionEvent.ACTION_MOVE, MotionEvent.BUTTON_PRIMARY, 0));
    }

    @Test public void standardMotionStaysInFlutterAndStationaryButtonsReachHost() {
        StylusKeyPolicy policy = new StylusKeyPolicy();
        int a = MotionEvent.BUTTON_STYLUS_PRIMARY;
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_MOVE, a, 0));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_BUTTON_PRESS, a, a));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_CANCEL, a, 0));
        assertEquals(1, policy.motionPresses(MotionEvent.ACTION_BUTTON_PRESS, 0, a));
        assertEquals(0, policy.motionPresses(MotionEvent.ACTION_HOVER_MOVE, a, 0));
    }
}
