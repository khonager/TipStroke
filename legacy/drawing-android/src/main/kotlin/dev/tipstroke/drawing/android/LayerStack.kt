package dev.tipstroke.drawing.android

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import dev.tipstroke.core.geometry.SelectionRegion
import dev.tipstroke.core.model.*
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

internal sealed class CanvasLayerRuntime {
    abstract val id: LayerId
    abstract var name: String
    abstract var visible: Boolean
    abstract var opacity: Float
    var blendMode: LayerBlendMode = LayerBlendMode.NORMAL
    var activeAtFrame: Boolean = true
    var groupId: String? = null
    var colorizeMask: dev.tipstroke.core.effects.ColorizeMask? = null
    var clipSourceId: LayerId? = null
    abstract fun summary(): LayerSummary
}

internal class RasterLayerRuntime(
    override val id: LayerId,
    override var name: String,
    override var visible: Boolean = true,
    override var opacity: Float = 1f,
    var tiles: TileStore,
) : CanvasLayerRuntime() {
    override fun summary() = LayerSummary(id, name, LayerKind.RASTER, visible, opacity, groupId = groupId, clipSourceId = clipSourceId, blendMode = blendMode)
}

internal class ImageLayerRuntime(
    override val id: LayerId,
    override var name: String,
    override var visible: Boolean = true,
    override var opacity: Float = 1f,
    val source: OriginalImageSource,
    var transform: ImageTransform,
    /** White pixels mark erased source pixels; the original image is never rewritten. */
    val mask: TileStore = TileStore(source.width, source.height),
) : CanvasLayerRuntime() {
    override fun summary() = LayerSummary(
        id, name, LayerKind.IMAGE, visible, opacity,
        source.width, source.height, transform.scale, groupId, clipSourceId, blendMode,
    )
}

