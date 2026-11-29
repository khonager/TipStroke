package dev.tipstroke.app

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.view.WindowManager
import dev.tipstroke.core.canvas.interactiveSquareSide
import dev.tipstroke.core.geometry.TileGrid
import org.json.JSONArray
import java.util.UUID

internal typealias CanvasPreset = dev.tipstroke.core.canvas.CanvasPreset

internal const val MIN_CANVAS_SIDE = 16
internal const val MAX_CANVAS_SIDE = 8192

internal fun maximumOneLayerSquare(memoryClassMb: Int, width: Int, height: Int): Int {
    // One eighth of the heap for painted pixels leaves room for moves, undo and the app.
    val bytesPerTile = TileGrid.DEFAULT_TILE_SIZE * TileGrid.DEFAULT_TILE_SIZE * 4L
    val layerBytes = memoryClassMb.coerceAtLeast(1).toLong() * 1024 * 1024 / 8
    return interactiveSquareSide((layerBytes / bytesPerTile).toInt(), width, height)
}

internal fun builtInCanvasPresets(context: Context): List<CanvasPreset> {
    val metrics = context.resources.displayMetrics
    val bounds = if (Build.VERSION.SDK_INT >= 30) {
        context.getSystemService(WindowManager::class.java)?.currentWindowMetrics?.bounds
    } else null
    val screenWidth = (bounds?.width() ?: metrics.widthPixels).coerceIn(MIN_CANVAS_SIDE, MAX_CANVAS_SIDE)
    val screenHeight = (bounds?.height() ?: metrics.heightPixels).coerceIn(MIN_CANVAS_SIDE, MAX_CANVAS_SIDE)
    val memoryClass = context.getSystemService(ActivityManager::class.java)?.memoryClass ?: 256
    val square = maximumOneLayerSquare(memoryClass, screenWidth, screenHeight)
    return listOf(
        CanvasPreset("screen", "Screen size", screenWidth, screenHeight, "Everyday"),
        CanvasPreset("max-square", "Max one-layer square", square, square, "Everyday"),
    ) + dev.tipstroke.core.canvas.standardCanvasPresets()
}

internal class CanvasPresetPreferences(context: Context) : dev.tipstroke.ui.CanvasPresetPreferences {
    private val preferences = context.getSharedPreferences("canvas-presets", Context.MODE_PRIVATE)

    override fun favoriteIds(): List<String> = runCatching {
        val array = JSONArray(preferences.getString("favorites", "[]"))
        (0 until array.length()).map { array.getString(it) }.distinct().take(8)
    }.getOrDefault(emptyList())

    override fun setFavorites(ids: List<String>) {
        preferences.edit().putString("favorites", JSONArray(ids.distinct().take(8)).toString()).apply()
    }

    override fun defaultId(): String = preferences.getString("default-id", "max-square") ?: "max-square"

    override fun setDefault(id: String) {
        preferences.edit().putString("default-id", id).apply()
    }

    override fun saved(): List<CanvasPreset> = dev.tipstroke.core.canvas.CanvasPresetCodec.decode(
        preferences.getString("saved", "[]").orEmpty(), MAX_CANVAS_SIDE,
    )

    override fun add(name: String, width: Int, height: Int): CanvasPreset {
        require(width in MIN_CANVAS_SIDE..MAX_CANVAS_SIDE && height in MIN_CANVAS_SIDE..MAX_CANVAS_SIDE)
        val preset = CanvasPreset(UUID.randomUUID().toString(), name.trim(), width, height, "Saved")
        require(preset.name.isNotEmpty())
        write(saved() + preset)
        return preset
    }

    override fun remove(id: String) {
        write(saved().filterNot { it.id == id })
        setFavorites(favoriteIds().filterNot { it == id })
        if (defaultId() == id) setDefault("max-square")
    }

    private fun write(presets: List<CanvasPreset>) {
        preferences.edit().putString("saved", dev.tipstroke.core.canvas.CanvasPresetCodec.encode(presets)).apply()
    }
}
