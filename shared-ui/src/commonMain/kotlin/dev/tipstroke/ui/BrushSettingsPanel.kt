package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.tipstroke.core.model.*
import kotlin.math.roundToInt

/** Reusable settings surface. Platform hosts own persistence and native preview rendering. */
@Composable
fun BrushSettingsPanel(
    brush: BrushPreset,
    onBrush: (BrushPreset) -> Unit,
    fingerDrawing: Boolean,
    onFingerDrawing: (Boolean) -> Unit,
) {
    fun LazyListScope.adjust(label: String, valueLabel: String, value: Float,
                             range: ClosedFloatingPointRange<Float>, step: Float,
                             presetAt: (Float) -> BrushPreset) {
        item(key = label) {
            PrecisionSlider(label, valueLabel, value, range, step, { onBrush(presetAt(it)) }, {}, {},
                endpoint = { TipSwatch(presetAt(it), Modifier.size(32.dp, 24.dp)) })
        }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 14.dp, vertical = 6.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        adjust("Size", "${brush.baseSizePx.roundToInt()} px", brush.baseSizePx, 2f..512f, 1f,
            { brush.copy(baseSizePx = it) })
        adjust("Opacity", "${(brush.opacity * 100).roundToInt()}%", brush.opacity, .05f..1f, .01f,
            { brush.copy(opacity = it) })
        if (brush.engine == BrushEngine.AIRBRUSH || brush.stamp != null) {
            adjust("Edge hardness", "${(brush.hardness * 100).roundToInt()}%", brush.hardness, 0f..1f, .01f,
                { brush.copy(hardness = it) })
        }
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Draw with finger", Modifier.weight(1f))
                Switch(fingerDrawing, onFingerDrawing)
            }
            Text("Pressure", style = MaterialTheme.typography.titleMedium)
        }
        adjust("Light-pressure size", "${(brush.pressureToSize.start * 100).roundToInt()}%",
            brush.pressureToSize.start, .01f..1f, .01f,
            { brush.copy(pressureToSize = brush.pressureToSize.copy(start = it)) })
        adjust("Light-pressure opacity", "${(brush.pressureToOpacity.start * 100).roundToInt()}%",
            brush.pressureToOpacity.start, .01f..1f, .01f,
            { brush.copy(pressureToOpacity = brush.pressureToOpacity.copy(start = it)) })
        if (brush.engine == BrushEngine.PENCIL) {
            item {
                Text("Pencil tilt", style = MaterialTheme.typography.titleMedium)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PencilTiltMode.entries.forEach { mode ->
                        FilterChip(brush.pencilTiltMode == mode, { onBrush(brush.copy(pencilTiltMode = mode)) },
                            label = { Text(if (mode == PencilTiltMode.GRADUAL) "Gradual" else "Shading switch") })
                    }
                }
            }
            adjust("Tilted size boost", "${(brush.pencilShadeSize * 100).roundToInt()}%",
                brush.pencilShadeSize, 0f..BrushPreset.MAX_PENCIL_SHADE_SIZE, .1f,
                { brush.copy(pencilShadeSize = it) })
            adjust("Side opacity", "${(brush.pencilShadeOpacity * 100).roundToInt()}%",
                brush.pencilShadeOpacity, .2f..1f, .01f,
                { brush.copy(pencilShadeOpacity = it) })
        }
        adjust("Spacing", "${(brush.spacing * 100).roundToInt()}%", brush.spacing, .001f..2f, .01f,
            { brush.copy(spacing = it) })
        adjust("Stabilization", "${(brush.stabilization * 100).roundToInt()}%", brush.stabilization, 0f..1f, .01f,
            { brush.copy(stabilization = it) })
        adjust("Speed taper", "${(brush.speedTaper * 100).roundToInt()}%", brush.speedTaper, 0f..1f, .01f,
            { brush.copy(speedTaper = it) })
        brush.stamp?.let { stamp ->
            item {
                Text("Shape and grain", style = MaterialTheme.typography.titleMedium)
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    StampShape.entries.filter { it != StampShape.IMAGE || stamp.shapeTexture != null }.forEach { shape ->
                        FilterChip(stamp.shape == shape, { onBrush(brush.copy(stamp = stamp.copy(shape = shape))) }, label = { Text(shape.name.lowercase()) })
                    }
                }
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    StampGrain.entries.filter { it != StampGrain.IMAGE || stamp.grainTexture != null }.forEach { grain ->
                        FilterChip(stamp.grain == grain, { onBrush(brush.copy(stamp = stamp.copy(grain = grain))) }, label = { Text(grain.name.lowercase()) })
                    }
                }
            }
            fun changed(value: StampBrush) = onBrush(brush.copy(stamp = value))
            fun parameter(label: String, value: Float, range: ClosedFloatingPointRange<Float>, update: (Float) -> StampBrush) {
                adjust(label, "${(value * 100).roundToInt() / 100f}", value, range, .01f) { brush.copy(stamp = update(it)) }
            }
            parameter("Aspect ratio", stamp.aspectRatio, .1f..1f) { stamp.copy(aspectRatio = it) }
            parameter("Rotation", stamp.rotationDegrees, -180f..180f) { stamp.copy(rotationDegrees = it) }
            parameter("Rotation jitter", stamp.rotationJitter, 0f..180f) { stamp.copy(rotationJitter = it) }
            parameter("Scatter", stamp.scatter, 0f..2f) { stamp.copy(scatter = it) }
            parameter("Size jitter", stamp.sizeJitter, 0f..1f) { stamp.copy(sizeJitter = it) }
            parameter("Opacity jitter", stamp.opacityJitter, 0f..1f) { stamp.copy(opacityJitter = it) }
            parameter("Flow", stamp.flow, .01f..1f) { stamp.copy(flow = it) }
            parameter("Tilt size", stamp.tiltSize, 0f..3f) { stamp.copy(tiltSize = it) }
            parameter("Start taper", stamp.startTaperPx, 0f..500f) { stamp.copy(startTaperPx = it) }
            parameter("Fade out", stamp.fadeOutPx, 0f..2000f) { stamp.copy(fadeOutPx = it) }
            parameter("Hue jitter", stamp.hueJitter, 0f..1f) { stamp.copy(hueJitter = it) }
            parameter("Saturation jitter", stamp.saturationJitter, 0f..1f) { stamp.copy(saturationJitter = it) }
            parameter("Grain scale", stamp.grainScale, 2f..512f) { stamp.copy(grainScale = it) }
            parameter("Grain depth", stamp.grainDepth, 0f..1f) { stamp.copy(grainDepth = it) }
            item {
                Row { Text("Follow direction", Modifier.weight(1f)); Switch(stamp.followDirection, { changed(stamp.copy(followDirection = it)) }) }
                Row { Text("Grain moves with stamp", Modifier.weight(1f)); Switch(stamp.grainPlacement == GrainPlacement.STAMP,
                    { changed(stamp.copy(grainPlacement = if (it) GrainPlacement.STAMP else GrainPlacement.CANVAS)) }) }
                Slider(stamp.count.toFloat(), { changed(stamp.copy(count = it.roundToInt().coerceIn(1, 8))) }, valueRange = 1f..8f, steps = 6)
                Text("${stamp.count} stamps per step")
            }
        }
        brush.ink?.let { ink ->
            item {
                Text("Ink tip", style = MaterialTheme.typography.titleMedium)
                Row(Modifier.horizontalScroll(rememberScrollState())) {
                    InkTexture.entries.forEach { texture -> FilterChip(ink.texture == texture,
                        { onBrush(brush.copy(ink = ink.copy(texture = texture, particles = ink.particles || texture == InkTexture.SOFT))) }, label = { Text(texture.name.lowercase()) }) }
                }
            }
            adjust("Aspect ratio", "${ink.aspectRatio}", ink.aspectRatio, .1f..1f, .01f, { brush.copy(ink = ink.copy(aspectRatio = it)) })
            adjust("Flow", "${ink.flow}", ink.flow, .01f..1f, .01f, { brush.copy(ink = ink.copy(flow = it)) })
        }
    }
}

