package dev.tipstroke.core.effects
import kotlin.test.*
class RasterEffectsTest {
    @Test fun gaussianKeepsColorAtTransparentEdgesAndSpreadsSymmetrically() {
        val pixels=IntArray(21*21); pixels[10*21+10]=0xffff0000.toInt()
        val out=RasterEffects.apply(pixels,21,21,RasterEffectSettings(radius=3))
        assertEquals(out[10*21+9],out[10*21+11])
        assertTrue(out[10*21+9] ushr 24 > 0)
        assertEquals(255,(out[10*21+9] ushr 16) and 255)
    }
    @Test fun motionUsesDocumentCoordinatesAcrossTileBoundaries() {
        val width = 400
        val height = 53
        val input = IntArray(width * height) { i ->
            if (i % width in 180..203) 0xffffcc44.toInt() else 0
        }
        val settings = RasterEffectSettings(RasterEffect.MOTION, radius = 120, angle = 13f)
        val full = RasterEffects.apply(input, width, height, settings)
        val start = 44
        val patchWidth = 312
        val patch = IntArray(patchWidth * height) { i -> input[i / patchWidth * width + start + i % patchWidth] }
        val filtered = RasterEffects.apply(patch, patchWidth, height, settings, start, 0, width, height)
        for (y in 0 until height) for (x in 170 until 225) {
            assertEquals(full[y * width + x], filtered[y * patchWidth + x - start])
        }
        val vertical = RasterEffects.apply(input, width, height, settings.copy(angle = 90f))
        assertEquals(0, vertical[26 * width + 220])
        assertTrue(full[26 * width + 220] ushr 24 > 0)
    }
    @Test fun motionDirectionAndBloomThresholdDiffer() {
        val pixels=IntArray(21*21); pixels[10*21+10]=0xffffffff.toInt()
        val motion=RasterEffects.apply(pixels,21,21,RasterEffectSettings(RasterEffect.MOTION,radius=3))
        assertTrue(motion[10*21+9] ushr 24 > 0); assertEquals(0,motion[9*21+10])
        val bloom=RasterEffects.apply(pixels,21,21,RasterEffectSettings(RasterEffect.BLOOM,radius=3))
        assertEquals(0xffffffff.toInt(),bloom[10*21+10]); assertTrue(bloom[9*21+10] ushr 24 > 0)
        pixels[10*21+10]=0xff000000.toInt()
        assertContentEquals(pixels,RasterEffects.apply(pixels,21,21,RasterEffectSettings(RasterEffect.BLOOM,radius=3)))
    }
}
