package dev.tipstroke.core.canvas

/** Edges of the proposed paper, measured in pixels relative to the original top-left. */
data class CanvasResizeBounds(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width get() = right - left
    val height get() = bottom - top

    /** Move from the bounds at gesture start. Axis directions are -1, 0 or 1. */
    fun dragged(horizontal: Int, vertical: Int, dx: Int, dy: Int) = CanvasResizeBounds(
        if (horizontal < 0) (left + dx).coerceIn(right - 8192, right - 16) else left,
        if (vertical < 0) (top + dy).coerceIn(bottom - 8192, bottom - 16) else top,
        if (horizontal > 0) (right + dx).coerceIn(left + 16, left + 8192) else right,
        if (vertical > 0) (bottom + dy).coerceIn(top + 16, top + 8192) else bottom,
    )
}
