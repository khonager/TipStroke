package dev.tipstroke.app

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.view.WindowManager
import dev.tipstroke.core.canvas.interactiveSquareSide
import dev.tipstroke.core.geometry.TileGrid
import org.json.JSONArray
import java.util.UUID

internal typealias CanvasPreset = dev.tipstroke.core.canvas.CanvasPreset

internal const val MIN_CANVAS_SIDE = 16
internal const val MAX_CANVAS_SIDE = 8192

// Lazy initialization runs on the picker worker, once per process.
private val measuredTileNanos: Long by lazy {
    val side = TileGrid.DEFAULT_TILE_SIZE
    val source = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
    val target = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
    try {
        val brush = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val paintCanvas = Canvas(source)
        val moveCanvas = Canvas(target)
        moveCanvas.rotate(7f, side / 2f, side / 2f)
        source.eraseColor(Color.GRAY)
        brush.color = Color.DKGRAY
        val samples = LongArray(9) { index ->
            val start = System.nanoTime()
            paintCanvas.drawCircle(120f + index, 128f, 80f, brush)
            moveCanvas.drawBitmap(source, 0f, 0f, brush)
            System.nanoTime() - start
        }
        samples.drop(1).sorted()[5]
    } finally {
        source.recycle()
        target.recycle()
    }
}

internal fun maximumOneLayerSquare(memoryClassMb: Int, nanosPerTile: Long): Int {
    // One eighth of the heap for painted pixels leaves room for moves, undo and the app.
    val bytesPerTile = TileGrid.DEFAULT_TILE_SIZE * TileGrid.DEFAULT_TILE_SIZE * 4L
    val layerBytes = memoryClassMb.coerceAtLeast(1).toLong() * 1024 * 1024 / 8
    return interactiveSquareSide((layerBytes / bytesPerTile).toInt(), nanosPerTile)
}

internal fun builtInCanvasPresets(context: Context): List<CanvasPreset> {
    val metrics = context.resources.displayMetrics
    val bounds = if (Build.VERSION.SDK_INT >= 30) {
        context.getSystemService(WindowManager::class.java)?.currentWindowMetrics?.bounds
    } else null
    val screenWidth = (bounds?.width() ?: metrics.widthPixels).coerceIn(MIN_CANVAS_SIDE, MAX_CANVAS_SIDE)
    val screenHeight = (bounds?.height() ?: metrics.heightPixels).coerceIn(MIN_CANVAS_SIDE, MAX_CANVAS_SIDE)
    val memoryClass = context.getSystemService(ActivityManager::class.java)?.memoryClass ?: 256
    val square = maximumOneLayerSquare(memoryClass, measuredTileNanos)
    return listOf(
        CanvasPreset("screen", "Screen size", screenWidth, screenHeight, "Everyday"),
        CanvasPreset("max-square", "Max one-layer square", square, square, "Everyday"),
    ) + dev.tipstroke.core.canvas.standardCanvasPresets()
}

internal class CanvasPresetPreferences(context: Context) {
    private val preferences = context.getSharedPreferences("canvas-presets", Context.MODE_PRIVATE)

    fun favoriteIds(): List<String> = runCatching {
        val array = JSONArray(preferences.getString("favorites", "[]"))
        (0 until array.length()).map { array.getString(it) }.distinct().take(8)
    }.getOrDefault(emptyList())

    fun setFavorites(ids: List<String>) {
        preferences.edit().putString("favorites", JSONArray(ids.distinct().take(8)).toString()).apply()
    }

    fun defaultId(): String = preferences.getString("default-id", "max-square") ?: "max-square"

    fun setDefault(id: String) {
        preferences.edit().putString("default-id", id).apply()
    }

    fun saved(): List<CanvasPreset> = dev.tipstroke.core.canvas.CanvasPresetCodec.decode(
        preferences.getString("saved", "[]").orEmpty(), MAX_CANVAS_SIDE,
    )

    fun add(name: String, width: Int, height: Int): CanvasPreset {
        require(width in MIN_CANVAS_SIDE..MAX_CANVAS_SIDE && height in MIN_CANVAS_SIDE..MAX_CANVAS_SIDE)
        val preset = CanvasPreset(UUID.randomUUID().toString(), name.trim(), width, height, "Saved")
        require(preset.name.isNotEmpty())
        write(saved() + preset)
        return preset
    }

    fun remove(id: String) {
        write(saved().filterNot { it.id == id })
        setFavorites(favoriteIds().filterNot { it == id })
        if (defaultId() == id) setDefault("max-square")
    }

    private fun write(presets: List<CanvasPreset>) {
        preferences.edit().putString("saved", dev.tipstroke.core.canvas.CanvasPresetCodec.encode(presets)).apply()
    }
}
