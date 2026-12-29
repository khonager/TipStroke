package dev.tipstroke.media;

/** Distinguish a small overlay handle from a desktop window title bar. */
final class WindowHandlePolicy {
    private WindowHandlePolicy() {}

    static boolean canSpan(boolean multiWindow, String manufacturer, String brand,
                           float captionDp, boolean obstructed, boolean centeredBounds) {
        if (obstructed || captionDp <= 0 || captionDp > 32) return false;
        // HyperOS reports the same three-dot caption in split and full screen,
        // even on Android releases that only describe a full-width inset.
        return !multiWindow || centeredBounds || xiaomi(manufacturer) || xiaomi(brand);
    }

    private static boolean xiaomi(String name) {
        return "Xiaomi".equalsIgnoreCase(name) || "Redmi".equalsIgnoreCase(name)
                || "POCO".equalsIgnoreCase(name);
    }
}
