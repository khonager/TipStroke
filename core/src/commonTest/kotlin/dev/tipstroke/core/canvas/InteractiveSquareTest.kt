package dev.tipstroke.core.canvas

import kotlin.test.Test
import kotlin.test.assertEquals

class InteractiveSquareTest {
    @Test fun roundsDownToACompleteGridWithinBothBudgets() {
        assertEquals(2560, interactiveSquareSide(170, 1290, 2796))
        assertEquals(2560, interactiveSquareSide(170, 2796, 1290))
        assertEquals(1024, interactiveSquareSide(16, 1290, 2796))
        assertEquals(1280, interactiveSquareSide(170, 720, 1280))
    }
}
