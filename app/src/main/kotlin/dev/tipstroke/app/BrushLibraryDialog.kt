package dev.tipstroke.app

import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import java.io.File

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import dev.tipstroke.ui.BrushCategoryManager
import dev.tipstroke.ui.BrushGroupMembers
import dev.tipstroke.ui.GroupAction
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.IntOffset
import kotlinx.coroutines.delay
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.ui.Alignment
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.tipstroke.core.model.*
import dev.tipstroke.core.drawing.PixelTool
import dev.tipstroke.drawing.android.BrushStrokePreviewView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

@Composable
internal fun BrushLibraryDialog(
    current: BrushPreset, onUse: (BrushPreset) -> Unit, onDismiss: () -> Unit,
    favoriteIds: List<String> = emptyList(), editBrushId: BrushId? = null,
    onCategoriesChanged: (List<BrushCategory>) -> Unit = {},
    onFavorites: (List<String>) -> Unit = {}, onLibraryChanged: (List<LibraryBrush>) -> Unit = {},
    initialGroupManagerOpen: Boolean = false,
) {
    val context = LocalContext.current
    val orderPreferences = remember { context.getSharedPreferences("tip-library-order", android.content.Context.MODE_PRIVATE) }
    var libraryOrder by remember { mutableStateOf(runCatching {
        val array = org.json.JSONArray(orderPreferences.getString("ids", "[]"))
        List(array.length()) { array.getString(it) }
    }.getOrDefault(emptyList())) }
    val library = remember { BrushLibrary(context) }
    val scope = rememberCoroutineScope()
    var brushes by remember { mutableStateOf<List<LibraryBrush>>(emptyList()) }
    var ready by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var choosingCreator by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf<LibraryBrush?>(null) }
    var deleting by remember { mutableStateOf<LibraryBrush?>(null) }
    var pendingExport by remember { mutableStateOf<LibraryBrush?>(null) }
    var section by remember { mutableStateOf("All tips") }
    val categoryStore = remember { BrushCategories(context) }
    var categories by remember { mutableStateOf(categoryStore.load()) }
    var managingCategories by remember { mutableStateOf(initialGroupManagerOpen) }
    var editingGroupId by remember { mutableStateOf<String?>(null) }
    var categorizing by remember { mutableStateOf<LibraryBrush?>(null) }
    var pendingPack by remember { mutableStateOf<ImportedBrushPack?>(null) }
    fun updateCategories(next: List<BrushCategory>) { categoryStore.save(next); categories = next; onCategoriesChanged(next) }
    LaunchedEffect(library) {
        val result = withContext(Dispatchers.IO) { runCatching { library.load() } }
        result.onSuccess {
            categories = categoryStore.load(it)
            brushes = it; ready = true; onLibraryChanged(it)
            if (editBrushId != null) editing = it.firstOrNull { entry -> entry.preset.id == editBrushId }
                ?: LibraryBrush(current).let { draft ->
                    if (BrushPreset.libraryBuiltIns.any { preset -> preset.id == current.id }) BrushLibrary.copyOf(draft) else draft
                }
        }
            .onFailure { message = "Could not load tips. Your saved library has been preserved." }
    }
    fun save(next: List<LibraryBrush>, after: () -> Unit = {}) {
        busy = true
        scope.launch {
            val result = withContext(Dispatchers.IO) { runCatching { library.save(next) } }
            busy = false
            result.onSuccess { brushes = next; onLibraryChanged(next); after() }
                .onFailure { message = it.message ?: "Could not save tips." }
        }
    }
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            busy = true
            scope.launch {
                val result = withContext(Dispatchers.IO) { runCatching {
                    val pack = BrushPack.read(requireNotNull(context.contentResolver.openInputStream(uri)))
                    require(pack.name == null || categories.size < 64) { "Remove a category before importing another pack." }
                    val imported = pack.brushes.map { item ->
                        val pixel = PixelTool.fromTipId(item.preset.id.value)
                        if (pixel == null) BrushLibrary.copyOf(item).copy(ownsDefault = false) else LibraryBrush(pixel.preset)
                    }
                    val next = brushes + imported.filter { PixelTool.fromTipId(it.preset.id.value) == null }
                    library.save(next)
                    Pair(next, pack.name?.let { BrushCategory(name = it, brushIds = imported.map { brush -> brush.preset.id.value }) })
                } }
                busy = false
                result.onSuccess { (next, category) ->
                    brushes = next; onLibraryChanged(next)
                    category?.let { updateCategories(categories + it); section = it.id }
                    message = if (category == null) "Tip imported as a new copy." else "Pack imported into ${category.name}."
                }
                    .onFailure { message = "Import failed: ${it.message ?: "Invalid tip file."}" }
            }
        }
    }
    val exporter = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val item = pendingExport
        pendingExport = null
        if (uri != null && item != null) {
            busy = true
            scope.launch {
                val result = withContext(Dispatchers.IO) { runCatching {
                    requireNotNull(context.contentResolver.openOutputStream(uri, "w")).use {
                        it.write(BrushPackage.encode(item).toByteArray(Charsets.UTF_8))
                    }
                } }
                busy = false
                message = result.fold({ "Tip exported. Share the .tipbrush file with another TipStroke user." },
                    { "Export failed: ${it.message ?: "Could not write file."}" })
            }
        }
    }
    val packExporter = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        val pack = pendingPack; pendingPack = null
        if (uri != null && pack != null) {
            busy = true
            scope.launch {
                val result = withContext(Dispatchers.IO) { runCatching {
                    val bytes = BrushPack.encode(requireNotNull(pack.name), pack.brushes).toByteArray(Charsets.UTF_8)
                    requireNotNull(context.contentResolver.openOutputStream(uri, "w")).use { it.write(bytes) }
                } }
                busy = false
                message = result.fold({ "Tip pack exported." }, { "Export failed: ${it.message}" })
            }
        }
    }
    Dialog(onDismissRequest = { if (!busy) onDismiss() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.widthIn(max = 1040.dp).fillMaxWidth().fillMaxHeight(.98f), shape = MaterialTheme.shapes.large) {
            dev.tipstroke.ui.LibraryGallery(brushes, current, categories, favoriteIds, libraryOrder, section, { section = it },
                ready, busy, message, android.os.Build.VERSION.SDK_INT >= 34, true,
                onOrder = { ids -> libraryOrder = ids; orderPreferences.edit().putString("ids", org.json.JSONArray(ids).toString()).apply() },
                onFavorites = onFavorites, updateCategories = ::updateCategories, onUse = onUse, onDismiss = onDismiss,
                onImport = { importer.launch(arrayOf("*/*")) }, onCreate = { choosingCreator = true }, onManage = { managingCategories = true },
                onExportGroup = { name, tips ->
                    pendingPack = ImportedBrushPack(name, tips)
                    packExporter.launch("${name.replace(Regex("[^a-zA-Z0-9 _-]"), "_")}.tipbrushpack")
                }, onEdit = { item, featured -> editing = if (featured) BrushLibrary.copyOf(item) else item },
                onCategorize = { categorizing = it }, onExport = { item ->
                    pendingExport = item
                    exporter.launch("${item.preset.displayName.replace(Regex("[^a-zA-Z0-9 _-]"), "_")}.tipbrush")
                }, onShare = { item ->
                    busy = true
                    scope.launch {
                        val result = withContext(Dispatchers.IO) { runCatching {
                            val directory = File(context.cacheDir, "shared-brushes").apply { mkdirs() }
                            // Keep a bounded cache without revoking recent shares immediately.
                            directory.listFiles()?.sortedByDescending { it.lastModified() }?.drop(19)?.forEach { it.delete() }
                            val file = File.createTempFile("brush-", ".tipbrush", directory)
                            file.writeText(BrushPackage.encode(item))
                            FileProvider.getUriForFile(context, "${context.packageName}.brush-files", file)
                        } }
                        busy = false
                        result.onSuccess { uri ->
                            runCatching {
                                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                                    type = "application/json"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    putExtra(Intent.EXTRA_SUBJECT, item.preset.displayName)
                                    clipData = ClipData.newRawUri("TipStroke tip", uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }, "Share tip"))
                            }.onFailure { message = "No sharing app is available. Use Export instead." }
                        }.onFailure { message = "Could not prepare tip for sharing." }
                    }
                }, onDuplicate = { item -> editing = BrushLibrary.copyOf(item).let { it.copy(preset = it.preset.copy(displayName = "${it.preset.displayName} copy".take(60))) } },
                onDelete = { deleting = it }, preview = { tip, modifier -> TipStrokeThumbnail(tip, modifier) },
                TipAction = { label, icon, enabled, click -> TipAction(label, icon, enabled, click) })

        }
    }
    if (managingCategories && ready) {
        val group = categories.firstOrNull { it.id == editingGroupId }
        if (group == null) {
            BrushCategoryManager(categories, ::updateCategories, { editingGroupId = it }, { managingCategories = false }) { action, label, enabled, click ->
                val icon = when (action) {
                    GroupAction.MEMBERS -> Icons.Outlined.Checklist
                    GroupAction.RENAME -> Icons.Outlined.Edit
                    GroupAction.EARLIER -> Icons.Outlined.KeyboardArrowUp
                    GroupAction.LATER -> Icons.Outlined.KeyboardArrowDown
                    GroupAction.REMOVE -> Icons.Outlined.Delete
                }
                ActionIconButton(onClick = click, label = label, enabled = enabled, icon = icon)
            }
        } else {
            val tips = (BrushPreset.libraryBuiltIns + PixelTool.presets + brushes.map { it.preset }).distinctBy { it.id }
            BrushGroupMembers(group, tips, { updated ->
                updateCategories(categories.map { if (it.id == updated.id) updated else it })
            }) { editingGroupId = null }
        }
    }
    categorizing?.let { BrushCategoryMembership(it, categories, ::updateCategories) { categorizing = null } }
    if (choosingCreator) AlertDialog(
        onDismissRequest = { choosingCreator = false }, title = { Text("Create a tip") },
        text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ActionIconButton(onClick = {
                choosingCreator = false; editing = BrushLibrary.copyOf(LibraryBrush(BrushPreset.Blank))
            }, modifier = Modifier.fillMaxWidth(), label = "Custom tip", icon = Icons.Outlined.Gesture)
            Text("Shape and grain, including your own images.", style = MaterialTheme.typography.bodySmall)
            ActionIconButton(onClick = {
                choosingCreator = false; editing = BrushLibrary.copyOf(LibraryBrush(BrushPreset.BlankInk))
            }, modifier = Modifier.fillMaxWidth(), label = "Jetpack Ink tip", icon = Icons.Outlined.Brush)
            Text("Native Ink shapes, textures, stamps and dynamics. Drawing requires Android 14 or newer.", style = MaterialTheme.typography.bodySmall)
        } }, confirmButton = {}, dismissButton = {
            ActionIconButton(onClick = { choosingCreator = false }, label = "Cancel", icon = Icons.Outlined.Close)
        })
    editing?.let { initial ->
        BrushCreatorDialog(initial, busy, message, onSave = { item ->
            val existing = brushes.any { it.preset.id == item.preset.id }
            val next = if (existing) brushes.map { if (it.preset.id == item.preset.id) item.copy(resetPreset = it.resetPreset ?: it.preset, ownsDefault = it.ownsDefault) else it } else brushes + item
            save(next) {
                editing = null
                val inkGroup = categories.find { it.id == "builtin-ink" }
                if (item.preset.ink != null && inkGroup != null &&
                    (item.preset.id.value in inkGroup.brushIds || (!existing && inkGroup.brushIds.size < 200))) {
                    if (item.preset.id.value !in inkGroup.brushIds) updateCategories(categories.map {
                        if (it.id == inkGroup.id) it.copy(brushIds = it.brushIds + item.preset.id.value) else it
                    })
                    section = inkGroup.id
                } else section = "My tips"
                if (item.preset.ink == null || android.os.Build.VERSION.SDK_INT >= 34) {
                    BrushPreferences(context).save(item.preset, item.preset.creatorTuning())
                    onUse(item.preset); message = "Tip saved and selected."
                } else message = "Tip saved. Drawing with it requires Android 14 or newer."
            }
        }, onDismiss = { editing = null })
    }
    deleting?.let { item ->
        AlertDialog(onDismissRequest = { if (!busy) deleting = null }, title = { Text("Delete ${item.preset.displayName}?") },
            text = { Text("This removes the tip from your library. Existing drawings keep their painted strokes.") },
            confirmButton = { TipAction("Delete", Icons.Outlined.DeleteOutline, enabled = !busy, onClick = { save(brushes.filterNot { it.preset.id == item.preset.id }) { deleting = null; onFavorites(favoriteIds - item.preset.id.value); updateCategories(categories.map { it.copy(brushIds = it.brushIds - item.preset.id.value) }) } }) },
            dismissButton = { TipAction("Cancel", Icons.Outlined.Close, enabled = !busy, onClick = { deleting = null }) })
    }
}