/** A single draft owns every slider change until Done. Reset can be cancelled too. */
@Composable
fun BrushAdjustmentPanel(
    current: BrushPreset,
    baseline: BrushPreset,
    ownsDefault: Boolean,
    fingerDrawing: Boolean,
    cancel: () -> Unit,
    done: (BrushPreset, Boolean, Boolean) -> Unit,
    enabled: Boolean = true,
    extra: @Composable () -> Unit = {},
) {
    var draft by remember { mutableStateOf(current) }
    var finger by remember { mutableStateOf(fingerDrawing) }
    var replaceDefault by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        TipSwatch(draft, Modifier.fillMaxWidth().height(38.dp))
        extra()
        Box(Modifier.weight(1f)) {
            BrushSettingsPanel(draft, { draft = it }, finger, { finger = it })
        }
        if (ownsDefault) Row(verticalAlignment = Alignment.CenterVertically) {
            Checkbox(replaceDefault, { replaceDefault = it }, enabled = enabled)
            Text("Use these settings as my default", style = MaterialTheme.typography.bodySmall)
        }
        HorizontalDivider()
        Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            TextButton({ draft = baseline; replaceDefault = false }, enabled = enabled) { Text("Reset") }
            Spacer(Modifier.weight(1f))
            TextButton(cancel, enabled = enabled) { Text("Cancel") }
            Button({ done(draft, finger, replaceDefault) }, enabled = enabled) { Text("Done") }
        }
    }
}
