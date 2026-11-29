@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)

package dev.tipstroke.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.foundation.Image
import androidx.compose.ui.graphics.toComposeImageBitmap
import androidx.compose.ui.layout.ContentScale
import kotlinx.cinterop.readBytes
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.ByteVar
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.skia.Image as SkiaImage
import platform.Foundation.NSData
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.ComposeUIViewController
import dev.tipstroke.core.drawing.PixelTool
import dev.tipstroke.core.editor.NativeBrush
import dev.tipstroke.core.brush.BrushCategory
import dev.tipstroke.core.brush.BrushCategoriesData
import dev.tipstroke.core.brush.BrushPackage
import dev.tipstroke.core.brush.LibraryBrush
import dev.tipstroke.core.brush.BrushCollection
import kotlin.uuid.Uuid
import kotlin.io.encoding.Base64
import dev.tipstroke.core.model.*
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import dev.tipstroke.core.brush.TipDock
import androidx.compose.ui.viewinterop.UIKitView
import androidx.compose.ui.viewinterop.UIKitInteropInteractionMode
import androidx.compose.ui.viewinterop.UIKitInteropProperties
import platform.UIKit.UIView
import platform.UIKit.UIViewController
import platform.Foundation.NSUserDefaults

/** Commands/settings only. UIKit owns touches, wet paint, tiles and viewport transforms. */
interface AppleBrushLibraryActions {
    fun createTestPad(): UIView
    fun setTestBrush(pad: UIView, brush: NativeBrush)
    fun openTipSlot(slot: Int)
    fun librarySaved(data: String)
    fun pickedTip(id: String, eraser: Boolean)
    fun closePicker()
    fun openLibrary(slot: Int)
    fun importFromFile()
    fun exportToFile(data: String, name: String, share: Boolean)
}

interface ApplePaperActions {
    fun applyPaper(red: Float, green: Float, blue: Float, opacity: Float)
}

interface AppleAssistActions {
    fun changeAssists(inside: Boolean, elastic: Boolean, copies: Int, perspective: Int)
    fun placeGuide(index: Int)
    fun editGuideCoordinates()
}

interface AppleAdjustmentActions {
    fun cancelAdjustment()
    fun previewEffect(value: dev.tipstroke.core.effects.RasterEffectSettings, finished: (String?) -> Unit)
    fun applyEffect()
    fun previewMask(output: String, recipe: dev.tipstroke.core.editor.NativeColorizeRecipe)
}

interface AppleExportActions {
    fun showStillExport()
    fun exportAnimation(format: String, scale: Float, fileName: String, smooth: Boolean, destination: String)
    fun cancelExport()
    fun exportDrawing(format: String, quality: Int, scale: Float, transparent: Boolean, fileName: String, destination: String)
}

interface AppleLayerBlendActions {
    fun blendChanged(mode: String)
}

interface AppleEditorActions {
    fun strokePreview(brush: NativeBrush, eraser: Boolean): NSData?
    fun eraserChanged()
    fun brushChanged(brush: NativeBrush)
    fun colorChanged(red: Float, green: Float, blue: Float)
    fun fingerDrawingChanged(enabled: Boolean)
    fun swatchDrag(x: Float, y: Float, red: Float, green: Float, blue: Float, ended: Boolean, cancelled: Boolean)
}