@Composable
internal fun LegacyBrushCreatorDialog(initial: LibraryBrush, busy: Boolean, message: String?, onSave: (LibraryBrush) -> Unit, onDismiss: () -> Unit, onConvert: () -> Unit) {
    val previewColor = LocalTipPreviewColor.current
    var draft by remember(initial) { mutableStateOf(initial) }
    val p = draft.preset
    fun update(preset: BrushPreset) { draft = draft.copy(preset = preset) }
    @Composable fun CreatorSlider(label: String, value: Float, range: ClosedFloatingPointRange<Float>, actualSize: Boolean = false, at: (Float) -> BrushPreset) {
        TipPreviewSlider(label, value, range, at, actualSize = actualSize) { update(at(it)) }
    }
    Dialog(onDismissRequest = { if (!busy) onDismiss() }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.widthIn(max = 720.dp).fillMaxWidth().fillMaxHeight(.96f), shape = MaterialTheme.shapes.large) {
            Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Tip Studio", style = MaterialTheme.typography.headlineSmall)
                message?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                AndroidView(factory = { BrushStrokePreviewView(it) }, update = {
                    it.setPreview(p, false, p.opacity, previewColor, usePresetSize = true)
                }, modifier = Modifier.fillMaxWidth().height(110.dp).background(tipPreviewBackground(previewColor)))
                Text("Native stroke preview · pressure and tilt vary across the sample", style = MaterialTheme.typography.bodySmall)
                Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(p.displayName, { update(p.copy(displayName = it.take(60))) }, label = { Text("Tip name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(draft.author, { draft = draft.copy(author = it.take(80)) }, label = { Text("Creator name (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(draft.description, { draft = draft.copy(description = it.take(1000)) }, label = { Text("Description / sharing terms") }, modifier = Modifier.fillMaxWidth())
                    TipAction("Design with shape & grain", Icons.Outlined.Texture, onClick = onConvert)
                    Text("Tip engine", style = MaterialTheme.typography.titleSmall)
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        BrushEngine.entries.forEach { engine ->
                            FilterChip(p.engine == engine, { update(p.copy(engine = engine)) }, label = { Text(engine.name.lowercase().replaceFirstChar { it.uppercase() }) })
                        }
                    }
                    CreatorSlider("Size (px)", p.baseSizePx, 2f..65536f, actualSize = true) { p.copy(baseSizePx = it) }
                    CreatorSlider("Opacity", p.opacity, .05f..1f) { p.copy(opacity = it) }
                    if (p.engine == BrushEngine.AIRBRUSH) CreatorSlider("Edge hardness", p.hardness, 0f..1f) { p.copy(hardness = it) }
                    Text("Pressure → size", style = MaterialTheme.typography.titleSmall)
                    CreatorSlider("Light-pressure size", p.pressureToSize.start, .01f..1f) { p.copy(pressureToSize = p.pressureToSize.copy(start = it)) }
                    CreatorSlider("Size response exponent", p.pressureToSize.exponent, .25f..2f) { p.copy(pressureToSize = p.pressureToSize.copy(exponent = it)) }
                    Text("Pressure → opacity", style = MaterialTheme.typography.titleSmall)
                    CreatorSlider("Light-pressure opacity", p.pressureToOpacity.start, .01f..1f) { p.copy(pressureToOpacity = p.pressureToOpacity.copy(start = it)) }
                    CreatorSlider("Opacity response exponent", p.pressureToOpacity.exponent, .25f..2f) { p.copy(pressureToOpacity = p.pressureToOpacity.copy(exponent = it)) }
                    Text("Set a light-pressure value to 1 to disable that pressure response. Lower exponents respond faster to light pressure.", style = MaterialTheme.typography.bodySmall)
                    CreatorSlider("Speed taper", p.speedTaper, 0f..1f) { p.copy(speedTaper = it) }
                    if (p.engine == BrushEngine.PENCIL) {
                        Text("Pencil point, texture and tilt", style = MaterialTheme.typography.titleSmall)
                        CreatorSlider("Point size", p.pencilPointSize, .5f..2f) { p.copy(pencilPointSize = it) }
                        CreatorSlider("Graphite grain", p.pencilGrain, 0f..1f) { p.copy(pencilGrain = it) }
                        Row {
                            PencilTiltMode.entries.forEach { mode ->
                                FilterChip(p.pencilTiltMode == mode, { update(p.copy(pencilTiltMode = mode)) }, label = { Text(if (mode == PencilTiltMode.GRADUAL) "Gradual" else "Shading switch") })
                            }
                        }
                        if (p.pencilTiltMode == PencilTiltMode.GRADUAL) {
                            CreatorSlider("Tilt sensitivity", p.pencilTiltSensitivity, 0f..1f) { p.copy(pencilTiltSensitivity = it) }
                        } else {
                            CreatorSlider("Shading starts (degrees)", Math.toDegrees(p.pencilShadeStartRadians.toDouble()).toFloat(),
                                Math.toDegrees(BrushPreset.MIN_PENCIL_SHADE_START_RADIANS.toDouble()).toFloat()..Math.toDegrees(BrushPreset.MAX_PENCIL_SHADE_START_RADIANS.toDouble()).toFloat()) {
                                p.copy(pencilShadeStartRadians = Math.toRadians(it.toDouble()).toFloat().coerceIn(BrushPreset.MIN_PENCIL_SHADE_START_RADIANS, BrushPreset.MAX_PENCIL_SHADE_START_RADIANS))
                            }
                            CreatorSlider("Transition (degrees)", Math.toDegrees(p.pencilShadeTransitionRadians.toDouble()).toFloat(),
                                Math.toDegrees(BrushPreset.MIN_PENCIL_SHADE_TRANSITION_RADIANS.toDouble()).toFloat()..Math.toDegrees(BrushPreset.MAX_PENCIL_SHADE_TRANSITION_RADIANS.toDouble()).toFloat()) {
                                p.copy(pencilShadeTransitionRadians = Math.toRadians(it.toDouble()).toFloat().coerceIn(BrushPreset.MIN_PENCIL_SHADE_TRANSITION_RADIANS, BrushPreset.MAX_PENCIL_SHADE_TRANSITION_RADIANS))
                            }
                            Text("Full shading at ${Math.toDegrees(p.pencilShadeEndRadians().toDouble()).roundToInt()}° (capped at 69°).", style = MaterialTheme.typography.bodySmall)
                        }
                        CreatorSlider("Tilted size boost", p.pencilShadeSize, 0f..4f) { p.copy(pencilShadeSize = it) }
                        CreatorSlider("Side opacity", p.pencilShadeOpacity, .2f..1f) { p.copy(pencilShadeOpacity = it) }
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    TipAction("Cancel", Icons.Outlined.Close, enabled = !busy, onClick = onDismiss)
                    TipAction("Save and use", Icons.Outlined.Check, enabled = !busy && p.displayName.isNotBlank(), onClick = { onSave(draft.copy(preset = p.copy(displayName = p.displayName.trim()))) })
                }
            }
        }
    }
}