internal class LayerStack(
    private val resolver: ContentResolver,
    var canvasWidth: Int,
    var canvasHeight: Int,
    private val invalidate: () -> Unit,
) {
    var mediaColorAt: ((Float, Float) -> Int)? = null

    /** Back-to-front painter's order. */
    val layers = mutableListOf<CanvasLayerRuntime>()
    var backgroundColor: Int = android.graphics.Color.WHITE
        private set
    var backgroundOpacity: Float = 1f
        private set
    fun setBackground(color: Int = backgroundColor, opacity: Float = backgroundOpacity) {
        backgroundColor = color or -0x1000000
        backgroundOpacity = opacity.coerceIn(0f, 1f)
        invalidate()
    }
    var selectedId: LayerId
        private set
    private val selectedIds = linkedSetOf<LayerId>()

    init {
        val initial = newRaster("Paint 1")
        layers += initial
        selectedId = initial.id
        selectedIds += initial.id
    }

    fun selected(): CanvasLayerRuntime = layers.first { it.id == selectedId }
    fun selectedRaster(): RasterLayerRuntime? = selected() as? RasterLayerRuntime
    fun selectedRasters(): List<RasterLayerRuntime> = layers.filterIsInstance<RasterLayerRuntime>().filter { it.id in selectedIds }
    fun selectedImage(): ImageLayerRuntime? = selected() as? ImageLayerRuntime
    fun selectedImages(): List<ImageLayerRuntime> = layers.filterIsInstance<ImageLayerRuntime>().filter { it.id in selectedIds }
    fun selectedLayerIds(): Set<LayerId> = selectedIds.toSet()
    fun summariesFrontToBack(): List<LayerSummary> = layers.asReversed().map { it.summary() }
    fun previewsFrontToBack(sizePx: Int): Map<LayerId, Bitmap> = layers.asReversed().associate { layer ->
        layer.id to renderPreview(layer, sizePx.coerceAtLeast(1))
    }

    fun canvasPreview(size: Int, media: MediaSource?, frame: Bitmap?): Bitmap {
        val scale = minOf(1f, size.toFloat() / maxOf(canvasWidth, canvasHeight))
        val preview = Bitmap.createBitmap((canvasWidth * scale).roundToInt().coerceAtLeast(1),
            (canvasHeight * scale).roundToInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(preview)
        canvas.scale(preview.width.toFloat() / canvasWidth, preview.height.toFloat() / canvasHeight)
        canvas.drawColor((backgroundColor and 0x00ffffff) or ((backgroundOpacity * 255).roundToInt() shl 24))
        if (media != null && frame != null) {
            canvas.drawBitmap(frame, null, RectF(0f, 0f, media.width * media.canvasScale, media.height * media.canvasScale),
                Paint(Paint.FILTER_BITMAP_FLAG))
        }
        for (layer in layers) {
            if (layer.visible && layer.opacity > 0f) drawLayerContent(canvas, layer, composite = true)
        }
        return preview
    }

    /** Small composite preview for a timeline frame, without installing its cels. */
    fun renderAnimationFrameThumbnail(animation: AnimationRuntime, frameId: FrameId, sizePx: Int, mediaBitmap: Bitmap? = null): Bitmap {
        val size = sizePx.coerceAtLeast(1)
        val preview = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(preview)
        val scale = minOf(size.toFloat() / canvasWidth, size.toFloat() / canvasHeight)
        canvas.drawColor((backgroundColor and 0x00ffffff) or
            ((backgroundOpacity * 255).roundToInt().coerceIn(0, 255) shl 24))
        canvas.translate((size - canvasWidth * scale) / 2f, (size - canvasHeight * scale) / 2f)
        canvas.scale(scale, scale)
        canvas.clipRect(0f, 0f, canvasWidth.toFloat(), canvasHeight.toFloat())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        animation.media?.let { media -> mediaBitmap?.let {
            canvas.drawBitmap(it, null, RectF(0f, 0f, media.width * media.canvasScale, media.height * media.canvasScale), paint)
        } }
        fun drawFrameLayer(layer: CanvasLayerRuntime, coverage: Boolean = false, ancestors: Set<LayerId> = emptySet()) {
            if (layer.id in ancestors || (!coverage && (!layer.visible || layer.opacity <= 0f))) return
            val clipSource = layer.clipSourceId?.let { id -> layers.firstOrNull { it.id == id } }
            drawWithLayerClip(canvas, clipSource?.let { { drawFrameLayer(it, true, ancestors + layer.id) } }, if (coverage) LayerBlendMode.NORMAL else layer.blendMode) {
                val shared = animation.isBackground(layer.id)
                paint.alpha = (if (coverage) 255f else layer.opacity * 255).roundToInt().coerceIn(0, 255)
                when (layer) {
                    is RasterLayerRuntime -> (if (shared) layer.tiles else animation.celRaster(layer.id, frameId))?.draw(canvas, paint)
                    is ImageLayerRuntime -> {
                        val transform = if (shared) layer.transform else animation.celImageTransform(layer.id, frameId)
                        if (transform != null) layer.source.bitmapOrRequest()?.let { source ->
                            canvas.drawPhoto(source, layer.source.width, layer.source.height, transform, paint, layer.mask.photoMaskTiles(), coverage = coverage)
                        }
                    }
                }
            }
        }
        layers.forEach { drawFrameLayer(it) }
        return preview
    }
    fun allocatedTiles(): Int = layers.sumOf { layer ->
        when (layer) {
            is RasterLayerRuntime -> layer.tiles.allocatedTileCount
            is ImageLayerRuntime -> layer.mask.allocatedTileCount
        }
    }
    fun lastDirtyTiles(): Int = selectedRaster()?.tiles?.lastDirtyTiles?.size ?: 0
    fun undoBytes(): Long = layers.sumOf { layer ->
        when (layer) {
            is RasterLayerRuntime -> layer.tiles.history.estimatedBytes
            is ImageLayerRuntime -> layer.mask.history.estimatedBytes
        }
    }
    fun estimatedDocumentBytes(): Long = undoBytes() + layers.sumOf { layer ->
        when (layer) {
            is RasterLayerRuntime -> layer.tiles.allocatedTileBytes
            is ImageLayerRuntime -> layer.mask.allocatedTileBytes + layer.source.cachedBitmapBytes()
        }
    }

    fun selectedStore(): TileStore? = when (val layer = selected()) {
        is RasterLayerRuntime -> layer.tiles
        is ImageLayerRuntime -> layer.mask
    }

    /** Called after animation cels are remapped, so only shared raster stores are changed here. */
    fun resizeCanvas(width: Int, height: Int, offsetX: Int, offsetY: Int, animation: AnimationRuntime?) {
        animation?.resizeCanvas(width, height, offsetX, offsetY)
        layers.forEach { layer ->
            when (layer) {
                is RasterLayerRuntime -> if (animation == null || animation.isBackground(layer.id)) {
                    val previous = layer.tiles
                    layer.tiles = previous.resized(width, height, offsetX, offsetY)
                    previous.discard()
                }
                is ImageLayerRuntime -> layer.transform = layer.transform.copy(
                    centerX = layer.transform.centerX + offsetX,
                    centerY = layer.transform.centerY + offsetY,
                )
            }
        }
        canvasWidth = width
        canvasHeight = height
        invalidate()
    }

    /**
     * Samples the composited, visible artwork and groups nearby pixels into the requested
     * number of weighted average colors. Transparent canvas pixels are ignored so the paper
     * color does not overwhelm a sparse drawing.
     */
    fun visiblePalette(limit: Int, originalImageColors: Boolean = false): List<RgbaColor> {
        val colorCount = limit.coerceIn(1, 8)
        val columns = minOf(canvasWidth, 72)
        val rows = minOf(canvasHeight, 72)
        val histogram = mutableMapOf<Int, Long>()
        for (row in 0 until rows) {
            val y = ((row + .5f) * canvasHeight / rows).toInt().coerceIn(0, canvasHeight - 1)
            for (column in 0 until columns) {
                val x = ((column + .5f) * canvasWidth / columns).toInt().coerceIn(0, canvasWidth - 1)
                val argb = compositedColorAt(x.toFloat(), y.toFloat(), transparentBackground = true, originalImageColors)
                val alpha = android.graphics.Color.alpha(argb)
                if (alpha < 20) continue
                val key = ((android.graphics.Color.red(argb) shr 4) shl 8) or
                    ((android.graphics.Color.green(argb) shr 4) shl 4) or
                    (android.graphics.Color.blue(argb) shr 4)
                histogram[key] = histogram.getOrDefault(key, 0L) + alpha
            }
        }
        return averagePalette(histogram, colorCount)
    }

    fun addRaster(): LayerId {
        val layer = newRaster("Paint ${layers.count { it is RasterLayerRuntime } + 1}")
        layers.add(indexAboveSelected(), layer)
        selectedId = layer.id
        selectedIds.clear()
        selectedIds += layer.id
        invalidate()
        return layer.id
    }

    fun addImage(uri: Uri): Result<LayerId> = runCatching {
        val source = OriginalImageSource(resolver, uri, invalidate)
        val fit = minOf(canvasWidth.toFloat() / source.width, canvasHeight.toFloat() / source.height)
        val layer = ImageLayerRuntime(
            id = newId(),
            name = resolver.displayName(uri) ?: "Imported image",
            source = source,
            transform = ImageTransform(canvasWidth / 2f, canvasHeight / 2f, fit.coerceAtMost(1f)),
        )
        layers.add(indexAboveSelected(), layer)
        selectedId = layer.id
        selectedIds.clear()
        selectedIds += layer.id
        invalidate()
        layer.id
    }

    fun duplicateSelected(): List<LayerId> {
        val originals = layers.filter { it.id in selectedIds }
        if (originals.isEmpty()) return emptyList()
        val insertionIndex = indexAboveGroupAt(originals.maxOf { layers.indexOf(it) })
        val duplicates = originals.map(::duplicateLayer)
        val copiedIds = originals.zip(duplicates).associate { (source, copy) -> source.id to copy.id }
        duplicates.forEach { copy ->
            copy.clipSourceId = copiedIds[copy.clipSourceId] ?: copy.clipSourceId
            copy.colorizeMask = copy.colorizeMask?.let { it.copy(lineArtId=copiedIds[it.lineArtId] ?: it.lineArtId,hintsId=copiedIds[it.hintsId] ?: it.hintsId) }
        }
        layers.addAll(insertionIndex, duplicates)
        val primaryIndex = originals.indexOfFirst { it.id == selectedId }.coerceAtLeast(0)
        selectedId = duplicates[primaryIndex].id
        selectedIds.clear()
        selectedIds += duplicates.map { it.id }
        invalidate()
        return duplicates.map { it.id }
    }

    fun duplicateSelection(selection: SelectionRegion): List<LayerId> {
        val originals = selectedRasters()
        val duplicates = originals.mapNotNull { original ->
            original.tiles.duplicate(selection).takeIf { it.allocatedTileCount > 0 }?.let { tiles ->
                RasterLayerRuntime(newId(), "${original.name} selection", original.visible, original.opacity, tiles).also { it.blendMode = original.blendMode }
            }
        }
        if (duplicates.isEmpty()) return emptyList()
        val insertionIndex = indexAboveGroupAt(originals.maxOf { layers.indexOf(it) })
        layers.addAll(insertionIndex, duplicates)
        selectedId = duplicates.last().id
        selectedIds.clear()
        selectedIds += duplicates.map { it.id }
        invalidate()
        return duplicates.map { it.id }
    }

    fun select(id: LayerId) {
        if (layers.any { it.id == id }) {
            selectedId = id
            selectedIds.clear()
            selectedIds += id
            invalidate()
        }
    }

    fun selectGroup(groupId: String) {
        val members = layers.filter { it.groupId == groupId }
        if (members.isEmpty()) return
        selectedIds.clear()
        selectedIds += members.map { it.id }
        if (selectedId !in selectedIds) selectedId = members.last().id
        invalidate()
    }

    fun toggleAdditionalSelection(id: LayerId) {
        if (layers.none { it.id == id }) return
        if (id in selectedIds) {
            if (selectedIds.size == 1) return
            selectedIds -= id
            if (selectedId == id) selectedId = selectedIds.first()
        } else {
            selectedIds += id
        }
        invalidate()
    }

    private var blendAdjustment: Pair<CanvasLayerRuntime, LayerBlendMode>? = null
    val isBlendAdjustmentInProgress: Boolean get() = blendAdjustment != null

    fun beginBlendAdjustment() {
        if (blendAdjustment?.first === selected()) return
        finishBlendAdjustment()
        blendAdjustment = selected() to selected().blendMode
    }

    fun finishBlendAdjustment() {
        val (layer, previous) = blendAdjustment ?: return
        blendAdjustment = null
        if (layer in layers) recordBlendChange(layer, previous, layer.blendMode)
    }

    private fun recordBlendChange(layer: CanvasLayerRuntime, previous: LayerBlendMode, mode: LayerBlendMode) {
        if (previous == mode) return
        val store = when (layer) {
            is RasterLayerRuntime -> layer.tiles
            is ImageLayerRuntime -> layer.mask
        }
        store.history.push(object : dev.tipstroke.core.drawing.UndoTransaction {
            override val estimatedBytes = 32L
            override fun undo() { layer.blendMode = previous; invalidate() }
            override fun redo() { layer.blendMode = mode; invalidate() }
        })
    }

    fun setBlendMode(mode: LayerBlendMode) {
        val layer = selected()
        // A queued scroll callback must not edit a newly selected layer before disposal.
        if (blendAdjustment != null && blendAdjustment?.first !== layer) return
        val previous = layer.blendMode
        if (previous == mode) return
        layer.blendMode = mode
        if (blendAdjustment?.first !== layer) recordBlendChange(layer, previous, mode)
        invalidate()
    }

    fun setOpacity(value: Float) {
        selected().opacity = value.coerceIn(0f, 1f)
        invalidate()
    }

    fun renameSelected(name: String, id: LayerId = selectedId) {
        val layer = layers.firstOrNull { it.id == id } ?: return
        val cleaned = name.trim().take(80)
        if (cleaned.isNotEmpty() && cleaned != layer.name) {
            layer.name = cleaned
            invalidate()
        }
    }

    fun toggleVisible(id: LayerId) {
        layers.firstOrNull { it.id == id }?.let { it.visible = !it.visible; invalidate() }
    }

    fun setImageScale(value: Float) {
        (selected() as? ImageLayerRuntime)?.let {
            if (value.isFinite() && value > 0f) it.transform = it.transform.copy(scale = value.coerceAtLeast(.0001f))
            invalidate()
        }
    }

    fun transformSelectedImage(deltaX: Float, deltaY: Float, scaleFactor: Float = 1f, rotationDeltaDegrees: Float = 0f) {
        selectedImage()?.let { image ->
            image.transform = image.transform.changedBy(deltaX, deltaY, scaleFactor, rotationDeltaDegrees)
            invalidate()
        }
    }

    fun translateSelectedImages(deltaX: Float, deltaY: Float) {
        val images = selectedImages()
        images.forEach { image ->
            image.transform = image.transform.changedBy(deltaX, deltaY)
        }
        if (images.isNotEmpty()) invalidate()
    }

    fun fitSelectedImage() {
        (selected() as? ImageLayerRuntime)?.let {
            val scale = minOf(canvasWidth.toFloat() / it.source.width, canvasHeight.toFloat() / it.source.height)
            it.transform = it.transform.copy(centerX = canvasWidth / 2f, centerY = canvasHeight / 2f, scale = scale)
            invalidate()
        }
    }

    fun originalSizeSelectedImage() {
        (selected() as? ImageLayerRuntime)?.let {
            it.transform = it.transform.copy(centerX = canvasWidth / 2f, centerY = canvasHeight / 2f, scale = 1f)
            invalidate()
        }
    }

    fun moveSelected(towardFront: Boolean) {
        val index = layers.indexOfFirst { it.id == selectedId }
        val destination = (index + if (towardFront) 1 else -1).coerceIn(0, layers.lastIndex)
        if (index != destination) reorder(selectedId, layers[destination].id, towardFront)
    }

    /** Reorders one layer in the flat painter stack. Leaving a group removes its membership. */
    fun reorder(sourceId: LayerId, targetId: LayerId, afterTarget: Boolean): Boolean {
        if (sourceId == targetId) return false
        val source = layers.firstOrNull { it.id == sourceId } ?: return false
        val target = layers.firstOrNull { it.id == targetId } ?: return false
        val oldIndex = layers.indexOf(source)
        val targetIndex = layers.indexOf(target)
        // An outside drop beside a group goes beyond the whole group, preserving contiguity.
        val sameGroup = source.groupId != null && source.groupId == target.groupId
        val anchor = if (target.groupId != null && !sameGroup) {
            val members = layers.indices.filter { layers[it].groupId == target.groupId }
            if (afterTarget) members.last() else members.first()
        } else targetIndex
        val insertion = (anchor + if (afterTarget) 1 else 0) - if (oldIndex < anchor + if (afterTarget) 1 else 0) 1 else 0
        if (insertion == oldIndex && (sameGroup || source.groupId == null)) return false
        layers.removeAt(oldIndex)
        layers.add(insertion, source)
        if (!sameGroup) source.groupId = null
        dissolveSingleMemberGroups()
        invalidate()
        return true
    }

    /** A thumbnail drop joins the target's group or creates a new two-layer group. */
    fun group(sourceId: LayerId, targetId: LayerId): Boolean {
        if (sourceId == targetId) return false
        val source = layers.firstOrNull { it.id == sourceId } ?: return false
        val target = layers.firstOrNull { it.id == targetId } ?: return false
        if (source.groupId != null && source.groupId == target.groupId) return false
        val groupId = target.groupId ?: UUID.randomUUID().toString()
        layers.remove(source)
        val targetIndex = layers.indexOf(target)
        val members = layers.indices.filter { layers[it].groupId == groupId }
        val insertion = if (members.isEmpty()) targetIndex + 1 else members.last() + 1
        layers.add(insertion, source)
        target.groupId = groupId
        source.groupId = groupId
        dissolveSingleMemberGroups()
        invalidate()
        return true
    }

    fun ungroup(groupId: String): Boolean {
        val members = layers.filter { it.groupId == groupId }
        if (members.isEmpty()) return false
        members.forEach { it.groupId = null }
        invalidate()
        return true
    }

    private fun dissolveSingleMemberGroups() {
        val counts = layers.mapNotNull { it.groupId }.groupingBy { it }.eachCount()
        layers.forEach { if (it.groupId != null && counts[it.groupId] == 1) it.groupId = null }
    }

    fun deleteSelected(): Boolean {
        if (layers.size == 1) return false
        val index = layers.indexOfFirst { it.id == selectedId }
        val removed = layers.removeAt(index)
        layers.forEach { if (it.clipSourceId == removed.id) it.clipSourceId = null }
        dissolveSingleMemberGroups()
        if (removed is ImageLayerRuntime) removed.source.close()
        selectedId = layers[index.coerceAtMost(layers.lastIndex)].id
        selectedIds.clear()
        selectedIds += selectedId
        invalidate()
        return true
    }

    fun snapshot(galleryRotationQuarterTurns: Int = 0, animation: AnimationRuntime? = null): DrawingSnapshot = DrawingSnapshot(
        canvasWidth, canvasHeight, selectedId,
        layers.map { layer ->
            when (layer) {
                is RasterLayerRuntime -> SavedRasterSnapshot(
                    layer.id, layer.name, layer.visible, layer.opacity,
                    if (animation == null || animation.isBackground(layer.id)) layer.tiles.snapshotTiles() else emptyMap(),
                    layer.tiles.snapshotColorUsage(), layer.groupId, layer.clipSourceId, layer.blendMode, layer.colorizeMask,
                )
                is ImageLayerRuntime -> SavedImageSnapshot(
                    layer.id, layer.name, layer.visible, layer.opacity, layer.source.uri,
                    layer.source.width, layer.source.height, layer.transform, layer.mask.snapshotTiles(), layer.groupId, layer.clipSourceId, layer.blendMode,
                )
            }
        }, galleryRotationQuarterTurns.mod(4), animation?.snapshot(), backgroundColor, backgroundOpacity,
    )

    fun replaceWith(loaded: LoadedProject) {
        setBackground(loaded.backgroundColor, loaded.backgroundOpacity)
        layers.filterIsInstance<ImageLayerRuntime>().forEach { it.source.close() }
        layers.clear()
        loaded.layers.forEach { layer ->
            layers += (when (layer) {
                is LoadedRaster -> RasterLayerRuntime(
                    layer.id, layer.name, layer.visible, layer.opacity,
                    TileStore(loaded.widthPx, loaded.heightPx).apply {
                        replaceTiles(layer.tiles)
                        replaceColorUsage(layer.colorUsage)
                    },
                )
                is LoadedImage -> ImageLayerRuntime(
                    layer.id, layer.name, layer.visible, layer.opacity,
                    OriginalImageSource(resolver, Uri.fromFile(layer.assetFile), invalidate), layer.transform,
                    mask = TileStore(layer.originalWidthPx, layer.originalHeightPx).apply { replaceTiles(layer.maskTiles) },
                )
            }).also { it.groupId = layer.groupId; it.clipSourceId = layer.clipSourceId; it.blendMode = layer.blendMode; it.colorizeMask = (layer as? LoadedRaster)?.colorizeMask }
        }
        layers.forEach { layer ->
            layer.clipSourceId?.let { if (!canClipTo(layer.id, it)) layer.clipSourceId = null }
        }
        selectedId = loaded.selectedId
        selectedIds.clear()
        selectedIds += selectedId
        invalidate()
    }

    fun colorAt(x: Float, y: Float, originalImageColors: Boolean = false): RgbaColor {
        val result = compositedColorAt(x, y, transparentBackground = false, originalImageColors)
        return RgbaColor(
            android.graphics.Color.red(result) / 255f,
            android.graphics.Color.green(result) / 255f,
            android.graphics.Color.blue(result) / 255f,
            android.graphics.Color.alpha(result) / 255f,
        )
    }

    private fun layerColorAt(layer: CanvasLayerRuntime, x: Float, y: Float): Int {
        if (!layer.activeAtFrame) return android.graphics.Color.TRANSPARENT
        val source = when (layer) {
                is RasterLayerRuntime -> layer.tiles.colorAt(x.roundToInt(), y.roundToInt())
                is ImageLayerRuntime -> {
                    val bitmap = layer.source.bitmapOrRequest() ?: return android.graphics.Color.TRANSPARENT
                    val crop = layer.transform.crop
                    if (crop != null) {
                        val local = layer.transform.copy(warp = null).sourcePoint(x, y, layer.source.width, layer.source.height)
                        if (local == null || !crop.contains(local)) return android.graphics.Color.TRANSPARENT
                    }
                    val point = layer.transform.sourcePoint(x,y,layer.source.width,layer.source.height)
                        ?: return android.graphics.Color.TRANSPARENT
                    val imageX = kotlin.math.floor(point.x * layer.source.width).toInt()
                    val imageY = kotlin.math.floor(point.y * layer.source.height).toInt()
                    if (imageX in 0 until layer.source.width && imageY in 0 until layer.source.height) {
                        val color = bitmap.getPixel(imageX * bitmap.width / layer.source.width, imageY * bitmap.height / layer.source.height)
                        val alpha = android.graphics.Color.alpha(color) * (255 - android.graphics.Color.alpha(layer.mask.colorAt(imageX, imageY))) / 255
                        (color and 0x00ffffff) or (alpha shl 24)
                    } else android.graphics.Color.TRANSPARENT
                }
            }
        val reference = layer.clipSourceId?.let { id -> layers.firstOrNull { it.id == id } }
        val alpha = android.graphics.Color.alpha(source)
        val clippedAlpha = reference?.let { alpha * android.graphics.Color.alpha(layerColorAt(it, x, y)) / 255 } ?: alpha
        return (source and 0x00ffffff) or (clippedAlpha shl 24)
    }

    private val blendSampler = ColorBlendSampler()

    private fun compositedColorAt(x: Float, y: Float, transparentBackground: Boolean, originalImageColors: Boolean = false): Int {
        var result = if (transparentBackground) android.graphics.Color.TRANSPARENT else
            (backgroundColor and 0x00ffffff) or ((backgroundOpacity * 255).roundToInt() shl 24)
        mediaColorAt?.invoke(x, y)?.let { result = sourceOver(it, result, 1f) }
        layers.forEach { layer ->
            if (!layer.visible || !layer.activeAtFrame ||
                (layer.opacity <= 0f && !(originalImageColors && layer is ImageLayerRuntime))) return@forEach
            if (layer is ImageLayerRuntime && layer.transform.coverageOnly) return@forEach
            val source = layerColorAt(layer, x, y)
            val opacity = if (originalImageColors && layer is ImageLayerRuntime) 1f else layer.opacity
            result = if (layer.blendMode == LayerBlendMode.NORMAL) sourceOver(source, result, opacity)
                else blendSampler.composite(source, result, opacity, layer.blendMode)
        }
        return result
    }

    private data class PalettePoint(val red: Float, val green: Float, val blue: Float, val weight: Long)

    private fun averagePalette(histogram: Map<Int, Long>, limit: Int): List<RgbaColor> {
        val points = histogram.map { (key, weight) ->
            PalettePoint(
                (((key shr 8) and 0xF) * 17) / 255f,
                (((key shr 4) and 0xF) * 17) / 255f,
                ((key and 0xF) * 17) / 255f,
                weight,
            )
        }
        if (points.isEmpty()) return emptyList()
        val clusterCount = minOf(limit, points.size)
        val centers = mutableListOf(points.maxBy { it.weight }.let { floatArrayOf(it.red, it.green, it.blue) })
        while (centers.size < clusterCount) {
            val next = points.maxBy { point ->
                val distance = centers.minOf { center -> colorDistance(point, center) }
                distance * kotlin.math.sqrt(point.weight.toDouble()).toFloat()
            }
            centers += floatArrayOf(next.red, next.green, next.blue)
        }

        val assignments = IntArray(points.size)
        repeat(7) {
            points.forEachIndexed { index, point ->
                assignments[index] = centers.indices.minBy { colorDistance(point, centers[it]) }
            }
            for (cluster in centers.indices) {
                var red = 0.0; var green = 0.0; var blue = 0.0; var weight = 0L
                points.forEachIndexed { index, point ->
                    if (assignments[index] == cluster) {
                        red += point.red * point.weight
                        green += point.green * point.weight
                        blue += point.blue * point.weight
                        weight += point.weight
                    }
                }
                if (weight > 0L) centers[cluster] = floatArrayOf(
                    (red / weight).toFloat(), (green / weight).toFloat(), (blue / weight).toFloat(),
                )
            }
        }
        points.forEachIndexed { index, point ->
            assignments[index] = centers.indices.minBy { colorDistance(point, centers[it]) }
        }
        val weights = LongArray(centers.size)
        points.forEachIndexed { index, point -> weights[assignments[index]] += point.weight }
        return centers.indices.sortedByDescending { weights[it] }.filter { weights[it] > 0L }.map { index ->
            val center = centers[index]
            RgbaColor(center[0].coerceIn(0f, 1f), center[1].coerceIn(0f, 1f), center[2].coerceIn(0f, 1f))
        }
    }

    private fun colorDistance(point: PalettePoint, center: FloatArray): Float {
        val red = point.red - center[0]
        val green = point.green - center[1]
        val blue = point.blue - center[2]
        return red * red * .3f + green * green * .59f + blue * blue * .11f
    }

    private fun indexAboveSelected() = indexAboveGroupAt(layers.indexOfFirst { it.id == selectedId })
    private fun indexAboveGroupAt(index: Int): Int {
        val groupId = layers.getOrNull(index)?.groupId ?: return (index + 1).coerceAtMost(layers.size)
        return layers.indexOfLast { it.groupId == groupId } + 1
    }
    private fun newRaster(name: String) = RasterLayerRuntime(newId(), name, tiles = TileStore(canvasWidth, canvasHeight))
    private fun newId() = LayerId(UUID.randomUUID().toString())

    private fun duplicateLayer(layer: CanvasLayerRuntime): CanvasLayerRuntime = (when (layer) {
        is RasterLayerRuntime -> RasterLayerRuntime(
            newId(), "${layer.name} copy", layer.visible, layer.opacity, layer.tiles.duplicate(),
        )
        is ImageLayerRuntime -> ImageLayerRuntime(
            newId(), "${layer.name} copy", layer.visible, layer.opacity,
            OriginalImageSource(resolver, layer.source.uri, invalidate), layer.transform,
            layer.mask.duplicate(),
        )
    }).also { it.clipSourceId = layer.clipSourceId; it.blendMode = layer.blendMode; it.colorizeMask = layer.colorizeMask }

    private fun renderPreview(layer: CanvasLayerRuntime, sizePx: Int): Bitmap {
        val preview = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        if (!layer.activeAtFrame) return preview
        val canvas = Canvas(preview)
        val contentBounds = when (layer) {
            is RasterLayerRuntime -> layer.tiles.contentBounds()
            is ImageLayerRuntime -> imageDocumentBounds(layer)
        } ?: return preview
        val contentWidth = contentBounds.width().coerceAtLeast(1f)
        val contentHeight = contentBounds.height().coerceAtLeast(1f)
        val scale = minOf(sizePx * .82f / contentWidth, sizePx * .82f / contentHeight)
        canvas.translate(sizePx / 2f - contentBounds.centerX() * scale, sizePx / 2f - contentBounds.centerY() * scale)
        canvas.scale(scale, scale)
        drawLayerContent(canvas, layer)
        return preview
    }

    fun canClipTo(layerId: LayerId, sourceId: LayerId): Boolean {
        val visited = mutableSetOf(layerId)
        var current: LayerId? = sourceId
        while (current != null) {
            if (!visited.add(current)) return false
            val source = layers.firstOrNull { it.id == current } ?: return false
            current = source.clipSourceId
        }
        return true
    }

    fun setClipSource(sourceId: LayerId?): Boolean {
        val layer = selected()
        if (sourceId != null && !canClipTo(layer.id, sourceId)) return false
        if (layer.clipSourceId == sourceId) return false
        val previous = layer.clipSourceId
        layer.clipSourceId = sourceId
        selectedStore()?.history?.push(object : dev.tipstroke.core.drawing.UndoTransaction {
            override val estimatedBytes = 64L
            private fun apply(id: LayerId?) {
                layer.clipSourceId = id?.takeIf { canClipTo(layer.id, it) }
                invalidate()
            }
            override fun undo() = apply(previous)
            override fun redo() = apply(sourceId)
        })
        invalidate()
        return true
    }

    fun withClip(canvas: Canvas, layer: CanvasLayerRuntime, blend: Boolean = false, content: () -> Unit) {
        val source = layer.clipSourceId?.let { id -> layers.firstOrNull { it.id == id } }
        drawWithLayerClip(canvas, source?.let { { drawLayerContent(canvas, it) } }, if (blend) layer.blendMode else LayerBlendMode.NORMAL, content)
    }

    /** Raw painted coverage ignores layer visibility/opacity but follows nested clipping. */
    private fun drawLayerContent(canvas: Canvas, layer: CanvasLayerRuntime, composite: Boolean = false) {
        if (!layer.activeAtFrame) return
        withClip(canvas, layer, blend = composite) {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            if (composite) paint.alpha = (layer.opacity * 255).roundToInt()
            when (layer) {
                is RasterLayerRuntime -> layer.tiles.draw(canvas, paint)
                is ImageLayerRuntime -> layer.source.bitmapOrRequest()?.let { source ->
                    canvas.drawPhoto(source, layer.source.width, layer.source.height, layer.transform, paint, layer.mask.photoMaskTiles(), coverage = !composite)
                }
            }
        }
    }

    private fun imageDocumentBounds(layer: ImageLayerRuntime): RectF {
        return layer.transform.photoBounds(layer.source.width, layer.source.height)
    }

    fun imagePointFromDocument(image: ImageLayerRuntime, point: android.graphics.PointF): android.graphics.PointF {
        val p = image.transform.sourcePoint(point.x, point.y, image.source.width, image.source.height)
        val local = p ?: image.transform.copy(warp = null).sourcePoint(point.x, point.y, image.source.width, image.source.height)!!
        return android.graphics.PointF(local.x * image.source.width, local.y * image.source.height)
    }

    private fun sourceOver(source: Int, destination: Int, layerOpacity: Float): Int {
        val sourceAlpha = android.graphics.Color.alpha(source) / 255f * layerOpacity
        if (sourceAlpha <= 0f) return destination
        val destinationAlpha = android.graphics.Color.alpha(destination) / 255f
        val outAlpha = sourceAlpha + destinationAlpha * (1f - sourceAlpha)
        fun channel(sourceChannel: Int, destinationChannel: Int): Int =
            ((sourceChannel * sourceAlpha + destinationChannel * destinationAlpha * (1f - sourceAlpha)) / outAlpha).roundToInt().coerceIn(0, 255)
        return android.graphics.Color.argb(
            (outAlpha * 255).roundToInt(),
            channel(android.graphics.Color.red(source), android.graphics.Color.red(destination)),
            channel(android.graphics.Color.green(source), android.graphics.Color.green(destination)),
            channel(android.graphics.Color.blue(source), android.graphics.Color.blue(destination)),
        )
    }
}

/** Keeps the original URI as authority and treats decoded bitmaps as disposable render caches. */
internal class OriginalImageSource(
    private val resolver: ContentResolver,
    val uri: Uri,
    private val invalidate: () -> Unit,
) {
    val width: Int
    val height: Int
    @Volatile private var bitmap: Bitmap? = null
    @Volatile private var loading = false
    @Volatile private var closed = false

    init {
        val dimensions = probeDimensions(resolver, uri)
        width = dimensions.first
        height = dimensions.second
    }

    fun bitmapOrRequest(): Bitmap? {
        bitmap?.let { return it }
        if (!loading) {
            loading = true
            decodeExecutor.execute {
                val decoded = runCatching {
                    decodeBitmap()
                }.getOrNull()
                mainHandler.post {
                    if (closed) decoded?.recycle() else bitmap = decoded
                    loading = false
                    if (!closed) invalidate()
                }
            }
        }
        return null
    }

    // Called only by the recording worker; independent of the disposable UI decode cache.
    fun recordingPng(): ByteArray {
        val stream = if (uri.scheme == ContentResolver.SCHEME_FILE) File(requireNotNull(uri.path)).inputStream()
            else requireNotNull(resolver.openInputStream(uri))
        val encoded = java.io.ByteArrayOutputStream()
        stream.use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(encoded.size().toLong() + count <= ProcessRecording.MAX_BYTES) { "Image exceeds recording storage budget" }
                encoded.write(buffer, 0, count)
            }
        }
        val decoded = ImageDecoder.decodeBitmap(ImageDecoder.createSource(java.nio.ByteBuffer.wrap(encoded.toByteArray()))) { decoder, _, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        return try {
            val output = object : java.io.ByteArrayOutputStream() {
                override fun write(bytes: ByteArray, offset: Int, length: Int) {
                    require(size().toLong() + length <= ProcessRecording.MAX_BYTES) { "Image exceeds recording storage budget" }
                    super.write(bytes, offset, length)
                }
                override fun write(value: Int) {
                    require(size().toLong() < ProcessRecording.MAX_BYTES) { "Image exceeds recording storage budget" }
                    super.write(value)
                }
            }
            check(decoded.compress(Bitmap.CompressFormat.PNG, 100, output))
            output.toByteArray()
        } finally { decoded.recycle() }
    }

    fun cachedBitmapBytes(): Long = bitmap?.allocationByteCount?.toLong() ?: 0L

    // An effect worker may still hold the immutable decoded source after the layer closes.
    fun close() { closed = true; bitmap = null }

    fun readForEffect(): Bitmap = bitmap ?: decodeBitmap()
    private fun decodeBitmap(): Bitmap = ImageDecoder.decodeBitmap(decoderSource(resolver, uri)) { decoder, _, _ ->
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
    }

    companion object {
        private val decodeExecutor = Executors.newSingleThreadExecutor { task -> Thread(task, "TipStroke-image-decode").apply { isDaemon = true } }
        private val mainHandler = Handler(Looper.getMainLooper())

        private fun probeDimensions(resolver: ContentResolver, uri: Uri): Pair<Int, Int> {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            val stream = if (uri.scheme == ContentResolver.SCHEME_FILE) {
                File(requireNotNull(uri.path)).inputStream()
            } else resolver.openInputStream(uri)
            requireNotNull(stream) { "The selected file cannot be opened" }.use {
                BitmapFactory.decodeStream(it, null, options)
            }
            require(options.outWidth > 0 && options.outHeight > 0) { "The selected file is not a supported image" }
            return options.outWidth to options.outHeight
        }

        private fun decoderSource(resolver: ContentResolver, uri: Uri): ImageDecoder.Source =
            if (uri.scheme == ContentResolver.SCHEME_FILE) {
                File(requireNotNull(uri.path)).inputStream().channel.use { channel ->
                    ImageDecoder.createSource(channel.map(java.nio.channels.FileChannel.MapMode.READ_ONLY, 0, channel.size()))
                }
            } else ImageDecoder.createSource(resolver, uri)
    }
}

private fun ContentResolver.displayName(uri: Uri): String? = runCatching {
    query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        if (cursor.moveToFirst()) cursor.getString(0) else null
    }
}.getOrNull()
