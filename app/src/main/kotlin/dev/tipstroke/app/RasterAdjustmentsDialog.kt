package dev.tipstroke.app

import androidx.activity.compose.BackHandler
import androidx.compose.runtime.*
import dev.tipstroke.drawing.android.DrawingSurface
import dev.tipstroke.ui.RasterEffectControls

@Composable
internal fun RasterAdjustmentsDialog(surface: DrawingSurface?, onDismiss: () -> Unit) {
    BackHandler(onBack = onDismiss)
    DisposableEffect(surface) { onDispose { surface?.cancelRasterAdjustment() } }
    RasterEffectControls(render = { settings, finished ->
        if (surface == null) finished("Open a drawing first.")
        else surface.renderEffect(settings, commit = false, finished)
    }, apply = { settings, finished ->
        surface?.renderEffect(settings, commit = true) { error -> finished(error); if (error == null) onDismiss() }
    }, cancel = onDismiss)
}
