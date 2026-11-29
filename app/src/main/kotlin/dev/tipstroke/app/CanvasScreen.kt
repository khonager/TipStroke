package dev.tipstroke.app

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.hardware.display.DisplayManager
import android.view.Surface
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import dev.tipstroke.core.drawing.PixelTool
import dev.tipstroke.core.model.*
import dev.tipstroke.core.model.AnimationExportFormat
import dev.tipstroke.drawing.android.*
import kotlinx.coroutines.launch
import dev.tipstroke.ui.TipPicker
import dev.tipstroke.ui.TipPickerPosition
import kotlinx.coroutines.delay
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

@Composable
private fun isReverseLandscape(): Boolean {
    val view = LocalView.current
    var rotation by remember(view) { mutableIntStateOf(view.display?.rotation ?: Surface.ROTATION_0) }
    DisposableEffect(view) {
        val displays = view.context.getSystemService(DisplayManager::class.java)
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayChanged(displayId: Int) {
                val display = view.display ?: return
                if (display.displayId == displayId) rotation = display.rotation
            }
            override fun onDisplayAdded(displayId: Int) = Unit
            override fun onDisplayRemoved(displayId: Int) = Unit
        }
        displays.registerDisplayListener(listener, view.handler)
        view.display?.let { rotation = it.rotation }
        onDispose { displays.unregisterDisplayListener(listener) }
    }
    return rotation == Surface.ROTATION_270
}

