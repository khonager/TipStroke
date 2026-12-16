package dev.tipstroke.drawing.android

import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Looper
import dev.tipstroke.core.effects.RasterEffect
import dev.tipstroke.core.effects.RasterEffectSettings
import java.io.File
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class LiveImageEffectTest {
    @Test fun sliderChangesOrientationBeforeApplyAndUndoRestoresOriginalImage() {
        val context = RuntimeEnvironment.getApplication()
        val file = File.createTempFile("effect-input", ".png", context.cacheDir)
        try {
            val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
            for (y in 40..49) for (x in 40..49) bitmap.setPixel(x, y, Color.RED)
            file.outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
            bitmap.recycle()
            val surface = DrawingSurface(context).apply {
                configureBlank(96, 96)
                addImage(Uri.fromFile(file)).getOrThrow()
            }
            val canvas = surface.getChildAt(0) as RasterCanvasView
            val original = requireNotNull(canvas.layerStack.selectedImage())
            fun render(angle: Float, commit: Boolean = false) {
                var done = false
                var error: String? = null
                surface.renderEffect(RasterEffectSettings(RasterEffect.MOTION, 24, angle), commit) {
                    error = it; done = true
                }
                val deadline = System.nanoTime() + 10_000_000_000L
                while (!done && System.nanoTime() < deadline) {
                    shadowOf(Looper.getMainLooper()).idle()
                    Thread.sleep(5)
                }
                assertTrue(done)
                assertNull(error)
            }
            render(0f)
            assertTrue(Color.alpha(canvas.effectPreview!!.second.getPixel(57, 44)) > 0)
            render(90f)
            val preview = canvas.effectPreview!!.second
            assertEquals(0, Color.alpha(preview.getPixel(57, 44)))
            assertTrue(Color.alpha(preview.getPixel(44, 57)) > 0)
            assertSame(original, canvas.layerStack.selected())
            surface.cancelRasterAdjustment()
            assertNull(canvas.effectPreview)
            assertTrue(original.visible)
            render(90f)
            render(90f, commit = true)
            val filtered = requireNotNull(canvas.layerStack.selectedRaster())
            assertFalse(original.visible)
            assertTrue(Color.alpha(filtered.tiles.colorAt(44, 57)) > 0)
            surface.undo()
            assertTrue(original.visible)
            surface.redo()
            assertFalse(original.visible)
            filtered.tiles.putFillPixel(44, 57, Color.GREEN)
            assertEquals(Color.GREEN, filtered.tiles.colorAt(44, 57))
        } finally { file.delete() }
    }
}
