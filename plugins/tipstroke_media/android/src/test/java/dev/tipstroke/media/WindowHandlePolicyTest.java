package dev.tipstroke.media;

import org.junit.Test;
import static org.junit.Assert.*;

public class WindowHandlePolicyTest {
    @Test public void hyperOsKeepsItsHandleWhenEnteringAndLeavingSplitView() {
        for (boolean split : new boolean[] {false, true, false}) {
            assertTrue(WindowHandlePolicy.canSpan(split, "Xiaomi", "Pad", 24, false, false));
            assertTrue(WindowHandlePolicy.canSpan(split, "other", "REDMI", 32, false, false));
            assertTrue(WindowHandlePolicy.canSpan(split, "POCO", "other", 24, false, false));
        }
    }

    @Test public void otherSplitWindowsRequireKnownCenteredControls() {
        assertTrue(WindowHandlePolicy.canSpan(true, "other", "other", 24, false, true));
        assertFalse(WindowHandlePolicy.canSpan(true, "other", "other", 24, false, false));
        assertTrue(WindowHandlePolicy.canSpan(false, "other", "other", 24, false, false));
    }

    @Test public void realSystemBarsCutoutsAndTallTitleBarsKeepTheirInsets() {
        for (boolean split : new boolean[] {false, true}) {
            assertFalse(WindowHandlePolicy.canSpan(split, "Xiaomi", "Pad", 24, true, true));
            assertFalse(WindowHandlePolicy.canSpan(split, "Xiaomi", "Pad", 40, false, true));
            assertFalse(WindowHandlePolicy.canSpan(split, "Xiaomi", "Pad", 0, false, false));
        }
    }
}