@Composable
fun CanvasScreen(
    initialLayersOpen: Boolean = false,
    initialColorPickerOpen: Boolean = false,
    initialSelectionOpen: Boolean = false,
    documentId: String? = null,
    documentName: String = "Untitled drawing",
    canvasWidthPx: Int = 2048,
    canvasHeightPx: Int = 2048,
    loadExisting: Boolean = false,
    library: DrawingLibrary? = null,
    gestureSettings: GestureSettings = GestureSettings(),
    onGestureSettingsChange: ((GestureSettings) -> Unit)? = null,
    onBackToGallery: (() -> Unit)? = null,
    onSaveActionChanged: (((() -> Unit)?) -> Unit)? = null,
    onStylusButtonHandlerChanged: ((((StylusButton) -> Unit)?) -> Unit)? = null,
    onDocumentOpened: (() -> Unit)? = null,
) {
    val context = LocalContext.current
    val brushPreferences = remember { BrushPreferences(context) }
    var brushSizeUnit by remember { mutableStateOf(brushPreferences.loadSizeUnit()) }
    val shelfPreferences = remember { BrushShelfPreferences(context) }
    var favoriteIds by remember { mutableStateOf(shelfPreferences.load()) }
    var libraryBrushes by remember { mutableStateOf<List<LibraryBrush>>(emptyList()) }
    val categoryStore = remember { BrushCategories(context) }
    var categories by remember { mutableStateOf(categoryStore.load()) }
    LaunchedEffect(Unit) {
        libraryBrushes = withContext(Dispatchers.IO) { runCatching { BrushLibrary(context).load() }.getOrDefault(emptyList()) }
        categories = categoryStore.load(libraryBrushes)
    }
    val presetsById = remember(libraryBrushes) { (BrushPreset.libraryBuiltIns + PixelTool.presets + libraryBrushes.map { it.preset }).associateBy { it.id.value } }
    val availableDockTips = remember(presetsById) {
        presetsById.filterValues { it.ink == null || android.os.Build.VERSION.SDK_INT >= 34 }
    }
    var dock by remember { mutableStateOf(shelfPreferences.loadDock()) }
    fun saveDock(next: dev.tipstroke.core.brush.TipDock) {
        dock = next
        shelfPreferences.saveDock(next)
    }
    val pinIds = remember(dock, availableDockTips) { dock.ordered(availableDockTips.keys) }
    var pickerSlot by remember { mutableIntStateOf(0) }
    var librarySlot by remember { mutableStateOf<Int?>(null) }
    val pinnedBrushes = pinIds.mapNotNull(availableDockTips::get)
    val pickerPreferences = remember { context.getSharedPreferences("tip-picker", android.content.Context.MODE_PRIVATE) }
    var eraserId by remember { mutableStateOf(pickerPreferences.getString("eraser", null)) }
    val eraserPreset = remember(eraserId, availableDockTips) { availableDockTips[eraserId]?.let { dev.tipstroke.core.editor.NativeBrush(it).eraserPreset() } }
    var pickingEraser by remember { mutableStateOf<Boolean?>(null) }
    val drawingPosition = remember { TipPickerPosition() }
    val eraserPosition = remember { TipPickerPosition() }
    val pickerScope = rememberCoroutineScope()
    var diagnostics by remember { mutableStateOf(CanvasDiagnostics()) }
    val showPixelTips = PixelTool.showsShortcut(diagnostics.zoom)
    val drawingUiPreferences = remember { DrawingUiPreferences(context) }
    val colorShelf = remember { ColorShelf(context) }
    val colorHistoryPreferences = remember { ColorHistoryPreferences(context) }
    val initialBrushTuning = remember { brushPreferences.load(BrushPreset.Ink) }
    val initialEraserTuning = remember { brushPreferences.loadEraser() }
    var surface by remember { mutableStateOf<DrawingSurface?>(null) }
    var editorWidthPx by remember { mutableIntStateOf(canvasWidthPx) }
    var editorHeightPx by remember { mutableIntStateOf(canvasHeightPx) }
    var resizeOpen by remember { mutableStateOf(false) }
    var resolutionOpen by remember { mutableStateOf(false) }
    var reducingResolution by remember { mutableStateOf(false) }
    var resolutionFactor by remember { mutableFloatStateOf(.5f) }
    var resizePreviewWidth by remember { mutableIntStateOf(canvasWidthPx) }
    var resizePreviewHeight by remember { mutableIntStateOf(canvasHeightPx) }
    var resizeChanged by remember { mutableStateOf(false) }
    var brush by remember { mutableStateOf(brushPreferences.workingPreset(BrushPreset.Ink)) }
    var erasing by remember { mutableStateOf(false) }
    var smudgeSize by remember { mutableFloatStateOf(40f) }
    var perspectiveMode by remember { mutableStateOf(dev.tipstroke.core.geometry.PerspectiveMode.OFF) }
    var mirrorCopies by remember { mutableIntStateOf(1) }
    var assists by remember { mutableStateOf(dev.tipstroke.core.drawing.BrushAssists()) }
    var lassoFill by remember { mutableStateOf(false) }
    var colorizeOpen by remember { mutableStateOf(false) }
    var adjustmentsOpen by remember { mutableStateOf(false) }
    var shadowPullActive by remember { mutableStateOf(false) }
    var colorPushing by remember { mutableStateOf(false) }
    var smudging by remember { mutableStateOf(false) }
    val smallCanvas = editorWidthPx <= 128 && editorHeightPx <= 128
    var pixelTool by remember { mutableStateOf<PixelTool?>(if (smallCanvas) PixelTool.PENCIL else null) }
    var pixelSize by remember { mutableFloatStateOf(1f) }
    var size by remember { mutableFloatStateOf(if (smallCanvas) 1f else initialBrushTuning.sizePx) }
    var opacity by remember { mutableFloatStateOf(if (smallCanvas) 1f else initialBrushTuning.opacity) }
    var filling by remember { mutableStateOf(false) }
    var colorDropPosition by remember { mutableStateOf<Offset?>(null) }
    var canvasWindowOrigin by remember { mutableStateOf(Offset.Zero) }
    var color by remember { mutableStateOf(RgbaColor(.05f, .05f, .06f)) }
    var drawingPalette by remember { mutableStateOf<List<RgbaColor>>(emptyList()) }
    var paletteColorCount by remember { mutableIntStateOf(3) }
    var originalImageColors by rememberSaveable { mutableStateOf(false) }
    var colorHistory by remember { mutableStateOf(colorHistoryPreferences.load()) }
    var colorPickerOpen by remember { mutableStateOf(initialColorPickerOpen) }
    var colorPickerModeName by rememberSaveable { mutableStateOf(ColorPickerMode.HSV_WHEEL.name) }
    var debug by remember { mutableStateOf(false) }
    var canUndo by remember { mutableStateOf(false) }
    var canRedo by remember { mutableStateOf(false) }
    var layers by remember { mutableStateOf<List<LayerSummary>>(emptyList()) }
    var backgroundColor by remember { mutableIntStateOf(android.graphics.Color.WHITE) }
    var backgroundOpacity by remember { mutableFloatStateOf(1f) }
    var layerPreviews by remember { mutableStateOf<Map<LayerId, Bitmap>>(emptyMap()) }
    var selectedLayerId by remember { mutableStateOf<LayerId?>(null) }
    var selectedLayerIds by remember { mutableStateOf<Set<LayerId>>(emptySet()) }
    var layersOpen by remember { mutableStateOf(initialLayersOpen) }
    var animationOpen by remember(documentId) { mutableStateOf(false) }
    var animationActivationOpen by remember { mutableStateOf(false) }
    var animationState by remember { mutableStateOf<AnimationUiState?>(null) }
    var memoryPressure by remember { mutableStateOf(MemoryPressure.NORMAL) }
    var message by remember { mutableStateOf<String?>(null) }
    val accessibility = androidx.compose.ui.platform.LocalAccessibilityManager.current
    LaunchedEffect(message) {
        if (message != null) {
            delay(accessibility?.calculateRecommendedTimeoutMillis(6_000L, containsText = true) ?: 6_000L)
            message = null
        }
    }
    var loadingStage by remember { mutableStateOf("Opening drawing…") }
    var loadingSeconds by remember { mutableIntStateOf(0) }
    var ready by remember { mutableStateOf(library == null) }
    var savesInFlight by remember { mutableIntStateOf(0) }
    val saving = savesInFlight > 0
    var saveFailure by remember(documentId) { mutableStateOf<String?>(null) }
    var recoveryOpen by remember(documentId) { mutableStateOf(false) }
    var retryLeaving by remember(documentId) { mutableStateOf(false) }
    LaunchedEffect(documentId, ready, animationState != null, animationOpen) {
        if (ready && animationState != null) drawingUiPreferences.saveAnimationOpen(documentId, animationOpen)
    }
    LaunchedEffect(ready, animationState?.loading) {
        loadingSeconds = 0
        while (!ready || animationState?.loading == true) {
            kotlinx.coroutines.delay(1000)
            loadingSeconds++
        }
    }
    var exporting by remember { mutableStateOf(false) }
    var exportOpen by remember { mutableStateOf(false) }
    var projectExportOpen by remember { mutableStateOf(false) }
    var processOpen by remember { mutableStateOf(false) }
    var pendingProcessExport by remember { mutableStateOf<AnimationExportFormat?>(null) }
    var stillExportOpen by remember { mutableStateOf(false) }
    var pendingExport by remember { mutableStateOf<ExportRequest?>(null) }
    var pendingAnimationExport by remember { mutableStateOf<AnimationExportRequest?>(null) }
    var imageTransforming by remember { mutableStateOf(false) }
    var photoTool by remember { mutableStateOf(PhotoEditTool.MOVE) }
    var photoSnapping by remember(gestureSettings.imageSnapping) { mutableStateOf(gestureSettings.imageSnapping) }
    var snapOptionsOpen by remember { mutableStateOf(false) }
    var photoRadius by remember { mutableFloatStateOf(.25f) }

    var selectToolActive by remember { mutableStateOf(initialSelectionOpen) }
    var selectionMode by remember { mutableStateOf(initialSelectionOpen) }
    var referenceLayerId by remember { mutableStateOf<LayerId?>(null) }
    var selectionOperation by remember { mutableStateOf(dev.tipstroke.core.geometry.SelectionOperation.REPLACE) }
    var selectionTool by remember { mutableStateOf(SelectionTool.LASSO) }
    var movingSelection by remember { mutableStateOf(false) }
    var selectionTransformOpen by remember { mutableStateOf(false) }
    var hasSelection by remember { mutableStateOf(false) }
    var brushStudioOpen by remember { mutableStateOf(false) }
    var brushLibraryOpen by remember { mutableStateOf(false) }
    var brushToEdit by remember { mutableStateOf<BrushId?>(null) }

    var brushHardness by remember { mutableFloatStateOf(initialBrushTuning.hardness) }
    var eraserHardness by remember { mutableFloatStateOf(initialEraserTuning.hardness) }
    var pressureSize by remember { mutableStateOf(initialBrushTuning.pressureSize) }
    var pressureOpacity by remember { mutableStateOf(initialBrushTuning.pressureOpacity) }
    var speedTaper by remember { mutableStateOf(initialBrushTuning.speedTaper) }
    var pressureSizeStart by remember { mutableFloatStateOf(initialBrushTuning.pressureSizeStart) }
    var pressureSizeExponent by remember { mutableFloatStateOf(initialBrushTuning.pressureSizeExponent) }
    var pressureOpacityStart by remember { mutableFloatStateOf(initialBrushTuning.pressureOpacityStart) }
    var pressureOpacityExponent by remember { mutableFloatStateOf(initialBrushTuning.pressureOpacityExponent) }
    var speedTaperAmount by remember { mutableFloatStateOf(initialBrushTuning.speedTaperAmount) }
    var pencilPointSize by remember { mutableFloatStateOf(initialBrushTuning.pencilPointSize) }
    var pencilTiltSensitivity by remember { mutableFloatStateOf(initialBrushTuning.pencilTiltSensitivity) }
    var pencilShadeSize by remember { mutableFloatStateOf(initialBrushTuning.pencilShadeSize) }
    var pencilShadeOpacity by remember { mutableFloatStateOf(initialBrushTuning.pencilShadeOpacity) }
    var pencilGrain by remember { mutableFloatStateOf(initialBrushTuning.pencilGrain) }
    var pencilTiltMode by remember { mutableStateOf(initialBrushTuning.pencilTiltMode) }
    var pencilShadeStartRadians by remember { mutableFloatStateOf(initialBrushTuning.pencilShadeStartRadians) }
    var pencilShadeTransitionRadians by remember { mutableFloatStateOf(initialBrushTuning.pencilShadeTransitionRadians) }
    var phoneChromeManuallyHidden by rememberSaveable { mutableStateOf(false) }
    var phoneChromeOccludedByStroke by remember { mutableStateOf(false) }
    var phoneAdjustmentsOpen by rememberSaveable { mutableStateOf(false) }
    var canvasPreviewOpen by rememberSaveable(documentId) { mutableStateOf(false) }
    val previewMenuLabel = if (canvasPreviewOpen) "Hide canvas preview" else "Canvas preview"
    var phoneMenuOpen by remember { mutableStateOf(false) }
    var touchDrawing by rememberSaveable { mutableStateOf(gestureSettings.oneFingerDrag == FingerAction.DRAW) }
    val lastStylusButtonAt = remember { longArrayOf(Long.MIN_VALUE, Long.MIN_VALUE) }
    val phoneChromeVisible = !phoneChromeManuallyHidden && !phoneChromeOccludedByStroke
    val effectiveGestureSettings = if (touchDrawing == (gestureSettings.oneFingerDrag == FingerAction.DRAW)) {
        gestureSettings
    } else {
        gestureSettings.copy(oneFingerDrag = if (touchDrawing) FingerAction.DRAW else FingerAction.NAVIGATE)
    }

    LaunchedEffect(gestureSettings.oneFingerDrag) {
        touchDrawing = gestureSettings.oneFingerDrag == FingerAction.DRAW
    }

    fun openImageTransform() {
        imageTransforming = true
        layersOpen = false
        selectionMode = false
        movingSelection = false
        selectToolActive = false
    }
    val importTimelineMedia = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { surface?.addTimelineMedia(it); animationOpen = true }
    }
    val importImage = rememberImageImportPicker { uri ->
        if (uri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            surface?.addImage(uri)?.fold(
                onSuccess = { imageTransforming = false; layersOpen = false },
                onFailure = { message = it.message ?: "This image could not be opened." },
            )
        }
    }

    val exportDestination = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val request = pendingExport
        val animationRequest = pendingAnimationExport
        val uri = result.data?.data
        val processFormat = pendingProcessExport
        if (result.resultCode == Activity.RESULT_OK && processFormat != null && uri != null) {
            exporting = true
            surface?.exportProcess(uri, processFormat) { outcome ->
                exporting = false
                message = outcome.fold({ null }, { it.message ?: "Progress export failed." })
            }
        } else if (result.resultCode == Activity.RESULT_OK && animationRequest != null && uri != null) {
            exporting = true
            surface?.exportAnimation(uri, animationRequest.format, animationRequest.scale, animationRequest.timing) { outcome ->
                exporting = false
                message = outcome.fold({ null }, { it.message ?: "Animation export failed." })
            }
        } else if (result.resultCode == Activity.RESULT_OK && request != null && uri != null) {
            exporting = true
            surface?.exportDrawing(uri, request.format, request.quality, request.scale, request.transparent) { outcome ->
                exporting = false
                message = outcome.fold({ null }, { it.message ?: "Export failed." })
            }
        }
        pendingExport = null
        pendingAnimationExport = null
        pendingProcessExport = null
    }

    fun exportProject() {
        if (library == null || documentId == null) return
        val active = surface ?: return
        savesInFlight++
        active.saveProject(library, documentId, documentName) { result ->
            savesInFlight--
            result.onSuccess { projectExportOpen = true }.onFailure { message = it.message ?: "Could not save drawing." }
        }
    }
    fun deliver(destination: ArtworkDestination, name: String, mime: String, render: (android.net.Uri, (Result<Unit>) -> Unit) -> Unit) {
        exporting = true
        deliverArtwork(context, destination, name, mime, render) { result ->
            exporting = false
            message = result.fold({ if (destination == ArtworkDestination.PHOTOS) "Saved to Photos" else null }, { it.message ?: "Export failed" })
        }
    }

    fun sync() {
        surface?.settings?.apply {
            this.brush = brush.copy(
                hardness = brushHardness,
                pressureToSize = if (pressureSize) PressureCurve(pressureSizeStart, 1f, pressureSizeExponent) else PressureCurve(1f, 1f, 1f),
                pressureToOpacity = if (pressureOpacity) PressureCurve(pressureOpacityStart, 1f, pressureOpacityExponent) else PressureCurve(1f, 1f, 1f),
                speedTaper = if (speedTaper) speedTaperAmount else 0f,
                pencilPointSize = pencilPointSize,
                pencilTiltSensitivity = pencilTiltSensitivity,
                pencilShadeSize = pencilShadeSize,
                pencilShadeOpacity = pencilShadeOpacity,
                pencilGrain = pencilGrain,
                pencilTiltMode = pencilTiltMode,
                pencilShadeStartRadians = pencilShadeStartRadians,
                pencilShadeTransitionRadians = pencilShadeTransitionRadians,
            )
            this.assists = assists
            sizeUnit = brushSizeUnit
            sizePx = size; this.opacity = opacity; this.color = color; this.erasing = erasing; this.smudging = smudging; this.colorPushing = colorPushing; this.lassoFill = lassoFill
            this.eraserBrush = eraserPreset; this.eraserHardness = eraserHardness; this.debug = debug; gestures = effectiveGestureSettings
        }
        surface?.setMirrorCopies(mirrorCopies)
        surface?.setPixelTool(pixelTool)
    }
    fun applyTuning(tuning: BrushTuning) {
        size = tuning.sizePx; opacity = tuning.opacity; brushHardness = tuning.hardness
        pressureSize = tuning.pressureSize; pressureOpacity = tuning.pressureOpacity; speedTaper = tuning.speedTaper
        pressureSizeStart = tuning.pressureSizeStart; pressureSizeExponent = tuning.pressureSizeExponent
        pressureOpacityStart = tuning.pressureOpacityStart; pressureOpacityExponent = tuning.pressureOpacityExponent
        speedTaperAmount = tuning.speedTaperAmount
        pencilPointSize = tuning.pencilPointSize; pencilTiltSensitivity = tuning.pencilTiltSensitivity
        pencilShadeSize = tuning.pencilShadeSize; pencilShadeOpacity = tuning.pencilShadeOpacity
        pencilGrain = tuning.pencilGrain
        pencilTiltMode = tuning.pencilTiltMode
        pencilShadeStartRadians = tuning.pencilShadeStartRadians
        pencilShadeTransitionRadians = tuning.pencilShadeTransitionRadians
    }
    fun toggleEraser() {
        colorPushing = false
        lassoFill = false
        smudging = false
        imageTransforming = false
        selectToolActive = false; selectionMode = false; movingSelection = false
        erasing = !erasing
        if (pixelTool == null) applyTuning(if (erasing) brushPreferences.loadEraser() else brushPreferences.load(brush))
        sync()
    }
    fun selectPixelTool(tool: PixelTool) {
        colorPushing = false
        lassoFill = false
        smudging = false
        imageTransforming = false
        selectToolActive = false; selectionMode = false; movingSelection = false
        if (pixelTool == null) opacity = 1f
        pixelTool = tool
        erasing = false
        size = pixelSize
    }
    fun selectDrawingTip(preset: BrushPreset = brush) {
        val pixel = PixelTool.fromTipId(preset.id.value)
        if (pixel != null) {
            selectPixelTool(pixel)
            return
        }
        if (preset.ink != null && android.os.Build.VERSION.SDK_INT < 34) {
            message = "Jetpack Ink comparison tips require Android 14 or newer."
            return
        }
        colorPushing = false
        lassoFill = false
        smudging = false
        imageTransforming = false
        selectToolActive = false; selectionMode = false; movingSelection = false
        pixelTool = null
        brush = brushPreferences.workingPreset(preset)
        erasing = false
        applyTuning(brushPreferences.load(preset))
    }
    fun selectSelectionTool() {
        colorPushing = false
        lassoFill = false
        smudging = false; erasing = false
        selectToolActive = true; selectionMode = true; movingSelection = false
        imageTransforming = false; layersOpen = false; colorPickerOpen = false
        phoneAdjustmentsOpen = true
        surface?.setSelectionTool(selectionTool)
    }
    fun beginSelectionTransform(): Boolean {
        if (surface?.beginSelectionTransform() != true) return false
        movingSelection = false
        selectionMode = false
        selectionTransformOpen = true
        return true
    }
    val activeDockTool = when {
        imageTransforming || selectionTransformOpen -> "Select"
        selectToolActive -> "Select"
        colorPushing -> "Color push"
        lassoFill -> "Lasso fill"
        erasing -> "Eraser"
        smudging -> "Smudge"
        else -> pixelTool?.displayName
    }
    fun selectLassoFill() {
        colorPushing = false
        erasing = false; smudging = false; pixelTool = null
        selectToolActive = false; selectionMode = false; movingSelection = false
        imageTransforming = false; lassoFill = true
        sync()
    }
    fun selectSmudge() {
        colorPushing = false
        lassoFill = false
        selectToolActive = false; selectionMode = false; movingSelection = false
        imageTransforming = false
        erasing = false; smudging = true; pixelTool = null
        size = smudgeSize
        surface?.setReferenceStrokes(null)
        sync()
    }
    fun selectColorPush() {
        selectSmudge()
        smudging = false; colorPushing = true
        sync()
    }
    fun performStylusButton(button: StylusButton) {
        val now = android.os.SystemClock.uptimeMillis()
        val buttonIndex = button.ordinal
        if (lastStylusButtonAt[buttonIndex] != Long.MIN_VALUE && now - lastStylusButtonAt[buttonIndex] < 80L) return
        lastStylusButtonAt[buttonIndex] = now
        val action = when (button) {
            StylusButton.PRIMARY -> effectiveGestureSettings.stylusPrimaryButton
            StylusButton.SECONDARY -> effectiveGestureSettings.stylusSecondaryButton
        }
        when (action) {
            StylusButtonAction.TOGGLE_ERASER -> toggleEraser()
            StylusButtonAction.UNDO -> surface?.undo()
            StylusButtonAction.REDO -> surface?.redo()
            StylusButtonAction.DISABLED -> Unit
        }
    }
    LaunchedEffect(eraserPreset, brush, erasing, colorPushing, lassoFill, smudging, pixelTool, brushSizeUnit, size, opacity, color, brushHardness, eraserHardness, pressureSize, pressureOpacity, speedTaper, pressureSizeStart, pressureSizeExponent, pressureOpacityStart, pressureOpacityExponent, speedTaperAmount, pencilPointSize, pencilTiltSensitivity, pencilShadeSize, pencilShadeOpacity, pencilGrain, pencilTiltMode, pencilShadeStartRadians, pencilShadeTransitionRadians, debug, effectiveGestureSettings, surface) { sync() }
    LaunchedEffect(surface, paletteColorCount) { surface?.setPaletteColorCount(paletteColorCount) }
    LaunchedEffect(surface, originalImageColors) { surface?.setOriginalImageColors(originalImageColors) }
    LaunchedEffect(surface, debug) {
        while (surface != null) {
            surface?.publishDiagnostics()
            delay(2_000)
        }
    }
    LaunchedEffect(surface, photoTool, photoSnapping, photoRadius) {
        surface?.let { target -> target.photoEditTool = photoTool; target.photoSnapping = photoSnapping; target.photoWarpRadius = photoRadius }
    }
    LaunchedEffect(imageTransforming, surface) { surface?.setImageTransformMode(imageTransforming) }
    LaunchedEffect(selectionMode, surface) { surface?.setSelectionMode(selectionMode) }
    LaunchedEffect(movingSelection, selectionTransformOpen, surface) {
        if (!selectionTransformOpen) surface?.setSelectionMoveMode(movingSelection)
    }
    LaunchedEffect(brushStudioOpen, brush.id, erasing, smudging, pixelTool, size, opacity, brushHardness, pressureSize, pressureOpacity, speedTaper, pressureSizeStart, pressureSizeExponent, pressureOpacityStart, pressureOpacityExponent, speedTaperAmount, pencilPointSize, pencilTiltSensitivity, pencilShadeSize, pencilShadeOpacity, pencilGrain, pencilTiltMode, pencilShadeStartRadians, pencilShadeTransitionRadians) {
        val tuning = BrushTuning(
            size, opacity, brushHardness, pressureSize, pressureOpacity, speedTaper,
            pencilPointSize, pencilTiltSensitivity, pencilShadeSize, pencilShadeOpacity, pencilGrain,
            pencilTiltMode, pencilShadeStartRadians, pencilShadeTransitionRadians,
            pressureSizeStart, pressureSizeExponent, pressureOpacityStart, pressureOpacityExponent,
            speedTaperAmount,
        )
        if (!brushStudioOpen && pixelTool == null && !smudging && !lassoFill && !colorPushing) {
            if (erasing) brushPreferences.saveEraser(tuning) else brushPreferences.save(brush, tuning)
        }
    }
    LaunchedEffect(surface, ready, library, documentId) {
        while (surface != null && ready && library != null && documentId != null) {
            delay(30_000)
            if (savesInFlight == 0 && saveFailure == null) {
                savesInFlight++
                surface?.saveProject(library, documentId, documentName) { result ->
                    savesInFlight--
                    saveFailure = result.exceptionOrNull()?.let { it.message ?: "Autosave failed." }
                }
            }
        }
    }
    val leaveEditor: () -> Unit = {
        val destination = onBackToGallery
        if (saveFailure != null) { retryLeaving = true; recoveryOpen = true }
        else if (destination != null && !saving) {
            if (library != null && documentId != null && ready) {
                savesInFlight++
                surface?.saveProject(library, documentId, documentName) { result ->
                    savesInFlight--
                    if (result.isSuccess) destination() else {
                        saveFailure = result.exceptionOrNull()?.message ?: "Save failed."
                        retryLeaving = true
                        recoveryOpen = true
                    }
                }
            } else destination()
        }
    }
    val saveWithoutLeaving: () -> Unit = {
        // A background save must capture edits made after an already-running autosave.
        // Capture now so a recreated editor's load is queued after this revision.
        if (saveFailure == null && ready && surface != null && library != null && documentId != null) {
            savesInFlight++
            surface?.saveProject(library, documentId, documentName) { result ->
                savesInFlight--
                saveFailure = result.exceptionOrNull()?.let { it.message ?: "Autosave failed." }
            }
        }
    }
    SideEffect { onSaveActionChanged?.invoke(saveWithoutLeaving) }
    DisposableEffect(onSaveActionChanged) {
        onDispose { onSaveActionChanged?.invoke(null) }
    }
    DisposableEffect(onStylusButtonHandlerChanged, effectiveGestureSettings, surface) {
        onStylusButtonHandlerChanged?.invoke(::performStylusButton)
        onDispose { onStylusButtonHandlerChanged?.invoke(null) }
    }
    BackHandler(enabled = onBackToGallery != null, onBack = leaveEditor)
    BackHandler(enabled = hasSelection && !selectionTransformOpen) {
        movingSelection = false
        surface?.clearSelection()
    }
    BackHandler(enabled = colorPickerOpen) { colorPickerOpen = false }
    BackHandler(enabled = layersOpen) { layersOpen = false }
    BackHandler(enabled = animationOpen) { animationOpen = false }
    BackHandler(enabled = resizeOpen) { surface?.cancelCanvasResize(); resizeOpen = false }
    LaunchedEffect(resizeOpen, surface) {
        val view = surface ?: return@LaunchedEffect
        if (resizeOpen) {
            val started = view.beginCanvasResize { width, height ->
                resizePreviewWidth = width
                resizePreviewHeight = height
                resizeChanged = view.hasCanvasResizeChanges
            }
            if (!started) {
                resizeOpen = false
                message = "Finish the current stroke before resizing the canvas."
            }
        } else view.cancelCanvasResize()
    }

    fun openAnimation() {
        layersOpen = false
        colorPickerOpen = false
        if (animationState == null) animationActivationOpen = true else animationOpen = !animationOpen
    }
    fun openCanvasResize() {
        if (!ready) return
        layersOpen = false
        colorPickerOpen = false
        phoneMenuOpen = false
        resizeOpen = true
    }

    CompositionLocalProvider(LocalTipPreviewColor provides RgbaColor(1f, 1f, 1f), LocalColorShelf provides colorShelf) {
    CompositionLocalProvider(LocalColorDrop provides { position, droppedColor, released ->
        colorDropPosition = if (released) null else position
        if (released && position != null) surface?.dropColor(position.x, position.y, droppedColor)
        else if (position != null) surface?.hoverFillColor(position.x, position.y, droppedColor)
        else surface?.cancelFillHover()
    }) {
    BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { canvasWindowOrigin = it.positionInWindow() }
        .background(MaterialTheme.colorScheme.background)) {
        val density = LocalDensity.current
        var tipControlsHeight by remember { mutableIntStateOf(0) }
        var favoritesHeight by remember { mutableIntStateOf(0) }
        var selectionControlsHeight by remember { mutableIntStateOf(0) }
        var timelineHeight by remember { mutableIntStateOf(0) }
        val portrait = maxHeight > maxWidth
        val bottomControlsHeight = with(density) {
            maxOf(favoritesHeight, if (selectToolActive) selectionControlsHeight else tipControlsHeight).toDp()
        }
        val timelineClearance = if (animationOpen && animationState != null) with(density) { timelineHeight.toDp() } else 0.dp
        val viewportWidth = maxWidth
        val viewportHeight = maxHeight
        val compactPhone = minOf(maxWidth, maxHeight) < 600.dp
        val compactLandscape = !portrait && maxHeight < 760.dp
        val safeInsets = WindowInsets.safeDrawing
        val landscapeDock = compactPhone && !portrait
        val tipsOnLeft = landscapeDock && isReverseLandscape()
        val tipEdge = if (tipsOnLeft) Alignment.CenterStart else Alignment.CenterEnd
        val commandEdge = if (tipsOnLeft) Alignment.CenterEnd else Alignment.CenterStart
        fun manuallyHidePhoneChrome() {
            if (!compactPhone) return
            phoneChromeManuallyHidden = true
            phoneChromeOccludedByStroke = false
            phoneAdjustmentsOpen = false
            phoneMenuOpen = false
            layersOpen = false
            colorPickerOpen = false
        }
        LaunchedEffect(compactPhone) {
            if (!compactPhone) phoneChromeOccludedByStroke = false
        }
        BackHandler(enabled = compactPhone && phoneChromeManuallyHidden) { phoneChromeManuallyHidden = false }
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { context -> DrawingSurface(context).also { view ->
                surface = view
                view.diagnosticsListener = { diagnostics = it }
                view.fillListener = { active, error -> filling = active; if (error != null) message = error }
                view.historyListener = { undo, redo -> canUndo = undo; canRedo = redo }
                view.layersListener = { updated, selected, selectedIds, previews, paperColor, paperOpacity ->
                    layers = updated
                    selectedLayerId = selected
                    selectedLayerIds = selectedIds
                    layerPreviews = previews
                    backgroundColor = paperColor
                    backgroundOpacity = paperOpacity
                }
                view.loadingProgressListener = { loadingStage = it }
                view.animationListener = { updated ->
                    if (animationState == null && updated != null) animationOpen = drawingUiPreferences.animationOpen(documentId)
                    animationState = updated
                }
                view.memoryPressureListener = { pressure ->
                    if (pressure == MemoryPressure.CRITICAL && memoryPressure != pressure) {
                        message = "Painting memory is nearly full. Save your drawing and delete unused layers or reduce the canvas size before adding more detail."
                    }
                    memoryPressure = pressure
                }
                view.capacityWarningListener = { message = it }
                view.animationErrorListener = { message = it }
                view.colorPickedListener = { picked -> color = picked }
                view.visiblePaletteListener = { drawingPalette = it }
                view.drawnColorListener = { drawn -> colorHistory = colorHistoryPreferences.record(drawn) }
                view.stylusButtonListener = ::performStylusButton
                view.shadowPullListener = { shadowPullActive = it }
                view.referenceStrokesListener = { referenceLayerId = it }
                view.selectionListener = { active, selected -> selectionMode = active; hasSelection = selected }
                if (library != null && documentId != null) {
                    ready = false
                    view.openProject(library, documentId, createIfMissing = !loadExisting,
                        widthPx = canvasWidthPx, heightPx = canvasHeightPx, name = documentName) { outcome ->
                        ready = outcome.isSuccess
                        if (outcome.isSuccess) {
                            editorWidthPx = view.canvasWidthPx
                            editorHeightPx = view.canvasHeightPx
                            onDocumentOpened?.invoke()
                        }
                        outcome.exceptionOrNull()?.let { message = it.message ?: "Drawing could not be opened." }
                    }
                } else view.configureBlank(canvasWidthPx, canvasHeightPx)
            } },
            update = { view ->
                view.chromeOcclusionListener = if (compactPhone) ({ occluded ->
                    phoneChromeOccludedByStroke = occluded
                }) else null
                view.setChromeOcclusionInsets(
                    topPx = with(density) { (if (landscapeDock) 0.dp else 72.dp).toPx() },
                    bottomPx = with(density) { (if (landscapeDock) 0.dp else if (phoneAdjustmentsOpen) 196.dp else 72.dp).toPx() },
                    approachMarginPx = with(density) { 36.dp.toPx() },
                    leftPx = with(density) { if (landscapeDock) (if (tipsOnLeft && phoneAdjustmentsOpen) 204.dp else 64.dp).toPx() + safeInsets.getLeft(this, androidx.compose.ui.unit.LayoutDirection.Ltr) else 0f },
                    rightPx = with(density) { if (landscapeDock) (if (!tipsOnLeft && phoneAdjustmentsOpen) 204.dp else 64.dp).toPx() + safeInsets.getRight(this, androidx.compose.ui.unit.LayoutDirection.Ltr) else 0f },
                )
            },
        )

        if (resizeOpen) {
            Surface(
                modifier = Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(12.dp).widthIn(max = 520.dp),
                shape = RoundedCornerShape(20.dp),
                color = MaterialTheme.colorScheme.surface,
                tonalElevation = 8.dp,
                shadowElevation = 8.dp,
            ) {
                Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("Resize canvas · $resizePreviewWidth × $resizePreviewHeight px", style = MaterialTheme.typography.titleSmall)
                    Text("Drag an edge or corner to add or crop paper", style = MaterialTheme.typography.bodySmall)
                    ActionIconButton(onClick = { resolutionOpen = true }, label = "Reduce resolution…", icon = Icons.Outlined.PhotoSizeSelectSmall)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        ActionIconButton(onClick = { surface?.cancelCanvasResize(); resizeOpen = false }, label = "Cancel", icon = Icons.Outlined.Close)
                        ActionIconButton(onClick = { surface?.resetCanvasResizePreview() }, label = "Reset", icon = Icons.Outlined.RestartAlt)
                        ActionIconButton(onClick = {
                            surface?.applyCanvasResize { applied ->
                            if (applied) {
                                editorWidthPx = surface!!.canvasWidthPx
                                editorHeightPx = surface!!.canvasHeightPx
                                resizeOpen = false
                            } else message = "Canvas could not be resized while drawing."
                            }
                        }, enabled = resizeChanged, label = "Apply", icon = Icons.Outlined.Check)
                    }
                }
            }
        }

        if (!resizeOpen && !compactPhone) {
            EditorChrome(
                previewLabel = previewMenuLabel, onPreview = { canvasPreviewOpen = !canvasPreviewOpen },
                canUndo = canUndo, canRedo = canRedo, debug = debug,
                zoomPercent = (diagnostics.zoom * 100).roundToInt(),
                onUndo = { surface?.undo() }, onRedo = { surface?.redo() },
                onReset = { surface?.resetView(animated = true) }, onDebug = { debug = !debug },
                layersOpen = layersOpen, onLayers = { colorPickerOpen = false; layersOpen = !layersOpen },
                showTopColorSwitcher = true,
                color = color,
                frequentColors = if (colorShelf.recent) colorHistory else drawingPalette,
                onColor = { color = it },
                onOpenColorPicker = { layersOpen = false; colorPickerOpen = true },
                onBack = if (onBackToGallery != null) leaveEditor else null,
                onExport = { if (ready) exportOpen = true },
                onProject = ::exportProject, onReplay = { processOpen = true },
                onResize = ::openCanvasResize,
                animationOpen = animationOpen,
                onAnimation = ::openAnimation,
                modifier = Modifier.fillMaxSize().safeDrawingPadding(),
            )
        } else if (!resizeOpen && phoneChromeVisible) {
            PhoneEditorChrome(
                previewLabel = previewMenuLabel, onPreview = { canvasPreviewOpen = !canvasPreviewOpen },
                canUndo = canUndo,
                canRedo = canRedo,
                touchDrawing = touchDrawing,
                layersOpen = layersOpen,
                color = color,
                frequentColors = if (colorShelf.recent) colorHistory else drawingPalette,
                onColor = { color = it },
                menuOpen = phoneMenuOpen,
                onMenuOpenChange = { phoneMenuOpen = it },
                onBack = if (onBackToGallery != null) leaveEditor else null,
                onUndo = { surface?.undo() },
                onRedo = { surface?.redo() },
                onTouchDrawing = { enabled ->
                    touchDrawing = enabled
                    onGestureSettingsChange?.invoke(
                        gestureSettings.copy(oneFingerDrag = if (enabled) FingerAction.DRAW else FingerAction.NAVIGATE),
                    )
                },
                onColorPicker = { layersOpen = false; colorPickerOpen = true },
                onLayers = { colorPickerOpen = false; layersOpen = !layersOpen },
                onReset = { surface?.resetView(animated = true) },
                onExport = { if (ready) exportOpen = true },
                onProject = ::exportProject, onReplay = { processOpen = true },
                onResize = ::openCanvasResize,
                onAnimation = ::openAnimation,
                onDebug = { debug = !debug },
                onHide = ::manuallyHidePhoneChrome,
                vertical = landscapeDock, reverseCells = landscapeDock && !tipsOnLeft,
                modifier = Modifier.align(if (landscapeDock) commandEdge else Alignment.TopCenter)
                    .safeDrawingPadding().padding(4.dp).then(if (landscapeDock) Modifier.width(54.dp) else Modifier),
            )
        } else if (!resizeOpen && phoneChromeManuallyHidden) {
            PhoneChromeHandle(
                onClick = { phoneChromeManuallyHidden = false },
                modifier = Modifier.align(Alignment.TopEnd).statusBarsPadding().padding(8.dp),
            )
        }

        if (!resizeOpen && !compactPhone) Box(
            Modifier.fillMaxSize().safeDrawingPadding().then(if (portrait) Modifier else Modifier.padding(top = 66.dp, bottom = 16.dp)),
        ) {
            BrushFavoritesDock(
                selected = pixelTool?.preset ?: brush, favorites = pinnedBrushes,
                showPixelTips = showPixelTips,
                brushActive = activeDockTool == null || activeDockTool == pixelTool?.displayName, toolLabel = activeDockTool,
                onLibrary = { pickerSlot = it; pickingEraser = false },
                onBrush = ::selectDrawingTip, onSelect = ::selectSelectionTool,
                onFitCanvas = { surface?.resetView(animated = true) },
                onEraser = { if (erasing) pickingEraser = true else toggleEraser() }, onSmudge = ::selectSmudge,
                perspectiveMode = perspectiveMode, onPerspectiveMode = { perspectiveMode=it; surface?.setPerspectiveMode(it) },
                    onVanishingPoint = { surface?.placeVanishingPoint(it); message="Tap to place the vanishing point. Pan or zoom out to place it beyond the canvas." },
                    onAdjustments = { adjustmentsOpen=true }, onColorizeMask = { colorizeOpen=true },
                    onLassoFill = ::selectLassoFill, onColorPush = ::selectColorPush,
                assists = assists, onAssists = { assists = it; surface?.settings?.assists = it },
                    mirrorCopies = mirrorCopies, onMirrorCopies = { mirrorCopies = it; surface?.setMirrorCopies(it) },
                    onMirrorCenter = { surface?.placeMirrorCenter(); message = "Tap the canvas to place the mirror center." },
                onPixelTool = ::selectPixelTool,
                onStudio = { brushStudioOpen = true }, onTune = { brushStudioOpen = true },
                tuneDescription = "Adjust tip", horizontal = portrait,
                modifier = Modifier.align(if (portrait) Alignment.BottomStart else Alignment.CenterStart)
                    .onSizeChanged { favoritesHeight = it.height }
                    .then(if (portrait) Modifier.padding(12.dp) else Modifier.padding(start = 20.dp))
                    .then(if (portrait) Modifier.width((viewportWidth - 430.dp).coerceIn(170.dp, 440.dp))
                        else Modifier.heightIn(max = (viewportHeight - 110.dp).coerceAtLeast(150.dp))),
            )

            if (!selectToolActive) TipControls(
                showSize = !lassoFill,
                opacityLabel = if (colorPushing) "Strength" else "Opacity",
                size = size, opacity = opacity, color = color, frequentColors = if (colorShelf.recent) colorHistory else drawingPalette,
                sizeRange = if (smudging || colorPushing) 2f..192f else if (pixelTool != null) 1f..32f else 1f..maxOf(4096f, kotlin.math.hypot(editorWidthPx.toFloat(), editorHeightPx.toFloat()) * 2f).coerceAtMost(65536f),
                sizeUnit = if (pixelTool != null || smudging || colorPushing) dev.tipstroke.core.drawing.BrushSizeUnit.CANVAS_PIXELS else brushSizeUnit,
                onSizeUnit = if (pixelTool != null || smudging || colorPushing) null else { unit ->
                    brushSizeUnit = unit
                    brushPreferences.saveSizeUnit(unit)
                    surface?.settings?.sizeUnit = unit
                    surface?.showBrushAdjustmentPreview()
                },
                onSize = {
                    size = it
                    if (smudging) smudgeSize = it
                    if (pixelTool != null) pixelSize = it
                    surface?.settings?.sizePx = it
                    surface?.showBrushAdjustmentPreview()
                },
                onOpacity = {
                    opacity = it
                    surface?.settings?.opacity = it
                    surface?.showBrushAdjustmentPreview()
                },
                onColor = { color = it },
                onOpenColorPicker = { layersOpen = false; colorPickerOpen = true },
                onAdjustmentStart = {
                    sync()
                    surface?.showBrushAdjustmentPreview()
                },
                onAdjustmentEnd = { surface?.hideBrushAdjustmentPreview() },
                horizontal = false,
                compactVertical = true,
                verticalTrackHeight = ((viewportHeight - 300.dp) / 2).coerceIn(72.dp, 205.dp),
                showColorSwitcher = false,
                modifier = Modifier.align(Alignment.CenterEnd).padding(end = 12.dp)
                    .onSizeChanged { tipControlsHeight = it.height },
            )
        } else if (!resizeOpen && phoneChromeVisible) {
            Column(
                Modifier.align(if (landscapeDock) tipEdge else Alignment.BottomCenter)
                    .safeDrawingPadding().padding(4.dp)
                    .then(if (landscapeDock) Modifier.width(56.dp) else Modifier.widthIn(max = 520.dp)),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                BrushFavoritesDock(
                    selected = pixelTool?.preset ?: brush, favorites = pinnedBrushes, horizontal = !landscapeDock, reverseCells = landscapeDock && !tipsOnLeft,
                    showPixelTips = showPixelTips,
                    brushActive = activeDockTool == null || activeDockTool == pixelTool?.displayName, toolLabel = activeDockTool,
                    onLibrary = { pickerSlot = it; pickingEraser = false },
                    onBrush = ::selectDrawingTip, onSelect = ::selectSelectionTool,
                    onFitCanvas = { surface?.resetView(animated = true) },
                    onEraser = { if (erasing) pickingEraser = true else toggleEraser() }, onSmudge = ::selectSmudge,
                    perspectiveMode = perspectiveMode, onPerspectiveMode = { perspectiveMode=it; surface?.setPerspectiveMode(it) },
                onVanishingPoint = { surface?.placeVanishingPoint(it); message="Tap to place the vanishing point. Pan or zoom out to place it beyond the canvas." },
                onAdjustments = { adjustmentsOpen=true }, onColorizeMask = { colorizeOpen=true },
                onLassoFill = ::selectLassoFill, onColorPush = ::selectColorPush,
                    assists = assists, onAssists = { assists = it; surface?.settings?.assists = it },
                    mirrorCopies = mirrorCopies, onMirrorCopies = { mirrorCopies = it; surface?.setMirrorCopies(it) },
                    onMirrorCenter = { surface?.placeMirrorCenter(); message = "Tap the canvas to place the mirror center." },
                    onPixelTool = ::selectPixelTool,
                    onStudio = { brushStudioOpen = true },
                    onTune = { phoneAdjustmentsOpen = !phoneAdjustmentsOpen },
                    tuneDescription = if (phoneAdjustmentsOpen) "Hide size and opacity" else "Show size and opacity",
                    modifier = if (landscapeDock) Modifier else Modifier.widthIn(max = 520.dp),
                )
            }
        }

        if (!resizeOpen && compactPhone && phoneChromeVisible && phoneAdjustmentsOpen && !selectToolActive) {
            TipControls(
                showSize = !lassoFill,
                opacityLabel = if (colorPushing) "Strength" else "Opacity",
                size = size,
                sizeRange = if (smudging || colorPushing) 2f..192f else if (pixelTool != null) 1f..32f else 1f..maxOf(4096f, kotlin.math.hypot(editorWidthPx.toFloat(), editorHeightPx.toFloat()) * 2f).coerceAtMost(65536f),
                sizeUnit = if (pixelTool != null || smudging || colorPushing) dev.tipstroke.core.drawing.BrushSizeUnit.CANVAS_PIXELS else brushSizeUnit,
                onSizeUnit = if (pixelTool != null || smudging || colorPushing) null else { unit ->
                    brushSizeUnit = unit
                    brushPreferences.saveSizeUnit(unit)
                    surface?.settings?.sizeUnit = unit
                    surface?.showBrushAdjustmentPreview()
                },
                opacity = opacity,
                color = color,
                frequentColors = if (colorShelf.recent) colorHistory else drawingPalette,
                onSize = {
                    size = it
                    if (smudging) smudgeSize = it
                    if (pixelTool != null) pixelSize = it
                    surface?.settings?.sizePx = it
                    surface?.showBrushAdjustmentPreview()
                },
                onOpacity = {
                    opacity = it
                    surface?.settings?.opacity = it
                    surface?.showBrushAdjustmentPreview()
                },
                onColor = { color = it },
                onOpenColorPicker = { colorPickerOpen = true },
                onAdjustmentStart = { sync(); surface?.showBrushAdjustmentPreview() },
                onAdjustmentEnd = { surface?.hideBrushAdjustmentPreview() },
                horizontal = !landscapeDock,
                pairedVertical = landscapeDock,
                compactVertical = landscapeDock,
                verticalTrackHeight = (viewportHeight - 168.dp).coerceIn(60.dp, 190.dp),
                showColorSwitcher = false,
                horizontalWidthFraction = 1f,
                modifier = Modifier.align(if (landscapeDock) tipEdge else Alignment.BottomCenter)
                    .safeDrawingPadding().padding(
                        start = if (tipsOnLeft) 68.dp else 8.dp,
                        end = if (landscapeDock && !tipsOnLeft) 68.dp else 8.dp,
                        bottom = if (landscapeDock) 4.dp else 82.dp + timelineClearance,
                    ).then(if (landscapeDock) Modifier else Modifier.widthIn(max = 390.dp).fillMaxWidth()),
            )
        }

        if (hasSelection && !selectToolActive && !resizeOpen && !selectionTransformOpen) {
            Surface(Modifier.align(Alignment.TopCenter).safeDrawingPadding().padding(top = 56.dp),
                color = Color(0xED202125), contentColor = Color.White, shape = MaterialTheme.shapes.small) {
                TextButton(onClick = { surface?.clearSelection() }) { Text("Deselect", color = Color.White) }
            }
        }

        if (!resizeOpen && !selectionTransformOpen && selectToolActive && (!compactPhone || phoneChromeVisible)) SelectionControls(
            referenceName = layers.firstOrNull { it.id == referenceLayerId }?.name,
            referenceLayers = layers.filter { it.kind == LayerKind.RASTER }.map { it.id to it.name },
            onReference = { surface?.setReferenceStrokes(it); selectDrawingTip() },
            operation = selectionOperation,
            onOperation = { selectionOperation = it; surface?.setSelectionOperation(it) },
            onCropImage = if (layers.any { it.id == selectedLayerId && it.kind == LayerKind.IMAGE }) ({
                if (surface?.cropImageToSelection() == true) openImageTransform()
            }) else null,
            onInvert = { surface?.invertSelection() },
            onCut = { surface?.moveSelectionToNewLayer() },
            shadowPullActive = shadowPullActive,
            onShadowPull = {
                movingSelection = false
                if (shadowPullActive) surface?.cancelShadowPull()
                else message = if (surface?.armShadowPull() == true) "Drag to pull a shadow. Uses current color and opacity; Undo cancels."
                    else "Select painted pixels on an active paint layer first."
            },
            onDelete = { surface?.deleteSelection() },
            hasSelection = hasSelection,
            tool = selectionTool,
            moving = movingSelection,
            canMove = selectedLayerIds.isNotEmpty(),
            canDuplicate = selectedLayerIds.any { selectedId -> layers.any { it.id == selectedId && it.kind == LayerKind.RASTER } },
            onTool = { tool -> selectionTool = tool; movingSelection = false; selectionMode = true; surface?.setSelectionTool(tool) },
            onMove = {
                if (!beginSelectionTransform()) { movingSelection = !movingSelection; selectionMode = false }
            },
            onSelectAll = { surface?.selectAll() },
            onReselect = { selectSelectionTool(); surface?.restoreSelection() },
            onDuplicate = { surface?.duplicateSelection() },
            onImageTransform = if (layers.any { it.id == selectedLayerId && it.kind == LayerKind.IMAGE }) ::openImageTransform else null,
            onClear = { movingSelection = false; selectionMode = true; surface?.clearSelection() },
            modifier = if (compactPhone) Modifier.align(if (landscapeDock) tipEdge else Alignment.BottomCenter)
                .safeDrawingPadding().padding(start = if (landscapeDock) 64.dp else 8.dp, end = if (landscapeDock) 68.dp else 8.dp, top = 8.dp, bottom = if (landscapeDock) 8.dp else 82.dp + timelineClearance)
                .widthIn(max = 390.dp).fillMaxWidth()
            else Modifier.align(if (portrait) Alignment.BottomEnd else Alignment.CenterEnd)
                .safeDrawingPadding().onSizeChanged { selectionControlsHeight = it.height }
                .padding(if (portrait) 12.dp else 20.dp).width(if (portrait) 360.dp else 208.dp),
        )

        if (imageTransforming && !layersOpen && !resizeOpen) Surface(
            modifier = Modifier.align(Alignment.BottomCenter).safeDrawingPadding()
                .padding(start=8.dp,end=8.dp,bottom=(if (portrait) 88.dp else 8.dp) + timelineClearance).widthIn(max=528.dp),
            color = Color(0xEE202125), shape = RoundedCornerShape(18.dp),
        ) {
            Column(Modifier.heightIn(max=viewportHeight*.65f).verticalScroll(rememberScrollState()).padding(horizontal=8.dp,vertical=4.dp)) {
                var meshDivisions by remember { mutableIntStateOf(4) }
                var bilinear by remember { mutableStateOf(surface?.photoBilinear() ?: true) }
                Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                    Text("Transform image",Modifier.weight(1f),color=Color.White,style=MaterialTheme.typography.titleSmall)
                    TransformIcon("Crop image", Icons.Outlined.Crop) {
                        selectionTool = SelectionTool.RECTANGLE
                        selectionOperation = dev.tipstroke.core.geometry.SelectionOperation.REPLACE
                        surface?.clearSelection()
                        surface?.setSelectionOperation(selectionOperation)
                        selectSelectionTool()
                        message = "Drag a rectangle, then tap Crop image."
                    }
                    TipHint("Finish image transform") { IconButton(onClick={ imageTransforming=false }) { Icon(Icons.Outlined.Check,"Finish image transform",tint=Color.White) } }
                }
                TransformToolbar(photoTool,{ photoTool=it },bilinear,{ value ->
                    if(surface?.photoBilinear()!=value) surface?.photoTransformAction("filter")
                    bilinear=surface?.photoBilinear() ?: value
                },onAction={ action -> surface?.photoTransformAction(action);bilinear=surface?.photoBilinear() ?: true },
                    snapping=photoSnapping,onSnapping={ snapOptionsOpen=true })
                TransformMeshOptions(photoTool,meshDivisions) { meshDivisions=it;surface?.transformMeshDivisions=it }
                if(photoTool in listOf(PhotoEditTool.PUSH,PhotoEditTool.BULGE,PhotoEditTool.PINCH)) {
                    Text("${photoTool.transformLabel()} · Area size ${(photoRadius*100).roundToInt()}%",color=Color.White,fontSize=12.sp)
                    Slider(photoRadius,{ photoRadius=it },valueRange=.08f..1f)
                }
            }
        }

        if (canvasPreviewOpen) {
            val placement = androidx.compose.runtime.saveable.rememberSaveableStateHolder()
            if (!resizeOpen && !(compactPhone && phoneChromeManuallyHidden)) placement.SaveableStateProvider("placement") {
                surface?.let { view ->
                    dev.tipstroke.ui.CanvasPreviewOverlay(
                        aspectRatio = editorWidthPx.toFloat() / editorHeightPx,
                        onRemove = { canvasPreviewOpen = false },
                        trashIcon = { Icon(Icons.Outlined.DeleteOutline, "Remove preview", tint = Color.White) },
                        modifier = Modifier.fillMaxSize().safeDrawingPadding(),
                        edgeGestureModifier = Modifier.systemGestureExclusion(),
                    ) { CanvasPreviewArtwork(view) }
                }
            }
        }

        if (layersOpen) {
            val dismissInteraction = remember { MutableInteractionSource() }
            Box(
                Modifier.fillMaxSize().clickable(
                    interactionSource = dismissInteraction,
                    indication = null,
                ) { layersOpen = false },
            )
            LayersPanel(
                layers = layers,
                memoryPressure = memoryPressure,
                maximumLayers = surface?.maximumLayers ?: LayerCapacity.maximum(context, canvasWidthPx, canvasHeightPx),
                previews = layerPreviews,
                selectedId = selectedLayerId,
                selectedIds = selectedLayerIds,
                referenceLayerId = referenceLayerId,
                onClipLayer = { surface?.setSelectedLayerClip(it) },
                onReferenceStrokes = { surface?.setReferenceStrokes(it); movingSelection = false; layersOpen = false },
                backgroundColor = backgroundColor,
                backgroundOpacity = backgroundOpacity,
                onBackgroundColor = { surface?.setCanvasBackgroundColor(it) },
                onBackgroundOpacity = { surface?.apply { beginOpacityAdjustment(); setCanvasBackgroundOpacity(it) } },
                onBackgroundOpacityFinished = { surface?.finishOpacityAdjustment() },
                imageTransforming = imageTransforming,
                onSelect = {
                    movingSelection = false
                    imageTransforming = false
                    surface?.selectLayer(it)
                },
                onToggleSelection = { surface?.toggleLayerSelection(it) },
                onToggleVisibility = { surface?.toggleLayerVisibility(it) },
                onBlendMode = { surface?.setSelectedLayerBlendMode(it) },
                onBlendModeAdjustmentStart = { surface?.beginBlendModeAdjustment() },
                onBlendModeAdjustmentEnd = { surface?.finishBlendModeAdjustment() },
                onOpacity = { surface?.apply { beginOpacityAdjustment(); setSelectedLayerOpacity(it) } },
                onOpacityFinished = { surface?.finishOpacityAdjustment() },
                onRename = { surface?.renameSelectedLayer(it) },
                onImageScale = { surface?.setSelectedImageScale(it) },
                onFitImage = { surface?.fitSelectedImage() },
                onOriginalImageSize = { surface?.originalSizeSelectedImage() },
                onImageTransforming = {
                    if (it) openImageTransform() else imageTransforming = false
                },
                onAddPaint = { imageTransforming = false; movingSelection = false; surface?.addPaintLayer() },
                onImportImage = { message = null; importImage() },
                // The panel is front-to-back; above means after the target in painter order.
                onReorder = { source, target, towardFront -> surface?.reorderLayer(source, target, towardFront) },
                onGroup = { source, target -> surface?.groupLayer(source, target) },
                onUngroup = { groupId -> surface?.ungroupLayers(groupId) },
                onSelectGroup = { groupId -> movingSelection = false; imageTransforming = false; surface?.selectLayerGroup(groupId) },
                onDuplicate = { imageTransforming = false; surface?.duplicateSelectedLayers() },
                onDelete = { surface?.deleteSelectedLayer() },
                onDismiss = { layersOpen = false },
                modifier = Modifier.align(if (portrait) Alignment.Center else Alignment.CenterEnd)
                    .safeDrawingPadding().padding(12.dp),
            )
        }

        if (animationOpen && !resizeOpen) animationState?.let { state ->
            AnimationPanel(
                state = state,
                layers = layers,
                selectedLayerId = selectedLayerId,
                hasSelection = hasSelection,
                onSelectFrame = { surface?.selectAnimationFrame(it) },
                onAddFrame = { surface?.addAnimationFrame() },
                onDuplicateFrame = { surface?.duplicateAnimationFrame() },
                onDeleteFrame = { surface?.deleteAnimationFrame() },
                onMoveFrame = { surface?.moveAnimationFrame(it) },
                onReorderFrame = { source, target -> surface?.reorderAnimationFrame(source, target) },
                thumbnailForFrame = { surface?.animationFrameThumbnail(it) },
                onExposure = { surface?.setAnimationExposure(it) },
                onSeekMedia = { surface?.seekMedia(it) },
                onImportMedia = { importTimelineMedia.launch(arrayOf("image/*", "video/*")) },
                onEnableVideoEdit = { surface?.enableVideoEditing() },
                onVideoEdit = { edit, time -> surface?.updateVideoEdit(edit, time) },
                onUndoVideoEdit = { surface?.undoVideoEdit(it) },
                onFps = { surface?.setAnimationFps(it) },
                onPlaybackMode = { surface?.setAnimationPlaybackMode(it) },
                onPlayPause = { surface?.toggleAnimationPlayback() },
                onOnion = { before, after, opacity -> surface?.setOnionSkin(before, after, opacity) },
                onBackground = { id, shared -> surface?.setAnimationBackground(id, shared) },
                onCopyCel = { surface?.copyCelToNewLayer(false) },
                onMoveCel = { surface?.copyCelToNewLayer(true) },
                onCopySelection = { surface?.duplicateSelection() },
                onMoveSelection = { surface?.moveSelectionToNewLayer() },
                onRecordMotion = { end, timing ->
                    if (surface?.armImageMotionRecording(end, timing) == true) imageTransforming = true
                    else message = "Select an image layer and at least two frames to record movement."
                },
                onRecordLine = {
                    if (surface?.startLiveDrawingRecording() != true) {
                        message = "Select a paint layer and turn off the eraser."
                    }
                },
                onCancelRecording = { surface?.cancelAnimationRecording() },
                onClose = { animationOpen = false },
                modifier = Modifier.align(Alignment.BottomCenter).navigationBarsPadding()
                    .padding(bottom = if (compactPhone && !portrait) 4.dp else if (compactPhone) 75.dp else if (portrait) bottomControlsHeight + 8.dp else 12.dp)
                    .onSizeChanged { timelineHeight = it.height },
            )
        }

        if (selectionTransformOpen) {
            fun cancelTransform() {
                surface?.cancelSelectionTransform()
                selectionTransformOpen = false; selectionMode = true
            }
            BackHandler { cancelTransform() }
            DisposableEffect(surface) { onDispose { surface?.cancelSelectionTransform() } }
            SelectionTransformPanel(
                initialFiltered = pixelTool == null && !smallCanvas,
                onTool = { surface?.selectionEditTool = it },
                onMesh = { surface?.transformMeshDivisions = it },
                onFilter = { surface?.setSelectionTransformFilter(it) },
                onReadScale = { surface?.selectionTransformScale() ?: (1f to 1f) },
                onScale = { x,y -> surface?.setSelectionTransformScale(x,y) },
                onRotation = { surface?.setSelectionTransformRotation(it) },
                onRadius = { surface?.photoWarpRadius = it },
                onAction = { surface?.selectionTransformAction(it) },
                onApply = {
                    if (surface?.applySelectionTransform() == true) {
                        selectionTransformOpen = false; selectionMode = true
                    }
                },
                onCancel = ::cancelTransform,
                modifier = Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(8.dp)
                    .widthIn(max = 528.dp).fillMaxWidth().heightIn(max = (viewportHeight * .55f).coerceAtMost(360.dp)),
            )
        }

        if (colorPickerOpen) {
            val dismissInteraction = remember { MutableInteractionSource() }
            Box(
                Modifier.fillMaxSize().clickable(
                    interactionSource = dismissInteraction,
                    indication = null,
                ) { colorPickerOpen = false },
            )
            ColorPickerPanel(
                initialColor = color,
                mode = ColorPickerMode.valueOf(colorPickerModeName),
                drawingPalette = drawingPalette,
                paletteColorCount = paletteColorCount,
                originalImageColors = originalImageColors,
                colorHistory = colorHistory,
                onColorSelected = { selected -> color = selected },
                onModeChanged = { colorPickerModeName = it.name },
                onPaletteColorCountChanged = { paletteColorCount = it.coerceIn(1, 8) },
                onOriginalImageColorsChanged = { originalImageColors = it },
                onClearHistory = {
                    colorHistoryPreferences.clear()
                    colorHistory = emptyList()
                },
                compact = portrait || maxHeight < 620.dp,
                modifier = Modifier.align(if (portrait) Alignment.Center else Alignment.CenterEnd)
                    .safeDrawingPadding().padding(12.dp),
            )
        }

        if (saveFailure != null && !recoveryOpen) {
            Button(onClick = { retryLeaving = false; recoveryOpen = true },
                modifier = Modifier.align(Alignment.TopCenter).safeDrawingPadding().padding(top = 64.dp)) {
                Text("Unsaved changes")
            }
        }
        if (recoveryOpen) AlertDialog(
            onDismissRequest = { recoveryOpen = false },
            title = { Text("Couldn’t save drawing") },
            text = { Text("${saveFailure.orEmpty()}\n\nLeaving without saving discards changes since the last successful save.") },
            confirmButton = {
                TextButton(onClick = {
                    recoveryOpen = false
                    saveFailure = null
                    if (retryLeaving) leaveEditor() else saveWithoutLeaving()
                }) { Text(if (retryLeaving) "Retry and leave" else "Retry save") }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = { recoveryOpen = false }) { Text("Keep drawing") }
                    TextButton(onClick = { recoveryOpen = false; onBackToGallery?.invoke() }) { Text("Leave without saving") }
                }
            },
        )

        message?.let { visibleMessage ->
            Surface(
                modifier = Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 68.dp, start = 12.dp, end = 12.dp)
                    .widthIn(max = 340.dp).clickable { message = null },
                color = Color(0xF2202125), contentColor = Color(0xFFE7E7E5),
                shape = RoundedCornerShape(14.dp), shadowElevation = 4.dp,
            ) { Text(visibleMessage, fontSize = 12.sp, modifier = Modifier.padding(horizontal = 14.dp, vertical = 9.dp)) }
        }

        if (!ready || saving || animationState?.loading == true) {
            Surface(Modifier.align(Alignment.TopStart).statusBarsPadding().padding(start = 14.dp, top = 72.dp), color = Color(0xD9202125), shape = RoundedCornerShape(12.dp)) {
                Row(Modifier.padding(horizontal = 14.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(if (!ready) "$loadingStage (${loadingSeconds}s)" else if (animationState?.loading == true) "Preparing video frame / drawing… (${loadingSeconds}s)" else if (exporting) "Exporting…" else "Saving…", color = Color.White, fontSize = 12.sp, modifier = Modifier.padding(start = 9.dp))
                }
            }
        }

        colorDropPosition?.let { position ->
            Box(Modifier.offset { IntOffset((position.x - canvasWindowOrigin.x - 18.dp.toPx()).roundToInt(),
                (position.y - canvasWindowOrigin.y - 18.dp.toPx()).roundToInt()) }
                .size(36.dp).background(Color(color.red, color.green, color.blue, color.alpha), CircleShape)
                .border(2.dp, Color.White, CircleShape))
        }
        if (colorizeOpen) ColorizeMaskDialog(surface, onHints = { transparent ->
            colorizeOpen=false
            selectDrawingTip(BrushPreset.Ink)
            assists=dev.tipstroke.core.drawing.BrushAssists(); mirrorCopies=1
            perspectiveMode=dev.tipstroke.core.geometry.PerspectiveMode.OFF
            surface?.setPerspectiveMode(perspectiveMode); surface?.clearSelection()
            size=16f; opacity=1f
            if(transparent) color=RgbaColor(1f,0f,1f)
            sync()
            message="Draw color hints, then reopen Colorize mask to Preview and Apply. Magenta marks transparency."
        }, onDismiss={colorizeOpen=false})
        if (adjustmentsOpen) RasterAdjustmentsDialog(surface) { adjustmentsOpen=false }
        if (filling) {
            BackHandler { surface?.cancelFill() }
            Surface(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 72.dp),
                shape = RoundedCornerShape(16.dp), color = Color(0xED202125)) {
                Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Filling paint layer…", color = Color.White)
                    ActionIconButton(onClick = { surface?.cancelFill() }, label = "Stop animation", icon = Icons.Outlined.Stop)
                }
            }
        }

        if (debug) DebugOverlay(diagnostics, Modifier.align(Alignment.BottomStart).navigationBarsPadding().padding(start = 22.dp, bottom = if (portrait) 116.dp else 16.dp))
    }


    } // Color-drop callbacks shared by portrait and landscape color circles.

    pickingEraser?.let { erase ->
        androidx.compose.ui.window.Dialog(onDismissRequest = { pickingEraser = null },
            properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
            Surface(Modifier.widthIn(max = 640.dp).fillMaxWidth().fillMaxHeight(.8f), shape = MaterialTheme.shapes.large) {
                TipPicker(if (erase) eraserPosition else drawingPosition, erase, if (erase) eraserId.orEmpty() else pinIds.getOrNull(pickerSlot).orEmpty(),
                    availableDockTips.values.filter { !erase || PixelTool.fromTipId(it.id.value) == null }, favoriteIds, pinIds, categories,
                    { favoriteIds = it; shelfPreferences.save(it) }, { saveDock(dock.reorder(it, availableDockTips.keys)) },
                    { categories = it; categoryStore.save(it) }, onPick = { preset ->
                        if (erase) {
                            eraserId = preset.id.value
                            pickerPreferences.edit().putString("eraser", eraserId).apply()
                        } else {
                            saveDock(dock.replace(pickerSlot, preset.id.value, availableDockTips.keys))
                            selectDrawingTip(preset)
                        }
                        pickingEraser = null
                    }, onLibrary = { librarySlot = pickerSlot.takeUnless { erase }; pickingEraser = null; brushToEdit = null; brushLibraryOpen = true },
                    onClose = { pickingEraser = null }, canRename = { p -> libraryBrushes.any { it.preset.id == p.id } },
                    onRename = { preset, name ->
                        pickerScope.launch {
                            val store = BrushLibrary(context)
                            val result = withContext(Dispatchers.IO) { runCatching {
                                store.load().map { if (it.preset.id == preset.id) it.copy(preset = it.preset.copy(displayName = name)) else it }.also(store::save)
                            } }
                            result.onSuccess { libraryBrushes = it }.onFailure { message = "Could not rename tip." }
                        }
                    })
            }
        }
    }
    fun currentTip() = brush.copy(
            baseSizePx = size.coerceIn(2f, 65536f), opacity = opacity.coerceIn(.05f, 1f), hardness = brushHardness,
            pressureToSize = if (pressureSize) PressureCurve(pressureSizeStart, 1f, pressureSizeExponent) else PressureCurve(1f, 1f, 1f),
            pressureToOpacity = if (pressureOpacity) PressureCurve(pressureOpacityStart, 1f, pressureOpacityExponent) else PressureCurve(1f, 1f, 1f),
            speedTaper = if (speedTaper) speedTaperAmount else 0f,
            pencilPointSize = pencilPointSize, pencilTiltSensitivity = pencilTiltSensitivity,
            pencilShadeSize = pencilShadeSize, pencilShadeOpacity = pencilShadeOpacity, pencilGrain = pencilGrain,
            pencilTiltMode = pencilTiltMode, pencilShadeStartRadians = pencilShadeStartRadians,
            pencilShadeTransitionRadians = pencilShadeTransitionRadians,
        )
    if (brushLibraryOpen) BrushLibraryDialog(
        favoriteIds = favoriteIds, onCategoriesChanged = { categories = it }, editBrushId = brushToEdit,
        onFavorites = { favoriteIds = it; shelfPreferences.save(it) },
        onLibraryChanged = { updated ->
            val removed = libraryBrushes.map { it.preset.id.value }.toSet() - updated.map { it.preset.id.value }.toSet()
            if (removed.isNotEmpty()) saveDock(dock.without(removed))
            libraryBrushes = updated
        },
        current = pixelTool?.preset ?: currentTip(),
        onUse = { preset ->
            if (PixelTool.fromTipId(preset.id.value) == null && !brushPreferences.hasTuning(preset)) brushPreferences.save(preset, preset.creatorTuning())
            librarySlot?.let { saveDock(dock.replace(it, preset.id.value, availableDockTips.keys + preset.id.value)) }
            selectDrawingTip(preset)
        },
        onDismiss = { librarySlot = null; brushLibraryOpen = false; brushToEdit = null },
    )

    if (brushStudioOpen) {
        val entry = libraryBrushes.find { it.preset.id == brush.id }
        val baseline = entry?.defaultPreset ?: BrushPreset.libraryBuiltIns.find { it.id == brush.id } ?: brush
        var savingBrush by remember { mutableStateOf(false) }
        var brushError by remember { mutableStateOf<String?>(null) }
        fun finish(value: BrushPreset, replaceDefault: Boolean, afterSave: () -> Unit) {
            if (savingBrush) return
            if (entry == null) {
                brushPreferences.saveWorkingPreset(value)
                afterSave()
                return
            }
            savingBrush = true
            val next = libraryBrushes.map {
                if (it != entry) it else it.edited(value).let { edited ->
                    if (replaceDefault && entry.ownsDefault) edited.copy(resetPreset = value) else edited
                }
            }
            pickerScope.launch {
                val result = withContext(Dispatchers.IO) { runCatching { BrushLibrary(context).save(next) } }
                savingBrush = false
                result.onSuccess { libraryBrushes = next; afterSave() }
                    .onFailure { brushError = it.message ?: "Could not save this brush." }
            }
        }
        if ((brush.stamp != null || brush.ink != null) && !erasing) {
            androidx.compose.ui.window.Dialog(onDismissRequest = { if (!savingBrush) brushStudioOpen = false }) {
                Surface(Modifier.widthIn(max = 352.dp).heightIn(max = 540.dp).fillMaxHeight(.8f), shape = MaterialTheme.shapes.large) {
                    dev.tipstroke.ui.BrushAdjustmentPanel(currentTip(), baseline, entry?.ownsDefault == true, touchDrawing,
                        cancel = { brushStudioOpen = false }, done = { value, finger, replace ->
                            finish(value, replace) {
                                brush = value
                                applyTuning(value.creatorTuning())
                                touchDrawing = finger
                                onGestureSettingsChange?.invoke(gestureSettings.copy(oneFingerDrag = if (finger) FingerAction.DRAW else FingerAction.NAVIGATE))
                                brushStudioOpen = false
                            }
                        }, enabled = !savingBrush) {
                            Text(brushError ?: brush.displayName, Modifier.padding(horizontal = 14.dp))
                        }
                }
            }
        } else {
            val original = remember { BrushTuning(size, opacity, brushHardness, pressureSize, pressureOpacity, speedTaper,
                pencilPointSize, pencilTiltSensitivity, pencilShadeSize, pencilShadeOpacity, pencilGrain, pencilTiltMode,
                pencilShadeStartRadians, pencilShadeTransitionRadians, pressureSizeStart, pressureSizeExponent,
                pressureOpacityStart, pressureOpacityExponent, speedTaperAmount) }
            val originalEraserHardness = remember { eraserHardness }
            fun cancel() {
                applyTuning(original)
                eraserHardness = originalEraserHardness
                brushStudioOpen = false
            }
            BrushStudioDialog(
                toolName = if (erasing) "Eraser" else brush.displayName,
                brush = brush,
                erasing = erasing,
                opacity = opacity,
                supportsHardness = erasing || brush.engine == BrushEngine.AIRBRUSH,
                hardness = if (erasing) eraserHardness else brushHardness,
                pressureSize = pressureSize,
                pressureOpacity = pressureOpacity,
                speedTaper = speedTaper,
                pressureSizeStart = pressureSizeStart,
                pressureSizeExponent = pressureSizeExponent,
                pressureOpacityStart = pressureOpacityStart,
                pressureOpacityExponent = pressureOpacityExponent,
                speedTaperAmount = speedTaperAmount,
                supportsPencilTilt = !erasing && brush.engine == BrushEngine.PENCIL,
                pencilPointSize = pencilPointSize,
                pencilTiltSensitivity = pencilTiltSensitivity,
                pencilShadeSize = pencilShadeSize,
                pencilShadeOpacity = pencilShadeOpacity,
                pencilGrain = pencilGrain,
                pencilTiltMode = pencilTiltMode,
                pencilShadeStartRadians = pencilShadeStartRadians,
                pencilShadeTransitionRadians = pencilShadeTransitionRadians,
                onHardness = { if (erasing) eraserHardness = it else brushHardness = it },
                onPressureSize = { pressureSize = it },
                onPressureOpacity = { pressureOpacity = it },
                onSpeedTaper = { speedTaper = it },
                onPressureSizeStart = { pressureSizeStart = it },
                onPressureSizeExponent = { pressureSizeExponent = it },
                onPressureOpacityStart = { pressureOpacityStart = it },
                onPressureOpacityExponent = { pressureOpacityExponent = it },
                onSpeedTaperAmount = { speedTaperAmount = it },
                onPencilPointSize = { pencilPointSize = it },
                onPencilTiltSensitivity = { pencilTiltSensitivity = it },
                onPencilShadeSize = { pencilShadeSize = it },
                onPencilShadeOpacity = { pencilShadeOpacity = it },
                onPencilGrain = { pencilGrain = it },
                onPencilTiltMode = { pencilTiltMode = it },
                onPencilShadeStartRadians = { pencilShadeStartRadians = it },
                onPencilShadeTransitionRadians = { pencilShadeTransitionRadians = it },
                onReset = {
                    if (erasing) {
                        val factory = BrushTuning(32f, 1f, .35f, true, true, false)
                        applyTuning(factory)
                        eraserHardness = factory.hardness
                    } else applyTuning(baseline.creatorTuning())
                },
                canSetDefault = !erasing && entry?.ownsDefault == true,
                busy = savingBrush, error = brushError,
                onDone = { replace ->
                    if (erasing) brushStudioOpen = false
                    else finish(currentTip(), replace) { brushStudioOpen = false }
                },
                onDismiss = ::cancel,
                onLibrary = { cancel(); brushLibraryOpen = true },
            )
        }
    }

    if (projectExportOpen && library != null && documentId != null) {
        GalleryTransfer(library, listOf(documentId), { projectExportOpen = false }, {})
    }
    if (processOpen) surface?.let { active ->
        ProcessRecordingDialog(active, onDismiss = { processOpen = false }) { format ->
            processOpen = false
            pendingProcessExport = format
            exportDestination.launch(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = format.mimeType
                putExtra(Intent.EXTRA_TITLE, "TipStroke-progress.${format.extension}")
            })
        }
    }

    if (exportOpen && animationState != null) AnimationExportDialog(
        documentName, editorWidthPx, editorHeightPx,
        onDismiss = { exportOpen = false },
        onStillImage = { exportOpen = false; stillExportOpen = true },
        hasMedia = animationState?.hasMedia == true,
    ) { request ->
        exportOpen = false
        val active = surface ?: return@AnimationExportDialog
        if (request.destination != ArtworkDestination.FILE) {
            deliver(request.destination, request.fileName, request.format.mimeType) { uri, done ->
                active.exportAnimation(uri, request.format, request.scale, request.timing, done)
            }
            return@AnimationExportDialog
        }
        pendingAnimationExport = request
        exportDestination.launch(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = request.format.mimeType
            putExtra(Intent.EXTRA_TITLE, request.fileName)
        })
    }
    if (stillExportOpen || (exportOpen && animationState == null)) ExportDrawingDialog(documentName, editorWidthPx, editorHeightPx, onDismiss = {
        exportOpen = false; stillExportOpen = false
    }) { request ->
        exportOpen = false
        stillExportOpen = false
        val active = surface ?: return@ExportDrawingDialog
        if (request.destination != ArtworkDestination.FILE) {
            deliver(request.destination, request.fileName, request.format.mimeType) { uri, done ->
                active.exportDrawing(uri, request.format, request.quality, request.scale, request.transparent, done)
            }
            return@ExportDrawingDialog
        }
        pendingExport = request
        exportDestination.launch(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = request.format.mimeType
            putExtra(Intent.EXTRA_TITLE, request.fileName)
        })
    }

    if (snapOptionsOpen) AlertDialog(
        onDismissRequest = { snapOptionsOpen = false },
        title = { Text("Image snapping") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Switch(photoSnapping,{ enabled ->
                        photoSnapping=enabled
                        onGestureSettingsChange?.invoke(gestureSettings.copy(imageSnapping=enabled))
                    },Modifier.semantics { contentDescription="Enable image snapping" })
                    Text("Snapping")
                }
                Text("Align edges, corners and centers with the canvas or other images. Drag away to release.")
                Spacer(Modifier.height(12.dp))
                Text("Angle spacing")
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    listOf(5, 15, 30, 45, 90).forEach { angle ->
                        FilterChip(selected = gestureSettings.imageSnapAngle == angle,
                            onClick = { onGestureSettingsChange?.invoke(gestureSettings.copy(imageSnapAngle = angle)) },
                            label = { Text("$angle°") })
                    }
                }
                Text("Snap strength: ${(gestureSettings.imageSnapStrength * 100).roundToInt()}%")
                Slider(gestureSettings.imageSnapStrength,
                    { onGestureSettingsChange?.invoke(gestureSettings.copy(imageSnapStrength = it)) },
                    modifier = Modifier.semantics { contentDescription = "Image snap strength" })
                Text("Light catches only very close alignments. Strong catches from farther away.")
            }
        },
        confirmButton = { ActionIconButton(onClick = { snapOptionsOpen = false }, label = "Done", icon = Icons.Outlined.Check) },
    )

    if (resolutionOpen) {
        val targetWidth = kotlin.math.ceil(editorWidthPx * resolutionFactor).toInt()
        val targetHeight = kotlin.math.ceil(editorHeightPx * resolutionFactor).toInt()
        AlertDialog(
            onDismissRequest = { if (!reducingResolution) resolutionOpen = false },
            title = { Text("Reduce drawing resolution") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("Scale the entire drawing and all animation frames to use less memory. Layers stay separate. This removes pixel detail and clears undo history. Export a project copy first if you need the original resolution.")
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        listOf(.5f, .25f).forEach { factor ->
                            FilterChip(selected = resolutionFactor == factor, enabled = !reducingResolution,
                                onClick = { resolutionFactor = factor }, label = { Text("${(factor * 100).toInt()}%") })
                        }
                    }
                    Text("$editorWidthPx × $editorHeightPx → $targetWidth × $targetHeight px")
                    Text("Layer allowance: ${LayerCapacity.maximum(context, targetWidth, targetHeight)} · Raster pixels: ${(resolutionFactor * resolutionFactor * 100).roundToInt()}% of original")
                    Text("Image and video source files keep their original quality. Their placement scales with the drawing.", style = MaterialTheme.typography.bodySmall)
                    if (reducingResolution) { LinearProgressIndicator(Modifier.fillMaxWidth()); Text("Reducing all drawings…") }
                }
            },
            confirmButton = {
                ActionIconButton(enabled = !reducingResolution && targetWidth >= 16 && targetHeight >= 16, onClick = {
                    val view = surface ?: return@ActionIconButton
                    reducingResolution = true
                    view.reduceResolution(resolutionFactor) { result ->
                        reducingResolution = false
                        result.fold(onSuccess = {
                            editorWidthPx = view.canvasWidthPx; editorHeightPx = view.canvasHeightPx
                            resolutionOpen = false; resizeOpen = false
                            saveWithoutLeaving()
                        }, onFailure = { message = it.message ?: "Could not reduce resolution." })
                    }
                }, label = "Reduce resolution", icon = Icons.Outlined.PhotoSizeSelectSmall)
            },
            dismissButton = { ActionIconButton(enabled = !reducingResolution, onClick = { resolutionOpen = false }, label = "Cancel", icon = Icons.Outlined.Close) },
        )
    }

    if (animationActivationOpen) AlertDialog(
        onDismissRequest = { animationActivationOpen = false },
        title = { Text("Start animation") },
        text = { Text("Where should the current artwork go? You can change a layer between shared background and animated cel later.") },
        confirmButton = { ActionIconButton(onClick = {
            surface?.enableAnimation(false)
            animationActivationOpen = false
            animationOpen = true
        }, label = "First frame", icon = Icons.Outlined.FirstPage) },
        dismissButton = { ActionIconButton(onClick = {
            surface?.enableAnimation(true)
            animationActivationOpen = false
            animationOpen = true
        }, label = "Shared background", icon = Icons.Outlined.Layers) },
    )

    }
}

