package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import dev.tipstroke.core.effects.*
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import kotlin.math.roundToInt

/** Render one immutable source at a time. While a worker runs, retain only the latest settings. */
@Composable
fun RasterEffectControls(
    render: (RasterEffectSettings, (String?) -> Unit) -> Unit,
    apply: () -> Unit, cancel: () -> Unit,
) {
    var settings by remember { mutableStateOf(RasterEffectSettings()) }
    var ready by remember { mutableStateOf<RasterEffectSettings?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val request by rememberUpdatedState(render)
    LaunchedEffect(Unit) {
        snapshotFlow { settings }.conflate().collect { value ->
            ready = null
            error = suspendCancellableCoroutine { continuation ->
                request(value) { result -> if (continuation.isActive) continuation.resume(result) }
            }
            if (error == null) ready = value
        }
    }
    var typesOpen by remember { mutableStateOf(false) }
    var paramsOpen by remember { mutableStateOf(false) }
    val params = when (settings.effect) {
        RasterEffect.GAUSSIAN -> listOf("Radius")
        RasterEffect.MOTION -> listOf("Radius", "Direction")
        RasterEffect.PERSPECTIVE -> listOf("Radius", "Center X", "Center Y")
        RasterEffect.BLOOM -> listOf("Radius", "Threshold", "Intensity")
    }
    var param by remember(settings.effect) { mutableStateOf("Radius") }
    val range = when (param) {
        "Radius" -> 1f..32f
        "Direction" -> -180f..180f
        "Intensity" -> 0f..3f
        else -> 0f..1f
    }
    val value = when (param) {
        "Radius" -> settings.radius.toFloat()
        "Direction" -> settings.angle
        "Center X" -> settings.centerX
        "Center Y" -> settings.centerY
        "Threshold" -> settings.threshold
        else -> settings.intensity
    }
    val readout = when (param) {
        "Radius" -> "${value.roundToInt()} px"
        "Direction" -> "${value.roundToInt()}°"
        else -> "${(value * 100).roundToInt()}%"
    }
    Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.BottomCenter) {
        // Hit-test the overlay while an immutable preview is active.
        Spacer(Modifier.matchParentSize().pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent() } })
        Surface(Modifier.padding(8.dp).widthIn(max = 440.dp).fillMaxWidth(), shape = MaterialTheme.shapes.large) {
            Column(Modifier.padding(horizontal = 8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton(cancel) { Icon(Icons.Outlined.Close, "Cancel effect") }
                    Box {
                        TextButton({ typesOpen = true }) { Text(settings.effect.name.lowercase().replaceFirstChar { it.uppercase() } + " ▾") }
                        DropdownMenu(typesOpen, { typesOpen = false }) {
                            RasterEffect.entries.forEach { type -> DropdownMenuItem(
                                text = { Text(type.name.lowercase().replaceFirstChar { it.uppercase() }) },
                                onClick = { typesOpen = false; settings = settings.copy(effect = type) }) }
                        }
                    }
                    Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                        if (params.size == 1) Text(readout, style = MaterialTheme.typography.labelMedium)
                        else TextButton({ paramsOpen = true }) { Text("$param $readout ▾", maxLines = 1) }
                        DropdownMenu(paramsOpen, { paramsOpen = false }) {
                            params.forEach { p -> DropdownMenuItem(text = { Text(p) }, onClick = { param = p; paramsOpen = false }) }
                        }
                    }
                    IconButton(apply, enabled = ready == settings) { Icon(Icons.Outlined.Check, "Apply effect") }
                }
                Slider(value, { next ->
                    settings = when (param) {
                        "Radius" -> settings.copy(radius = next.roundToInt())
                        "Direction" -> settings.copy(angle = next)
                        "Center X" -> settings.copy(centerX = next)
                        "Center Y" -> settings.copy(centerY = next)
                        "Threshold" -> settings.copy(threshold = next)
                        else -> settings.copy(intensity = next)
                    }
                }, Modifier.fillMaxWidth().padding(horizontal = 10.dp), valueRange = range)
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        }
    }
}