@OptIn(kotlin.uuid.ExperimentalUuidApi::class)
class AppleEditorBridge(private val actions: AppleEditorActions) {
    private var library by mutableStateOf(emptyList<LibraryBrush>())
    private var brush by mutableStateOf(BrushPreset.Ink)
    private var color by mutableStateOf(RgbaColor(0f, 0f, 0f))
    private var fingerDrawing by mutableStateOf(true)
    private var mode by mutableStateOf(ColorPickerMode.HSV_WHEEL)
    private var drawingColors by mutableStateOf(emptyList<RgbaColor>())
    private var paletteCount by mutableIntStateOf(4)
    private val defaults = NSUserDefaults.standardUserDefaults
    private var pins by mutableStateOf(defaults.stringArrayForKey("tip.pins")?.filterIsInstance<String>() ?: BrushPreset.builtIns.map { it.id.value })
    private var dock by mutableStateOf(TipDock.load(defaults.stringForKey("tip.dockSlots"),
        (defaults.stringArrayForKey("tip.dockPins") ?: defaults.stringArrayForKey("tip.pins"))?.filterIsInstance<String>()
    ).also { if (defaults.stringForKey("tip.dockSlots") == null) defaults.setObject(it.encode(), forKey = "tip.dockSlots") })
    private val allTips get() = BrushPreset.libraryBuiltIns + PixelTool.presets + library.map { it.preset }
    private val orderedDockTips by derivedStateOf { dock.ordered(allTips.map { it.id.value }.toSet()) }
    val dockTipCount: Int get() = orderedDockTips.size
    private fun saveDock(next: TipDock) {
        dock = next
        defaults.setObject(next.encode(), forKey = "tip.dockSlots")
    }
    private fun replaceSlot(slot: Int, id: String) {
        if (slot >= 0) saveDock(dock.replace(slot, id, allTips.map { it.id.value }.toSet()))
    }
    private var activeDockTip by mutableStateOf<String?>(null)
    fun setDockSelection(id: String?) { activeDockTip = id }
    private val drawingPosition = TipPickerPosition().apply { open("All") }
    private val eraserPosition = TipPickerPosition()
    fun currentDrawingBrush() = NativeBrush(brush)
    private fun eraserSource(): BrushPreset {
        val id = defaults.stringForKey("tip.eraser")
        val preset = (BrushPreset.libraryBuiltIns + library.map { it.preset }).find { it.id.value == id } ?: BrushPreset.Ink
        val saved = defaults.stringForKey("tip.eraserTuning." + preset.id.value)
        return saved?.let { runCatching { BrushPackage.decode(it).preset }.getOrNull() } ?: preset
    }
    fun eraserBrush(): NativeBrush = NativeBrush(eraserSource()).asEraser()
    private fun saveEraser(value: BrushPreset) {
        defaults.setObject(BrushPackage.encode(LibraryBrush(value)), forKey = "tip.eraserTuning." + value.id.value)
    }
    fun setEraserAdjustment(size: Float, opacity: Float) {
        saveEraser(eraserSource().copy(baseSizePx = size, opacity = opacity))
    }
    private var groups by mutableStateOf(loadGroups())
    private fun loadGroups(): List<BrushCategory> {
        defaults.stringForKey("tip.groups.v2")?.let { data ->
            runCatching { BrushCategoriesData.decode(data) }.getOrNull()?.let { return it }
        }
        val legacy = defaults.dictionaryForKey("tip.groups").orEmpty().entries.mapNotNull { (key, value) ->
            val name = key as? String ?: return@mapNotNull null
            BrushCategory(name = name, brushIds = (value as? List<*>)?.filterIsInstance<String>().orEmpty().distinct().take(200))
        }.sortedBy { it.name }.take(64)
        return legacy + BrushCategoriesData.defaults().filter { default ->
            legacy.none { it.name.equals(default.name, true) }
        }.take(64 - legacy.size)
    }
    private fun saveGroups(value: List<BrushCategory>) {
        defaults.setObject(BrushCategoriesData.encode(value), forKey = "tip.groups.v2")
        groups = value
    }
    fun dockGroups(): List<BrushCategory> {
        val ids = (BrushPreset.libraryBuiltIns + library.map { it.preset }).map { it.id.value }.toSet()
        return groups.filter { it.showInDock }.map { it.copy(brushIds = it.brushIds.filter(ids::contains)) }
            .filter { it.brushIds.isNotEmpty() }
    }
    fun dockBrushNames(): Map<String, String> =
        (BrushPreset.libraryBuiltIns + library.map { it.preset }).associate { it.id.value to it.displayName }

    private var brushInitialized = false
    private var history by mutableStateOf(decodeColors(defaults.stringForKey("colors.recent").orEmpty()).take(10))
    private val shelf = ColorShelf(defaults.stringForKey("colors.saved").orEmpty(),
        defaults.integerForKey("colors.slots").toInt().takeIf { it in 2..16 } ?: 4, defaults.boolForKey("colors.sourceRecent")) { data, slots, recent ->
        defaults.setObject(data, forKey = "colors.saved"); defaults.setInteger(slots.toLong(), forKey = "colors.slots")
        defaults.setBool(recent, forKey = "colors.sourceRecent")
    }