@Composable
private fun EditorChrome(
    previewLabel: String, onPreview: () -> Unit,
    canUndo: Boolean,
    canRedo: Boolean,
    debug: Boolean,
    layersOpen: Boolean,
    zoomPercent: Int,
    showTopColorSwitcher: Boolean,
    color: RgbaColor,
    frequentColors: List<RgbaColor>,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onReset: () -> Unit,
    onDebug: () -> Unit,
    onLayers: () -> Unit,
    onColor: (RgbaColor) -> Unit,
    onOpenColorPicker: () -> Unit,
    onBack: (() -> Unit)?,
    onExport: () -> Unit, onProject: () -> Unit, onReplay: () -> Unit,
    onResize: () -> Unit,
    animationOpen: Boolean,
    onAnimation: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Box(modifier) {
        Row(Modifier.align(Alignment.TopStart).padding(12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (onBack != null) ChromeGroup { TipHint("Back to gallery") { IconButton(onClick = onBack, modifier = Modifier.semantics { contentDescription = "Back to gallery" }) { BackIcon() } } }
            ChromeGroup {
                IconAction("Undo", enabled = canUndo, onClick = onUndo) { UndoIcon() }
                IconAction("Redo", enabled = canRedo, onClick = onRedo) { RedoIcon() }
                CompositionLocalProvider(LocalContentColor provides Color.White) { TipAction("Fit canvas", Icons.Outlined.CenterFocusStrong, onClick = onReset) }
                Text("$zoomPercent%", color = Color(0xFFD8D9DC), fontSize = 11.sp, modifier = Modifier.padding(horizontal = 10.dp))
            }
        }
        ChromeGroup(Modifier.align(Alignment.TopEnd).padding(12.dp)) {
            TipHint("Layers") { IconButton(onClick = onLayers, modifier = Modifier.semantics { contentDescription = "Layers" }) { LayersIcon(if (layersOpen) Color(0xFFED6A5A) else Color.White) } }
            if (showTopColorSwitcher) {
                ColorSwitcher(color, frequentColors, onColor, onOpenColorPicker, compact = true, embedded = true)
            }
            CompositionLocalProvider(LocalContentColor provides Color.White) { TipAction("Export", Icons.Outlined.FileDownload, onClick = onExport) }
            CompositionLocalProvider(LocalContentColor provides Color.White) { TipAction("Resize", Icons.Outlined.Crop, onClick = onResize) }
            CompositionLocalProvider(LocalContentColor provides if (animationOpen) Color(0xFFED6A5A) else Color.White) {
                TipAction("Animate", Icons.Outlined.Movie, onClick = onAnimation)
            }
            var menuOpen by remember { mutableStateOf(false) }
            Box {
                IconAction("More canvas actions", true, { menuOpen = true }) { MoreIcon() }
                DropdownMenu(menuOpen, { menuOpen = false }) {
                    DropdownMenuItem(text = { Text("Replay drawing progress") }, onClick = { menuOpen = false; onReplay() })
                    DropdownMenuItem(text = { Text("Export editable project") }, onClick = { menuOpen = false; onProject() })
                    DropdownMenuItem(text = { Text(previewLabel) }, onClick = { menuOpen = false; onPreview() })
                    DropdownMenuItem(text = { Text(if (debug) "Hide diagnostics" else "Diagnostics") },
                        onClick = { menuOpen = false; onDebug() })
                }
            }
        }
    }
}

@Composable
private fun PhoneEditorChrome(
    previewLabel: String, onPreview: () -> Unit,
    canUndo: Boolean,
    canRedo: Boolean,
    touchDrawing: Boolean,
    layersOpen: Boolean,
    color: RgbaColor,
    frequentColors: List<RgbaColor>, onColor: (RgbaColor) -> Unit,
    menuOpen: Boolean,
    onMenuOpenChange: (Boolean) -> Unit,
    onBack: (() -> Unit)?,
    onUndo: () -> Unit,
    onRedo: () -> Unit,
    onTouchDrawing: (Boolean) -> Unit,
    onColorPicker: () -> Unit,
    onLayers: () -> Unit,
    onReset: () -> Unit,
    onExport: () -> Unit, onProject: () -> Unit, onReplay: () -> Unit,
    onResize: () -> Unit,
    onAnimation: () -> Unit,
    onDebug: () -> Unit,
    onHide: () -> Unit,
    vertical: Boolean = false,
    reverseCells: Boolean = false,
    modifier: Modifier = Modifier,
) {
    Surface(
        modifier.then(if (vertical) Modifier else Modifier.widthIn(max = 520.dp)),
        color = Color(0xE6202125),
        shape = RoundedCornerShape(18.dp),
        border = BorderStroke(1.dp, Color(0xB345474D)),
    ) {
        val actions: @Composable () -> Unit = {
            if (onBack != null) {
                TipHint("Back to gallery") { IconButton(onClick = onBack, modifier = Modifier.size(38.dp).semantics { contentDescription = "Back to gallery" }) { BackIcon() } }
            }
            PhoneIconAction("Undo", canUndo, onUndo) { UndoIcon() }
            PhoneIconAction("Redo", canRedo, onRedo) { RedoIcon() }
            CompositionLocalProvider(LocalContentColor provides Color.White) {
                TipAction(
                    if (touchDrawing) "Touch draws; switch to navigation" else "Touch navigates; switch to drawing",
                    if (touchDrawing) Icons.Outlined.Draw else Icons.Outlined.PanTool,
                ) { onTouchDrawing(!touchDrawing) }
            }
            if (vertical) {
                Box(Modifier.size(30.dp).clip(CircleShape).background(Color(color.red, color.green, color.blue, color.alpha))
                    .border(2.dp, Color.White, CircleShape).colorDrop(color).clickable(onClick = onColorPicker)
                    .semantics { contentDescription = "Open color picker" })
                val shelf = LocalColorShelf.current
                Box(Modifier.widthIn(max = 48.dp).horizontalScroll(rememberScrollState())) {
                    dev.tipstroke.ui.QuickColorGrid((shelf?.saved.orEmpty() + frequentColors).distinct().take(shelf?.slots ?: 4), onColor) { Modifier.colorDrop(it) }
                }
            } else ColorSwitcher(color, frequentColors, onColor, onColorPicker, compact = true, embedded = true)
            TipHint("Layers") { IconButton(onClick = onLayers, modifier = Modifier.size(38.dp).semantics { contentDescription = "Layers" }) {
                LayersIcon(if (layersOpen) Color(0xFFED6A5A) else Color.White)
            } }
            Box {
                TipHint("More canvas actions") { IconButton(
                    onClick = { onMenuOpenChange(true) },
                    modifier = Modifier.size(38.dp).semantics { contentDescription = "More canvas actions" },
                ) { MoreIcon() } }
                DropdownMenu(expanded = menuOpen, onDismissRequest = { onMenuOpenChange(false) }) {
                    DropdownMenuItem(text = { Text("Replay drawing progress") }, onClick = { onMenuOpenChange(false); onReplay() })
                    DropdownMenuItem(text = { Text("Export editable project") }, onClick = { onMenuOpenChange(false); onProject() })
                    DropdownMenuItem(text = { Text("Fit canvas") }, onClick = { onMenuOpenChange(false); onReset() })
                    DropdownMenuItem(text = { Text(previewLabel) }, onClick = { onMenuOpenChange(false); onPreview() })
                    DropdownMenuItem(text = { Text("Export") }, onClick = { onMenuOpenChange(false); onExport() })
                    DropdownMenuItem(text = { Text("Resize canvas") }, onClick = { onMenuOpenChange(false); onResize() })
                    DropdownMenuItem(text = { Text("Animate") }, onClick = { onMenuOpenChange(false); onAnimation() })
                    DropdownMenuItem(text = { Text("Diagnostics") }, onClick = { onMenuOpenChange(false); onDebug() })
                    HorizontalDivider()
                    DropdownMenuItem(text = { Text("Hide controls") }, onClick = onHide)
                }
            }
        }
        val scroll = rememberScrollState()
        DockCells(!vertical, reverseCells, if (vertical) 4.dp else 0.dp,
            if (vertical) Modifier.verticalScroll(scroll).padding(vertical = 4.dp)
            else Modifier.height(48.dp).horizontalScroll(scroll).padding(horizontal = 3.dp), actions)

    }
}

@Composable
private fun PhoneChromeHandle(onClick: () -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier.size(48.dp).clickable(onClick = onClick).semantics { contentDescription = "Show drawing controls" },
        color = Color(0xD9202125),
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(1.dp, Color(0xB345474D)),
    ) {
        Box(contentAlignment = Alignment.Center) { MoreIcon() }
    }
}

