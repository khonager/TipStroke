package dev.tipstroke.drawing.android

import android.graphics.Bitmap
import android.graphics.Color
import dev.tipstroke.core.geometry.TileCoordinate
import dev.tipstroke.core.model.LayerBlendMode
import dev.tipstroke.core.model.LayerId
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class FlutterTransferFixtureTest {
    @Test fun nativeProjectWithPartialTileAndTranslucentPixel() {
        val context = RuntimeEnvironment.getApplication()
        val library = DrawingLibrary(context)
        val id = library.newId()
        val paper = LayerId("paper")
        val ink = LayerId("ink")
        val lower = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888)
        val upper = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888)
        lower.setPixel(130, 135, Color.GREEN)
        upper.setPixel(9, 12, Color.argb(128, 255, 0, 0))
        val snapshot = DrawingSnapshot(270, 180, ink, listOf(
            SavedRasterSnapshot(paper, "Guide", false, 1f, mapOf(TileCoordinate(0, 0) to lower)),
            SavedRasterSnapshot(ink, "Wet ink", true, .5f, mapOf(TileCoordinate(1, 0) to upper),
                blendMode = LayerBlendMode.MULTIPLY),
        ))
        try {
            ProjectPersistence.save(context.contentResolver, library, id, "Native ink", snapshot).getOrThrow()
            val source = library.projectDirectory(id)
            val loaded = ProjectPersistence.load(source).getOrThrow()
            assertEquals(ink, loaded.selectedId)
            assertEquals(upper.getPixel(9, 12), (loaded.layers.last() as LoadedRaster).tiles.getValue(TileCoordinate(1, 0)).getPixel(9, 12))
            System.getenv("TIPSTROKE_FLUTTER_FIXTURE_DIR")?.let { source.copyRecursively(File(it), overwrite = true) }
        } finally {
            snapshot.recycle()
            library.delete(id)
        }
    }
}
