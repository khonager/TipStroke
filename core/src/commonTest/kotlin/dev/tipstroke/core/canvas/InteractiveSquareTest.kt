package dev.tipstroke.core.canvas

import kotlin.test.Test
import kotlin.test.assertEquals

class InteractiveSquareTest {
    @Test fun roundsDownToACompleteGridWithinBothBudgets() {
        assertEquals(768, interactiveSquareSide(100, 800_000))
        assertEquals(2560, interactiveSquareSide(100, 80_000))
        assertEquals(1280, interactiveSquareSide(35, 80_000))
    }

    @Test fun handlesFailedTimingAndRespectsTheDocumentLimit() {
        assertEquals(256, interactiveSquareSide(100, 0))
        assertEquals(256, interactiveSquareSide(100, 9_000_000))
        assertEquals(8192, interactiveSquareSide(Int.MAX_VALUE, 1))
    }
}