@Composable private fun ChromeGroup(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.background(Color(0xD9202125), RoundedCornerShape(16.dp))
            .border(1.dp, Color(0xB345474D), RoundedCornerShape(16.dp)).padding(horizontal = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        content = content,
    )
}


@Composable private fun IconAction(label: String, enabled: Boolean, onClick: () -> Unit, icon: @Composable () -> Unit) { TipHint(label) { IconButton(onClick, enabled = enabled, modifier = Modifier.semantics { contentDescription = label }) { icon() } } }
@Composable private fun PhoneIconAction(label: String, enabled: Boolean, onClick: () -> Unit, icon: @Composable () -> Unit) { TipHint(label) { IconButton(onClick, enabled = enabled, modifier = Modifier.size(38.dp).semantics { contentDescription = label }) { icon() } } }
@Composable private fun UndoIcon() = ArcArrow(false)
@Composable private fun RedoIcon() = ArcArrow(true)
@Composable private fun ArcArrow(mirror: Boolean) { Canvas(Modifier.size(23.dp).graphicsLayer { scaleX = if (mirror) -1f else 1f }) { val path = Path().apply { moveTo(size.width*.85f,size.height*.72f); cubicTo(size.width*.85f,size.height*.3f,size.width*.45f,size.height*.22f,size.width*.24f,size.height*.42f); moveTo(size.width*.24f,size.height*.42f); lineTo(size.width*.28f,size.height*.17f); moveTo(size.width*.24f,size.height*.42f); lineTo(size.width*.48f,size.height*.43f) }; drawPath(path, Color.White, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)) } }
@Composable private fun LayersIcon(color: Color) { Canvas(Modifier.size(23.dp)) { val stroke = Stroke(1.7.dp.toPx(), join = StrokeJoin.Round); val radius = androidx.compose.ui.geometry.CornerRadius(2.dp.toPx()); drawRoundRect(color, Offset(2.dp.toPx(), 3.dp.toPx()), androidx.compose.ui.geometry.Size(17.dp.toPx(), 14.dp.toPx()), radius, style = stroke); drawRoundRect(color.copy(alpha = .7f), Offset(5.dp.toPx(), 7.dp.toPx()), androidx.compose.ui.geometry.Size(17.dp.toPx(), 14.dp.toPx()), radius, style = stroke) } }
@Composable private fun BackIcon() { Canvas(Modifier.size(22.dp)) { val width = 2.dp.toPx(); drawLine(Color.White, Offset(size.width * .78f, size.height * .5f), Offset(size.width * .22f, size.height * .5f), width, StrokeCap.Round); drawLine(Color.White, Offset(size.width * .22f, size.height * .5f), Offset(size.width * .46f, size.height * .24f), width, StrokeCap.Round); drawLine(Color.White, Offset(size.width * .22f, size.height * .5f), Offset(size.width * .46f, size.height * .76f), width, StrokeCap.Round) } }
@Composable private fun MoreIcon() { Canvas(Modifier.size(22.dp)) { repeat(3) { index -> drawCircle(Color.White, 1.8.dp.toPx(), Offset(size.width * (.28f + index * .22f), size.height / 2f)) } } }
@Composable private fun TuneIcon(color: Color) { Canvas(Modifier.size(23.dp)) { val width = 1.8.dp.toPx(); val xs = listOf(.28f, .5f, .72f); val knobs = listOf(.35f, .68f, .45f); xs.forEachIndexed { index, x -> drawLine(color.copy(alpha = .8f), Offset(size.width*x, size.height*.18f), Offset(size.width*x, size.height*.82f), width, StrokeCap.Round); drawCircle(color, 3.dp.toPx(), Offset(size.width*x, size.height*knobs[index])) } } }

