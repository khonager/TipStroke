package dev.tipstroke.ui

import androidx.compose.runtime.*
import androidx.compose.ui.window.ComposeUIViewController
import dev.tipstroke.core.canvas.CanvasResizeBounds
import platform.UIKit.UIViewController

interface AppleCanvasResizeActions {
    fun cancelResize()
    fun resetResize()
    fun applyResize()
    fun reduceResolution(divisor: Int)
}

class AppleCanvasResizeBridge(private val original: CanvasResizeBounds, private val residentTiles: Int) {
    var preview by mutableStateOf(original)
    var reducing by mutableStateOf(false)

    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    fun controller(actions: AppleCanvasResizeActions): UIViewController = ComposeUIViewController(configure = { opaque = false }) {
        TipStrokeTheme {
            CanvasResizePanel(preview.width, preview.height, original.width, original.height,
                preview != original, reducing,
                layerAllowance = { w, h -> (residentTiles / (((w + 255) / 256) * ((h + 255) / 256))).coerceIn(1, 32) },
                onCancel = actions::cancelResize, onReset = actions::resetResize,
                onApply = actions::applyResize, onReduce = actions::reduceResolution)
        }
    }
}
