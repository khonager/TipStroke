package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

@Composable
fun CanvasResizePanel(
    width: Int, height: Int, originalWidth: Int, originalHeight: Int,
    changed: Boolean, reducing: Boolean, layerAllowance: (Int, Int) -> Int,
    onCancel: () -> Unit, onReset: () -> Unit, onApply: () -> Unit,
    onReduce: (Int) -> Unit, modifier: Modifier = Modifier,
) {
    var resolutionOpen by rememberSaveable { mutableStateOf(false) }
    var divisor by rememberSaveable { mutableIntStateOf(2) }
    Surface(modifier.widthIn(max = 520.dp), shape = RoundedCornerShape(20.dp),
        tonalElevation = 8.dp, shadowElevation = 8.dp) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally) {
            Text("Resize canvas · $width × $height px", style = MaterialTheme.typography.titleSmall)
            Text("Drag an edge or corner to add or crop paper", style = MaterialTheme.typography.bodySmall)
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { resolutionOpen = true }) { Text("Resolution…") }
                TextButton(onClick = onCancel) { Text("Cancel") }
                TextButton(onClick = onReset, enabled = changed) { Text("Reset") }
                TextButton(onClick = onApply, enabled = changed) { Text("Apply") }
            }
        }
    }
    if (!resolutionOpen) return
    val targetWidth = (originalWidth + divisor - 1) / divisor
    val targetHeight = (originalHeight + divisor - 1) / divisor
    AlertDialog(
        onDismissRequest = { if (!reducing) resolutionOpen = false },
        title = { Text("Reduce drawing resolution") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Scale the entire drawing and all animation frames. Layers stay separate. This removes pixel detail and clears undo history. Export a project copy first if you need the original resolution.")
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for (choice in listOf(2, 4)) {
                        FilterChip(selected = divisor == choice, enabled = !reducing,
                            onClick = { divisor = choice }, label = { Text("${100 / choice}%") })
                    }
                }
                Text("$originalWidth × $originalHeight → $targetWidth × $targetHeight px")
                Text("Layer allowance: ${layerAllowance(targetWidth, targetHeight)} · Raster pixels: ${(100.0 / divisor / divisor).roundToInt()}% of original")
                Text("Image and video source files keep their original quality. Their placement scales with the drawing.", style = MaterialTheme.typography.bodySmall)
                if (reducing) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            TextButton(onClick = { onReduce(divisor) }, enabled = !reducing && targetWidth >= 16 && targetHeight >= 16) {
                Text("Reduce resolution")
            }
        },
        dismissButton = { TextButton(onClick = { resolutionOpen = false }, enabled = !reducing) { Text("Cancel") } },
    )
}