@Composable private fun DebugOverlay(d: CanvasDiagnostics, modifier: Modifier = Modifier) {
    val accent = when (d.memoryPressure) {
        MemoryPressure.NORMAL -> Color(0xFF91C7A3)
        MemoryPressure.ELEVATED -> Color(0xFFFFC66D)
        MemoryPressure.CRITICAL -> Color(0xFFFF7D72)
    }
    val memory = if (d.processBudgetBytes > 0L) {
        "mem ${formatBytes(d.processBytes)} / ${formatBytes(d.processBudgetBytes)}  •  doc ${formatBytes(d.documentBytes)}\n" +
            "~${d.fullLayersRemaining} full layers left  •  ${formatBytes(d.fullLayerBytes)} each  •  device ${formatBytes(d.deviceAvailableBytes)} available"
    } else "memory sampling…"
    Column(modifier.background(Color(0xE617181B), RoundedCornerShape(10.dp)).padding(10.dp)) {
        Text("${d.fps.roundToInt()} fps  •  ${d.tool.lowercase()}  •  p ${"%.2f".format(d.pressure)}  •  tilt ${"%.2f".format(d.tiltRadians)}", color = Color(0xFFD8D9DC), fontSize = 11.sp, lineHeight = 16.sp)
        Text("${d.sampleRateHz.roundToInt()} Hz  •  ${d.allocatedTiles} tiles  •  ${d.dirtyTiles} dirty  •  ${formatBytes(d.undoBytes)} undo", color = Color(0xFFD8D9DC), fontSize = 11.sp, lineHeight = 16.sp)
        Text(memory, color = accent, fontSize = 11.sp, lineHeight = 16.sp)
        Text("Advisory: sparse layers vary with painted area and undo history", color = Color(0xFF92959B), fontSize = 9.sp, lineHeight = 13.sp)
    }
}

private fun formatBytes(bytes: Long): String = when {
    bytes >= 1024L * 1024 * 1024 -> "%.1f GiB".format(bytes / (1024.0 * 1024 * 1024))
    bytes >= 1024L * 1024 -> "%.0f MiB".format(bytes / (1024.0 * 1024))
    else -> "${bytes / 1024} KiB"
}


@Composable
private fun CanvasPreviewArtwork(surface: DrawingSurface) {
    var image by remember(surface) { mutableStateOf<ImageBitmap?>(null) }
    DisposableEffect(surface) {
        var pending = false
        val refresh = Runnable {
            pending = false
            image = surface.renderCanvasPreview().asImageBitmap()
        }
        val request = {
            if (!pending) {
                pending = true
                surface.postOnAnimation(refresh)
            }
        }
        surface.canvasPreviewInvalidated = request
        request()
        onDispose {
            surface.canvasPreviewInvalidated = null
            surface.removeCallbacks(refresh)
        }
    }
    image?.let { Image(it, null, Modifier.fillMaxSize()) }
}