    fun brushData(): String = BrushPackage.encode(LibraryBrush(brush))
    fun restoreBrush(data: String): Boolean {
        val restored = runCatching { BrushPackage.decode(data).preset }.getOrNull() ?: return false
        updateBrush(restored.copy(baseSizePx = restored.baseSizePx.coerceIn(2f, 512f)))
        return true
    }
    fun selectBrush(id: String) {
        val preset = (BrushPreset.libraryBuiltIns + library.map { it.preset }).firstOrNull { it.id.value == id } ?: BrushPreset.Ink
        selectPreset(preset)
    }
    private fun selectPreset(preset: BrushPreset) {
        val saved = defaults.stringForKey("tip.tuning." + preset.id.value)
        val tuned = saved?.let { runCatching { BrushPackage.decode(it).preset }.getOrNull() }
        updateBrush(tuned?.takeIf { it.id == preset.id } ?: preset)
    }
    private fun updateBrush(value: BrushPreset) {
        if (brushInitialized && brush.id != value.id) defaults.setObject(brushData(), forKey = "tip.tuning." + brush.id.value)
        brushInitialized = true
        brush = value
        actions.brushChanged(NativeBrush(value))
    }
    fun setColor(red: Float, green: Float, blue: Float) { color = RgbaColor(red, green, blue) }
    fun setDrawingColors(data: String) { drawingColors = decodeColors(data).take(8) }
    fun recordColor() {
        history = (listOf(color) + history).distinct().take(10)
        defaults.setObject(encodeColors(history), forKey = "colors.recent")
    }
    fun restore(id: String, size: Float, opacity: Float, finger: Boolean) {
        val preset = (BrushPreset.libraryBuiltIns + library.map { it.preset }).firstOrNull { it.id.value == id } ?: BrushPreset.Ink
        updateBrush(preset.copy(baseSizePx = if (size.isFinite()) size.coerceIn(2f, 512f) else preset.baseSizePx,
            opacity = if (opacity.isFinite()) opacity.coerceIn(.05f, 1f) else preset.opacity))
        fingerDrawing = finger
        actions.fingerDrawingChanged(finger)
    }
    fun setFingerDrawing(enabled: Boolean) {
        fingerDrawing = enabled
        actions.fingerDrawingChanged(enabled)
    }

    fun setDrawingAdjustment(size: Float, opacity: Float) {
        // The native tool stays active (including shape and smudge modes).
        brush = brush.copy(baseSizePx = size.coerceIn(2f, 512f), opacity = opacity.coerceIn(.05f, 1f))
    }

