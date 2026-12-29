package dev.tipstroke.core.canvas

import kotlin.test.Test
import kotlin.test.assertEquals

class CanvasResizeBoundsTest {
    private val paper = CanvasResizeBounds(0, 0, 300, 200)

    @Test fun cornerCanExtendAndCropInOneGesture() {
        val preview = paper.dragged(-1, 1, -32, -12)
        assertEquals(CanvasResizeBounds(-32, 0, 300, 188), preview)
        assertEquals(332, preview.width)
        assertEquals(188, preview.height)
        assertEquals(300, paper.width)
    }

    @Test fun limitsKeepOppositeEdgeFixedAfterPreviousDrag() {
        val moved = paper.dragged(-1, -1, -12, -20)
        assertEquals(CanvasResizeBounds(-12, -20, 4, 8172), moved.dragged(1, 1, -1000, 9000))
        assertEquals(CanvasResizeBounds(-7892, 184, 300, 200), moved.dragged(-1, -1, -9000, 1000))
        assertEquals(paper, paper.dragged(0, -1, 550, 0))
    }
}
