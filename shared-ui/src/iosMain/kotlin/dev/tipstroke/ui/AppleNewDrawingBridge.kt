package dev.tipstroke.ui

import androidx.compose.runtime.remember
import androidx.compose.ui.window.ComposeUIViewController
import dev.tipstroke.core.canvas.*
import kotlin.uuid.Uuid
import platform.Foundation.NSUserDefaults
import platform.UIKit.UIViewController

interface AppleNewDrawingActions {
    fun createDrawing(name: String, width: Int, height: Int)
    fun createFromImage()
    fun cancelNewDrawing()
}

/** Host persists documents; this bridge persists only local picker preferences. */
class AppleNewDrawingBridge(private val actions: AppleNewDrawingActions) {
    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    fun controller(screenWidth: Int, screenHeight: Int, tileBudget: Int, residentTiles: Int): UIViewController = ComposeUIViewController(configure = { opaque = false }) {
        TipStrokeTheme {
            val defaults = remember { NSUserDefaults.standardUserDefaults }
            val square = interactiveSquareSide(tileBudget, screenWidth, screenHeight)
            val builtIns = remember { listOf(CanvasPreset("screen", "Screen size", screenWidth.coerceIn(16, 8192),
                screenHeight.coerceIn(16, 8192), "Everyday"), CanvasPreset("max-square", "Max one-layer square", square, square, "Everyday")) + standardCanvasPresets() }
            val prefs = remember { ApplePresetPreferences(defaults) }
            NewDrawingDialog(builtIns, prefs, actions::cancelNewDrawing, actions::createDrawing,
                layerCapacity = { w, h -> (residentTiles / (((w + 255) / 256) * ((h + 255) / 256))).coerceIn(1, 32) },
                fromImage = actions::createFromImage)
        }
    }
}

private class ApplePresetPreferences(val defaults: NSUserDefaults) : CanvasPresetPreferences {
    override fun saved() = CanvasPresetCodec.decode(defaults.stringForKey("canvas.saved").orEmpty(), 8192)
    override fun favoriteIds() = defaults.stringForKey("canvas.favorites").orEmpty().split('|').filter { it.isNotEmpty() }.distinct().take(8)
    override fun defaultId() = defaults.stringForKey("canvas.default") ?: "max-square"
    override fun setDefault(id: String) = defaults.setObject(id, forKey = "canvas.default")
    override fun setFavorites(ids: List<String>) = defaults.setObject(ids.joinToString("|"), forKey = "canvas.favorites")
    @OptIn(kotlin.uuid.ExperimentalUuidApi::class)
    override fun add(name: String, width: Int, height: Int): CanvasPreset {
        val preset = CanvasPreset(Uuid.random().toString(), name.trim(), width, height, "Saved")
        defaults.setObject(CanvasPresetCodec.encode(saved() + preset), forKey = "canvas.saved")
        return preset
    }
    override fun remove(id: String) {
        defaults.setObject(CanvasPresetCodec.encode(saved().filterNot { it.id == id }), forKey = "canvas.saved")
        setFavorites(favoriteIds() - id)
        if (defaultId() == id) setDefault("max-square")
    }
}