    fun restoreLibrary(data: String): Boolean {
        val decoded = runCatching { BrushCollection.decodeLocal(data) }.getOrNull() ?: return false
        if (decoded.any { item -> BrushPreset.libraryBuiltIns.any { it.id == item.preset.id } }) return false
        library = decoded; return true
    }
    fun importBrushes(data: String): Boolean = runCatching {
        val pack = BrushCollection.decodeImport(data)
        require(pack.group == null || groups.size < 64)
        val imported = pack.brushes.map { item ->
            PixelTool.fromTipId(item.preset.id.value)?.let { LibraryBrush(it.preset) }
                ?: item.copy(preset = item.preset.copy(id = BrushId("custom-${Uuid.random()}")))
        }
        val next = library + imported.filter { PixelTool.fromTipId(it.preset.id.value) == null }
        BrushCollection.encodeLocal(next)
        pack.group?.let { saveGroups(groups + BrushCategory(name = it, brushIds = imported.map { tip -> tip.preset.id.value })) }
        library = next
        true
    }.getOrDefault(false)
    fun setTexture(encoded: String, width: Int, height: Int, grain: Boolean): Boolean = runCatching {
        require(encoded.length <= 90000)
        val texture = BrushTexture(width, height, Base64.decode(encoded))
        val stamp = brush.stamp ?: StampBrush()
        val updated = if (grain) stamp.copy(grain = StampGrain.IMAGE, grainTexture = texture)
            else stamp.copy(shape = StampShape.IMAGE, shapeTexture = texture)
        updateBrush(brush.copy(engine = BrushEngine.INK, ink = null, stamp = updated))
        true
    }.getOrDefault(false)
    fun editTexture(grain: Boolean, rotate: Boolean) {
        val stamp = brush.stamp ?: return
        val source = (if (grain) stamp.grainTexture else stamp.shapeTexture) ?: return
        val changed = if (rotate) source.rotated() else source.inverted()
        updateBrush(brush.copy(stamp = if (grain) stamp.copy(grainTexture = changed) else stamp.copy(shapeTexture = changed)))
    }
    fun libraryData(): String = BrushCollection.encodeLocal(library)
    @Composable
    private fun BrushTheme(eraser: Boolean = false, content: @Composable () -> Unit) {
        CompositionLocalProvider(LocalStrokePreview provides { tip, modifier ->
            val image by produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, tip, eraser) {
                value = withContext(Dispatchers.Default) {
                    val data = actions.strokePreview(NativeBrush(tip), eraser) ?: return@withContext null
                    val bytes = data.bytes?.reinterpret<ByteVar>()?.readBytes(data.length.toInt())
                    bytes?.let { SkiaImage.makeFromEncoded(it).toComposeImageBitmap() }
                }
            }
            Box(modifier.background(Color(0xff303238))) {
                image?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit) }
            }
        }) { TipStrokeTheme(content) }
    }

    fun paperController(red: Float, green: Float, blue: Float, alpha: Float, callbacks: ApplePaperActions): UIViewController = ComposeUIViewController {
        TipStrokeTheme {
            var selected by remember { mutableStateOf(RgbaColor(red, green, blue)) }
            var opacity by remember { mutableFloatStateOf(alpha) }
            var picker by remember { mutableStateOf(ColorPickerMode.HSV_WHEEL) }
            BoxWithConstraints(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                ColorPickerPanel(selected, picker, emptyList(), 0, colorHistory = emptyList(), onColorSelected = { selected = it },
                    onModeChanged = { picker = it }, onPaletteColorCountChanged = {}, onClearHistory = {}, compact = maxHeight < 620.dp,
                    title = "Canvas background", showOriginalImageColors = false, showPaletteAndHistory = false, footer = {
                        Text("Background opacity · ${(opacity * 100).toInt()}%")
                        Slider(opacity, { opacity = it })
                        TextButton(onClick = { callbacks.applyPaper(selected.red, selected.green, selected.blue, opacity) }) { Text("Done") }
                    })
            }
        }
    }

    fun assistsController(inside: Boolean, elastic: Boolean, copies: Int, perspective: Int, callbacks: AppleAssistActions): UIViewController = ComposeUIViewController {
        var assists by remember { mutableStateOf(dev.tipstroke.core.drawing.BrushAssists(inside, elastic)) }
        var mirrors by remember { mutableIntStateOf(copies.coerceAtLeast(1)) }
        var ruler by remember { mutableStateOf(dev.tipstroke.core.geometry.PerspectiveMode.entries[perspective]) }
        fun apply() = callbacks.changeAssists(assists.paintInside, assists.elasticLine, mirrors, ruler.ordinal)
        TipStrokeTheme {
            Surface {
                Column(Modifier.verticalScroll(rememberScrollState()).padding(12.dp)) {
                    DrawingAssistsMenu(assists, { assists = it; apply() }, mirrors, { mirrors = it; apply() },
                        { callbacks.placeGuide(-1) }, ruler, { ruler = it; apply() }, callbacks::placeGuide)
                    if (ruler.ordinal > 0) TextButton(onClick = callbacks::editGuideCoordinates) { Text("Vanishing point coordinates") }
                }
            }
        }
    }

    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    fun effectController(callbacks: AppleAdjustmentActions): UIViewController = ComposeUIViewController(configure = { opaque = false }) {
        TipStrokeTheme { RasterEffectControls(callbacks::previewEffect, callbacks::applyEffect, callbacks::cancelAdjustment) }
    }

    fun maskController(output: String, recipe: dev.tipstroke.core.editor.NativeColorizeRecipe, callbacks: AppleAdjustmentActions): UIViewController = ComposeUIViewController {
        var mask by remember { mutableStateOf(dev.tipstroke.core.effects.ColorizeMaskCodec.decode(recipe.encode())) }
        AdjustmentSheet("Colorize mask", callbacks::cancelAdjustment, {
            callbacks.previewMask(output, dev.tipstroke.core.editor.NativeColorizeRecipe(recipe.lineArtId, recipe.hintsId, mask.gap, mask.threshold))
        }) { ColorizeMaskControls(mask, true) { mask = it } }
    }

    @Composable
    private fun AdjustmentSheet(title: String, cancel: () -> Unit, preview: () -> Unit, content: @Composable () -> Unit) {
        TipStrokeTheme {
            Surface {
                Column(Modifier.safeDrawingPadding().verticalScroll(rememberScrollState()).padding(16.dp)) {
                    Text(title, style = MaterialTheme.typography.titleLarge)
                    content()
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                        TextButton(onClick = cancel) { Text("Cancel") }
                        Button(onClick = preview) { Text("Preview") }
                    }
                }
            }
        }
    }

    fun exportController(name: String, width: Int, height: Int, animated: Boolean, hasMedia: Boolean, callbacks: AppleExportActions): UIViewController = ComposeUIViewController {
        TipStrokeTheme {
            Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                if (animated) AnimationExportSheet(name, width, height, callbacks::cancelExport, callbacks::showStillExport, hasMedia) {
                    callbacks.exportAnimation(it.format.extension, it.scale, it.fileName, it.timing == MediaExportTiming.SMOOTH_VIDEO, it.destination.name)
                } else ExportDrawingSheet(name, width, height, callbacks::cancelExport) {
                    callbacks.exportDrawing(it.format.extension, it.quality, it.scale, it.transparent, it.fileName, it.destination.name)
                }
            }
        }
    }

    fun libraryController(callbacks: AppleBrushLibraryActions, openGroups: Boolean, slot: Int): UIViewController = ComposeUIViewController {
        BrushTheme {
            Surface(Modifier.fillMaxSize()) {
                var manage by remember { mutableStateOf(openGroups) }
                var editing by remember { mutableStateOf<String?>(null) }
                if (manage) {
                    val group = groups.find { it.id == editing }
                    if (group == null) {
                        BrushCategoryManager(groups, ::saveGroups, { editing = it }, { manage = false }) { action, label, enabled, click ->
                            val icon = when (action) {
                                GroupAction.MEMBERS -> Icons.Outlined.Checklist
                                GroupAction.RENAME -> Icons.Outlined.Edit
                                GroupAction.EARLIER -> Icons.Outlined.KeyboardArrowUp
                                GroupAction.LATER -> Icons.Outlined.KeyboardArrowDown
                                GroupAction.REMOVE -> Icons.Outlined.Delete
                            }
                            IconButton(onClick = click, enabled = enabled) { Icon(icon, label) }
                        }
                    } else {
                        BrushGroupMembers(group, BrushPreset.libraryBuiltIns + PixelTool.presets + library.map { it.preset }, { updated ->
                            saveGroups(groups.map { if (it.id == updated.id) updated else it })
                        }) { editing = null }
                    }
                }
                var section by remember { mutableStateOf("All tips") }
                var order by remember { mutableStateOf(defaults.stringArrayForKey("tip.libraryOrder")?.filterIsInstance<String>().orEmpty()) }
                var creator by remember { mutableStateOf(false) }
                var draft by remember { mutableStateOf<LibraryBrush?>(null) }
                var membership by remember { mutableStateOf<LibraryBrush?>(null) }
                var deleting by remember { mutableStateOf<LibraryBrush?>(null) }
                var message by remember { mutableStateOf<String?>(null) }
                fun copy(item: LibraryBrush) = item.duplicate(BrushId("custom-${Uuid.random()}"))
                fun export(item: LibraryBrush, share: Boolean) {
                    callbacks.exportToFile(BrushPackage.encode(item), item.preset.displayName + ".tipbrush", share)
                }
                LibraryGallery(library, brush, groups, pins, order, section, { section = it }, true, false, message, true, false,
                    onOrder = { order = it; defaults.setObject(it, forKey = "tip.libraryOrder") },
                    onFavorites = { pins = it; defaults.setObject(it, forKey = "tip.pins") }, updateCategories = ::saveGroups,
                    onUse = { replaceSlot(slot, it.id.value); callbacks.pickedTip(it.id.value, false) },
                    onDismiss = callbacks::closePicker, onImport = callbacks::importFromFile, onCreate = { creator = true },
                    onManage = { manage = true }, onExportGroup = { name, tips ->
                        runCatching { BrushCollection.encodePack(name, tips) }.onSuccess {
                            callbacks.exportToFile(it, "$name.tipbrushpack", false)
                        }.onFailure { message = "This tip pack is too large." }
                    }, onEdit = { item, builtIn -> draft = if (builtIn) copy(item) else item },
                    onCategorize = { membership = it }, onExport = { export(it, false) }, onShare = { export(it, true) },
                    onDuplicate = { item -> draft = copy(item).let { it.copy(preset = it.preset.copy(displayName = "${item.preset.displayName} copy".take(60))) } },
                    onDelete = { deleting = it }, preview = { tip, modifier -> TipSwatch(tip, modifier) },
                    TipAction = { label, icon, enabled, click -> IconButton(onClick = click, enabled = enabled) { Icon(icon, label) } })
                if (creator) AlertDialog(onDismissRequest = { creator = false }, title = { Text("Create a tip") },
                    text = { Column { listOf("Custom tip" to BrushPreset.Blank, "Jetpack Ink tip" to BrushPreset.BlankInk).forEach { (title, preset) ->
                        TextButton(onClick = { creator = false; draft = copy(LibraryBrush(preset)) }) { Text(title) }
                    } } }, confirmButton = {}, dismissButton = { TextButton(onClick = { creator = false }) { Text("Cancel") } })
                draft?.let { item ->
                    val p = item.preset
                    TipStudio(callbacks, item, { draft = it }, { draft = null },
                        p.displayName.isNotBlank() && (library.size < 200 || library.any { it.preset.id == p.id })) {
                        val next = if (library.any { it.preset.id == p.id }) library.map { if (it.preset.id == p.id) item.copy(resetPreset = it.resetPreset ?: it.preset, ownsDefault = it.ownsDefault) else it } else library + item
                        val data = runCatching { BrushCollection.encodeLocal(next) }.getOrNull()
                        if (data == null) { message = "Your tip library is full."; draft = null }
                        else { library = next; callbacks.librarySaved(data); replaceSlot(slot, p.id.value); updateBrush(p); draft = null; section = "My tips" }
                    }
                }
                membership?.let { item ->
                    val id = item.preset.id.value
                    AlertDialog(onDismissRequest = { membership = null }, title = { Text("Categories for ${item.preset.displayName}") },
                        text = { Column(Modifier.verticalScroll(rememberScrollState())) { groups.forEach { group ->
                            val checked = id in group.brushIds
                            GroupToggle(group.name, checked, checked || group.brushIds.size < 200) { include ->
                                saveGroups(groups.map { if (it.id == group.id) it.copy(brushIds = if (include) it.brushIds + id else it.brushIds - id) else it })
                            }
                        } } }, confirmButton = { TextButton(onClick = { membership = null }) { Text("Done") } })
                }
                deleting?.let { item ->
                    AlertDialog(onDismissRequest = { deleting = null }, title = { Text("Delete ${item.preset.displayName}?") },
                        confirmButton = { TextButton(onClick = {
                        val preset = item.preset
                        val id = preset.id.value
                        library = library.filterNot { it.preset.id == preset.id }
                        if (brush.id == preset.id) selectBrush(BrushPreset.Ink.id.value)
                        defaults.removeObjectForKey("tip.tuning." + id)
                        saveDock(dock.without(setOf(id)))
                        pins = pins - id
                        defaults.setObject(pins, forKey = "tip.pins")
                        saveGroups(groups.map { it.copy(brushIds = it.brushIds - id) })
                        callbacks.librarySaved(libraryData())
                        deleting = null
                    }) { Text("Delete") } }, dismissButton = { TextButton(onClick = { deleting = null }) { Text("Cancel") } })
                }
            }
        }
    }
    fun pickerController(callbacks: AppleBrushLibraryActions, eraser: Boolean, slot: Int): UIViewController = ComposeUIViewController {
        val available = allTips.map { it.id.value }.toSet()
        val dockPins = dock.ordered(available)
        val tips = allTips.filter { !eraser || PixelTool.fromTipId(it.id.value) == null }
        BrushTheme(eraser) {
            Surface(Modifier.fillMaxSize()) {
                TipPicker(if (eraser) eraserPosition else drawingPosition, eraser,
                    if (eraser) defaults.stringForKey("tip.eraser") ?: BrushPreset.Ink.id.value else dockPins.getOrNull(slot).orEmpty(),
                    tips, pins, dockPins, groups,
                    { pins = it; defaults.setObject(it, forKey = "tip.pins") },
                    { saveDock(dock.reorder(it, available)) }, ::saveGroups,
                    onPick = {
                        if (eraser) defaults.setObject(it.id.value, forKey = "tip.eraser")
                        else replaceSlot(slot, it.id.value)
                        callbacks.pickedTip(it.id.value, eraser)
                        callbacks.closePicker()
                    }, onLibrary = { callbacks.openLibrary(slot) }, onClose = callbacks::closePicker,
                    canRename = { p -> library.any { it.preset.id == p.id } },
                    onRename = { p, name ->
                        library = library.map { if (it.preset.id == p.id) it.copy(preset = it.preset.copy(displayName = name)) else it }
                        callbacks.librarySaved(libraryData())
                    })
            }
        }
    }
    private var verticalDock by mutableStateOf(false)
    private var reverseDock by mutableStateOf(false)
    fun updateDockAxis(vertical: Boolean, reverse: Boolean) {
        verticalDock = vertical
        reverseDock = reverse
    }

    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    fun pinsController(callbacks: AppleBrushLibraryActions): UIViewController = ComposeUIViewController(configure = { opaque = false }) {
        val byId = remember(library) { allTips.associateBy { it.id.value } }
        val ordered = orderedDockTips
        BrushTheme {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val capacity = (((if (verticalDock) maxHeight else maxWidth) + 2.dp) / 50.dp).toInt().coerceAtLeast(1)
                val swatches: @Composable () -> Unit = {
                    val slots = ordered.take(capacity).withIndex().toList()
                    (if (reverseDock) slots.asReversed() else slots).forEach { (slot, id) ->
                        val tip = byId.getValue(id)
                        val active = id == activeDockTip
                        key(id) {
                            val shape = MaterialTheme.shapes.small
                            val background = if (active) Color(0xfff4f4f2) else Color.Transparent
                            TipSwatch(tip, Modifier.size(48.dp).clip(shape).background(background).testTag("dock-tip-$id")
                                .combinedClickable(role = Role.Button, onLongClickLabel = "Choose tip",
                                    onLongClick = { callbacks.openTipSlot(slot) },
                                    onClick = { if (active) callbacks.openTipSlot(slot) else callbacks.pickedTip(id, false) })
                                .semantics { contentDescription = tip.displayName; selected = active }.padding(2.dp).clip(shape))
                        }
                    }
                }
                if (verticalDock) Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(2.dp, androidx.compose.ui.Alignment.CenterVertically)) { swatches() }
                else Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(2.dp, androidx.compose.ui.Alignment.CenterHorizontally)) { swatches() }
            }
        }
    }
    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    @Composable
    private fun TipStudio(callbacks: AppleBrushLibraryActions, item: LibraryBrush, update: (LibraryBrush) -> Unit, cancel: () -> Unit, canSave: Boolean, save: () -> Unit) {
        val preset = item.preset
        var about by remember { mutableStateOf(true) }
        var padVersion by remember { mutableIntStateOf(0) }
        var sample by remember { mutableStateOf(false) }
        val native = remember(preset) { NativeBrush(preset) }
        androidx.compose.ui.window.Dialog(onDismissRequest = cancel, properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
            Surface(Modifier.widthIn(max = 1000.dp).fillMaxWidth().fillMaxHeight(.97f), shape = MaterialTheme.shapes.large) {
                BoxWithConstraints(Modifier.safeDrawingPadding().padding(16.dp)) {
                    val height = if (maxHeight < 450.dp) 72.dp else 140.dp
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("Tip Studio", style = MaterialTheme.typography.titleLarge)
                        Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            Text("Draw to test", Modifier.weight(1f), style = MaterialTheme.typography.labelMedium)
                            IconToggleButton(sample, { sample = it }) { Icon(Icons.Outlined.Gesture, "Sample") }
                            IconButton({ padVersion++; sample = false }) { Icon(Icons.Outlined.DeleteSweep, "Clear pad") }
                        }
                        Box(Modifier.fillMaxWidth().height(height)) {
                            key(padVersion) {
                                UIKitView(factory = callbacks::createTestPad, update = { callbacks.setTestBrush(it, native) },
                                    modifier = Modifier.fillMaxSize().semantics { contentDescription = "Draw to test" },
                                    properties = UIKitInteropProperties(interactionMode = UIKitInteropInteractionMode.NonCooperative))
                            }
                            if (sample) TipSwatch(preset, Modifier.fillMaxSize().clickable { sample = false })
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterChip(about, { about = true }, label = { Text("About") })
                            FilterChip(!about, { about = false }, label = { Text("Brush settings") })
                        }
                        Box(Modifier.weight(1f)) {
                            if (about) Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                OutlinedTextField(preset.displayName, { update(item.copy(preset = preset.copy(displayName = it.take(60)))) }, Modifier.fillMaxWidth(), label = { Text("Tip name") }, singleLine = true)
                                OutlinedTextField(item.author, { update(item.copy(author = it.take(80))) }, Modifier.fillMaxWidth(), label = { Text("Creator name (optional)") }, singleLine = true)
                                OutlinedTextField(item.description, { update(item.copy(description = it.take(1000))) }, Modifier.fillMaxWidth(), label = { Text("Description / sharing terms") })
                            } else BrushSettingsPanel(preset, { update(item.copy(preset = it.copy(id = preset.id, displayName = preset.displayName))) }, fingerDrawing, ::setFingerDrawing)
                        }
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                            TextButton(cancel) { Text("Cancel") }
                            Button(save, enabled = canSave) { Text("Save and use") }
                        }
                    }
                }
            }
        }
    }

    fun settingsController(eraser: Boolean, callbacks: AppleBrushLibraryActions): UIViewController = ComposeUIViewController {
        BrushTheme(eraser) {
            Surface(Modifier.fillMaxSize()) {
                val active = if (eraser) eraserSource() else brush
                val entry = library.find { it.preset.id == active.id }
                val baseline = entry?.defaultPreset ?: BrushPreset.libraryBuiltIns.find { it.id == active.id } ?: active
                var hold by remember { mutableStateOf(defaults.objectForKey("holdDrawingTools") == null || defaults.boolForKey("holdDrawingTools")) }
                var error by remember { mutableStateOf<String?>(null) }
                BrushAdjustmentPanel(active, baseline, !eraser && entry?.ownsDefault == true, fingerDrawing, callbacks::closePicker,
                    done = { next, finger, replaceDefault ->
                        val writeLibrary = !eraser && entry != null && (entry.preset != next || replaceDefault)
                        val updated = if (writeLibrary) library.map {
                            if (it != entry) it else it.edited(next).let { edited ->
                                if (replaceDefault && it.ownsDefault) edited.copy(resetPreset = next) else edited
                            }
                        } else library
                        val saved = if (writeLibrary) runCatching { BrushCollection.encodeLocal(updated) } else Result.success("")
                        saved.onSuccess { data ->
                            if (writeLibrary) { library = updated; callbacks.librarySaved(data) }
                            if (eraser) { saveEraser(next); actions.eraserChanged() }
                            else { updateBrush(next); defaults.setObject(brushData(), forKey = "tip.tuning." + next.id.value) }
                            setFingerDrawing(finger)
                            defaults.setBool(hold, forKey = "holdDrawingTools")
                            callbacks.closePicker()
                        }.onFailure { error = "Could not save this brush default." }
                    }) {
                    Row(Modifier.padding(horizontal = 14.dp), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                        Text("Hold for drawing tools", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                        Switch(hold, { hold = it })
                    }
                    error?.let { Text(it) }
                }
            }
        }
    }
    fun quickColorsController(onCount: (Int) -> Unit): UIViewController = ComposeUIViewController {
        BrushTheme {
            val quick = (shelf.saved + if (shelf.recent) history else drawingColors).distinct().take(shelf.slots)
            LaunchedEffect(quick.size) { onCount(quick.size) }
            Box(Modifier.fillMaxSize(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                QuickColorGrid(quick, { value -> color = value; actions.colorChanged(value.red, value.green, value.blue) }) { value ->
                        var origin by remember { mutableStateOf(Offset.Zero) }
                        Modifier.onGloballyPositioned { origin = it.positionInRoot() }
                            .pointerInput(value) {
                                var position = Offset.Zero
                                fun send(ended: Boolean = false, cancelled: Boolean = false) {
                                    val point = (origin + position) / density
                                    actions.swatchDrag(point.x, point.y, value.red, value.green, value.blue, ended, cancelled)
                                }
                                detectDragGesturesAfterLongPress(
                                    onDragStart = { position = it; send() },
                                    onDrag = { change, _ -> change.consume(); position = change.position; send() },
                                    onDragEnd = { send(ended = true) }, onDragCancel = { send(cancelled = true) })
                            }
                }
            }
        }
    }
    fun colorController(): UIViewController = ComposeUIViewController {
        TipStrokeTheme {
            Surface(Modifier.fillMaxSize()) {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(12.dp)) {
                    ColorPickerPanel(color, mode, drawingColors, paletteCount, colorHistory = history,
                        onColorSelected = { color = it; actions.colorChanged(it.red, it.green, it.blue) },
                        onModeChanged = { mode = it }, onPaletteColorCountChanged = { paletteCount = it.coerceIn(1, 8) },
                        onClearHistory = { history = emptyList(); defaults.removeObjectForKey("colors.recent") }, showOriginalImageColors = false,
                        shelf = { selected, choose -> ColorShelfEditor(shelf, selected, choose) },
                        modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
    fun blendController(layerId: String, modeName: String, callbacks: AppleLayerBlendActions): UIViewController = ComposeUIViewController {
        var selected by remember { mutableStateOf(LayerBlendMode.fromStorage(modeName)) }
        TipStrokeTheme {
            Surface(Modifier.fillMaxSize()) {
                Column(Modifier.padding(20.dp)) {
                    Text("Blend mode", style = MaterialTheme.typography.titleLarge)
                    BlendModeScroller(LayerId(layerId), selected,
                        { selected = it; callbacks.blendChanged(it.name) }, {}, {})
                }
            }
        }
    }
}
