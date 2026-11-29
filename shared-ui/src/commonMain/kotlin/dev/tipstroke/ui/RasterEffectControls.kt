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
    apply: (RasterEffectSettings, (String?) -> Unit) -> Unit, cancel: () -> Unit,
) {
    var settings by remember { mutableStateOf(RasterEffectSettings()) }
    var ready by remember { mutableStateOf<RasterEffectSettings?>(null) }
    var applying by remember { mutableStateOf(false) }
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
        RasterEffect.MOTION -> listOf("Radius")
        RasterEffect.PERSPECTIVE -> listOf("Radius", "Center X", "Center Y")
        RasterEffect.BLOOM -> listOf("Radius", "Threshold", "Intensity")
    }
    var param by remember(settings.effect) { mutableStateOf("Radius") }
    val range = when (param) {
        "Radius" -> if (settings.effect == RasterEffect.MOTION) 1f..128f else 1f..32f
        "Intensity" -> 0f..3f
        else -> 0f..1f
    }
    val value = when (param) {
        "Radius" -> settings.radius.toFloat()
        "Center X" -> settings.centerX
        "Center Y" -> settings.centerY
        "Threshold" -> settings.threshold
        else -> settings.intensity
    }
    val readout = when (param) {
        "Radius" -> "${value.roundToInt()} px"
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
                        TextButton({ typesOpen = true }, enabled = !applying) { Text(settings.effect.name.lowercase().replaceFirstChar { it.uppercase() } + " ▾") }
                        DropdownMenu(typesOpen, { typesOpen = false }) {
                            RasterEffect.entries.forEach { type -> DropdownMenuItem(
                                text = { Text(type.name.lowercase().replaceFirstChar { it.uppercase() }) },
                                onClick = { typesOpen = false; settings = settings.copy(effect = type, radius = if (type == RasterEffect.MOTION) maxOf(32, settings.radius) else settings.radius.coerceAtMost(32)) }) }
                        }
                    }
                    Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                        if (params.size == 1) Text(readout, style = MaterialTheme.typography.labelMedium)
                        else TextButton({ paramsOpen = true }) { Text("$param $readout ▾", maxLines = 1) }
                        DropdownMenu(paramsOpen, { paramsOpen = false }) {
                            params.forEach { p -> DropdownMenuItem(text = { Text(p) }, onClick = { param = p; paramsOpen = false }) }
                        }
                    }
                    IconButton({
                        applying = true
                        apply(settings) { message -> applying = false; error = message }
                    }, enabled = !applying && ready == settings) { Icon(Icons.Outlined.Check, "Apply effect") }
                }
                Slider(value, { next ->
                    settings = when (param) {
                        "Radius" -> settings.copy(radius = next.roundToInt())
                        "Center X" -> settings.copy(centerX = next)
                        "Center Y" -> settings.copy(centerY = next)
                        "Threshold" -> settings.copy(threshold = next)
                        else -> settings.copy(intensity = next)
                    }
                }, Modifier.fillMaxWidth().padding(horizontal = 10.dp), valueRange = range, enabled = !applying)
                if (settings.effect == RasterEffect.MOTION) {
                    Row(Modifier.padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        val axisColor = MaterialTheme.colorScheme.primary
                        androidx.compose.foundation.Canvas(Modifier.size(26.dp).padding(3.dp)) {
                            val radians = settings.angle * kotlin.math.PI / 180
                            val offset = androidx.compose.ui.geometry.Offset(kotlin.math.cos(radians).toFloat(),
                                kotlin.math.sin(radians).toFloat()) * (size.minDimension / 2)
                            drawLine(axisColor, center - offset, center + offset, strokeWidth = 2.dp.toPx())
                        }
                        Text("Direction ${settings.angle.roundToInt()}°", style = MaterialTheme.typography.labelMedium)
                        Slider(settings.angle, { settings = settings.copy(angle = it) }, Modifier.weight(1f),
                            valueRange = 0f..180f, enabled = !applying)
                    }
                }
                if (applying) LinearProgressIndicator(Modifier.fillMaxWidth())
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        }
    }
}
