package dev.tipstroke.drawing.android

import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import dev.tipstroke.core.model.ImageTransform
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
    @Test fun readFlutterPackageInNativeEditor() {
        val path = System.getenv("TIPSTROKE_EDITED_PACKAGE") ?: return
        val context = RuntimeEnvironment.getApplication()
        val library = DrawingLibrary(context)
        File(path).inputStream().use { assertEquals(1, ProjectTransfer.importProjects(library, it)) }
        val copy = library.list().single { it.name == "Flutter revised" }
        try {
            val doc = ProjectPersistence.load(library.projectDirectory(copy.id)).getOrThrow()
            assertEquals("Edited copy", doc.layers.first().name)
            assertEquals(Color.GREEN, (doc.layers[0] as LoadedRaster).tiles.getValue(TileCoordinate(0, 0)).getPixel(130,135))
            val image = doc.layers[2] as LoadedImage
            assertEquals(36f,image.transform.centerX,0f)
            assertEquals(255, Color.alpha(image.maskTiles.getValue(TileCoordinate(0, 0)).getPixel(2,3)))
            assertEquals(Color.BLUE, android.graphics.BitmapFactory.decodeFile(image.assetFile.path).getPixel(1,1))
        } finally { library.delete(copy.id) }
    }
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
        val imageFile = File(context.cacheDir, "transfer-image.png")
        Bitmap.createBitmap(32, 32, Bitmap.Config.ARGB_8888).also { photo ->
            photo.eraseColor(Color.BLUE)
            imageFile.outputStream().use { photo.compress(Bitmap.CompressFormat.PNG, 100, it) }
            photo.recycle()
        }
        val mask = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888)
        mask.setPixel(2, 3, Color.BLACK)
        val snapshot = DrawingSnapshot(270, 180, ink, listOf(
            SavedRasterSnapshot(paper, "Guide", false, 1f, mapOf(TileCoordinate(0, 0) to lower)),
            SavedRasterSnapshot(ink, "Wet ink", true, .5f, mapOf(TileCoordinate(1, 0) to upper),
                blendMode = LayerBlendMode.MULTIPLY),
            SavedImageSnapshot(LayerId("image"), "Photo", true, 1f, Uri.fromFile(imageFile), 32, 32,
                ImageTransform(16f, 16f, 1f, filtered = false), mapOf(TileCoordinate(0, 0) to mask)),
        ))
        try {
            ProjectPersistence.save(context.contentResolver, library, id, "Native ink", snapshot).getOrThrow()
            val source = library.projectDirectory(id)
            val loaded = ProjectPersistence.load(source).getOrThrow()
            assertEquals(ink, loaded.selectedId)
            assertEquals(upper.getPixel(9, 12), (loaded.layers[1] as LoadedRaster).tiles.getValue(TileCoordinate(1, 0)).getPixel(9, 12))
            System.getenv("TIPSTROKE_FLUTTER_FIXTURE_DIR")?.let { source.copyRecursively(File(it), overwrite = true) }
        } finally {
            imageFile.delete()
            snapshot.recycle()
            library.delete(id)
        }
    }
}
