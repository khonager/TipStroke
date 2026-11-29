package dev.tipstroke.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import dev.tipstroke.core.canvas.CanvasPreset

interface CanvasPresetPreferences {
    fun saved(): List<CanvasPreset>
    fun favoriteIds(): List<String>
    fun defaultId(): String
    fun setDefault(id: String)
    fun setFavorites(ids: List<String>)
    fun add(name: String, width: Int, height: Int): CanvasPreset
    fun remove(id: String)
}

@Composable
private fun PresetAction(label: String, icon: ImageVector, enabled: Boolean = true, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled) { Icon(icon, label) }
}

@Composable
fun NewDrawingDialog(builtIns: List<CanvasPreset>, preferences: CanvasPresetPreferences, onDismiss: () -> Unit,
    onCreate: (String, Int, Int) -> Unit, layerCapacity: (Int, Int) -> Int, fromImage: (() -> Unit)? = null) {
    var saved by remember { mutableStateOf(preferences.saved()) }
    var defaultId by remember { mutableStateOf(preferences.defaultId()) }
    var favorites by remember { mutableStateOf(preferences.favoriteIds()) }
    val initial = (builtIns + saved).firstOrNull { it.id == defaultId } ?: builtIns.first()
    var selectedId by remember { mutableStateOf<String?>(initial.id) }
    var name by remember { mutableStateOf("Untitled drawing") }
    var width by remember { mutableStateOf(initial.widthPx.toString()) }
    var height by remember { mutableStateOf(initial.heightPx.toString()) }
    var presetName by remember { mutableStateOf("") }
    val validWidth = width.toIntOrNull()?.takeIf { it in 16..8192 }
    val validHeight = height.toIntOrNull()?.takeIf { it in 16..8192 }
    fun select(preset: CanvasPreset) {
        selectedId = preset.id
        width = preset.widthPx.toString()
        height = preset.heightPx.toString()
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false),
        modifier = Modifier.widthIn(max = 720.dp).fillMaxWidth().padding(16.dp),
        title = { Text("New drawing") },
        text = {
            Column(Modifier.heightIn(max = 540.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (fromImage != null) OutlinedButton(onClick = fromImage) { Text("From image") }
                OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("Name") }, singleLine = true)
                dev.tipstroke.ui.ResolutionBrowser(
                    presets = builtIns + saved, selectedId = selectedId, favorites = favorites,
                    onSelect = { select(it) },
                    onFavorites = { favorites = it; preferences.setFavorites(it) },
                    customPreview = if (validWidth != null && validHeight != null)
                        CanvasPreset("custom-preview", "Custom", validWidth, validHeight, "Custom") else null,
                )
                saved.firstOrNull { it.id == selectedId }?.let { selected ->
                    PresetAction(onClick = {
                        preferences.remove(selected.id)
                        saved = preferences.saved()
                        favorites = preferences.favoriteIds()
                        defaultId = preferences.defaultId()
                        select(builtIns.first())
                    }, label = "Remove saved preset", icon = Icons.Outlined.Delete)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(width, { width = it.filter(Char::isDigit); selectedId = null }, Modifier.weight(1f), label = { Text("Width px") }, singleLine = true, keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Number))
                    OutlinedTextField(height, { height = it.filter(Char::isDigit); selectedId = null }, Modifier.weight(1f), label = { Text("Height px") }, singleLine = true, keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Number))
                }
                if (validWidth != null && validHeight != null) Text(
                    "1/${layerCapacity(validWidth, validHeight)} Layers · smaller canvases allow more layers",
                    style = MaterialTheme.typography.labelMedium)
                Text("Each side: 16–8192 px. Drawings use sparse tiles, so empty areas take little space.", style = MaterialTheme.typography.bodySmall)
                if (selectedId == null) {
                    OutlinedTextField(presetName, { presetName = it }, Modifier.fillMaxWidth(), label = { Text("Custom preset name") }, singleLine = true)
                    PresetAction(
                        onClick = {
                            val preset = preferences.add(presetName, validWidth!!, validHeight!!)
                            saved = preferences.saved()
                            select(preset)
                            presetName = ""
                        },
                        enabled = validWidth != null && validHeight != null && presetName.isNotBlank(), label = "Save custom preset", icon = Icons.Outlined.Save)
                }
                selectedId?.let { id ->
                    if (id != defaultId) PresetAction(onClick = { preferences.setDefault(id); defaultId = id }, label = "Set as default", icon = Icons.Outlined.Star)
                    else Text("★ Default preset", style = MaterialTheme.typography.labelMedium)
                }
            }
        },
        confirmButton = { PresetAction(onClick = { onCreate(name.ifBlank { "Untitled drawing" }, validWidth!!, validHeight!!) }, enabled = validWidth != null && validHeight != null, label = "Create", icon = Icons.Outlined.Add) },
        dismissButton = { PresetAction(label = "Cancel", icon = Icons.Outlined.Close, onClick = onDismiss) },
    )
}
