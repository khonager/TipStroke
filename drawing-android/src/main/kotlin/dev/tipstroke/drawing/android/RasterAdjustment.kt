package dev.tipstroke.drawing.android

import android.graphics.*
import dev.tipstroke.core.effects.*
import dev.tipstroke.core.geometry.Point
import dev.tipstroke.core.geometry.SelectionRegion
import dev.tipstroke.core.geometry.TileCoordinate
import dev.tipstroke.core.geometry.TileGrid

internal class RasterAdjustmentPreview(val layer: RasterLayerRuntime, val revision: Long,
    val output: TileStore, val dirty: Set<TileCoordinate>,
    val hiddenLayers: Set<dev.tipstroke.core.model.LayerId> = emptySet(),
    val valid: () -> Boolean = { true }, val committed: () -> Unit = {}) {
    fun draw(canvas: Canvas, paint: Paint) { layer.tiles.drawExcept(canvas,paint,dirty); output.draw(canvas,paint) }
    fun discard() = output.discard()
}

internal object RasterAdjustment {
    fun render(source: TileStore, coordinates: Set<TileCoordinate>, settings: RasterEffectSettings,
        selection: SelectionRegion?, cancelled: () -> Boolean): Pair<TileStore,Set<TileCoordinate>> {
        val halo=settings.radius+2
        val selectionTiles = selection?.let { TileGrid.intersecting(it.bounds, source.canvasWidth, source.canvasHeight) }
        val dirty=coordinates.flatMapTo(mutableSetOf()) { c ->
            TileGrid.intersecting(dev.tipstroke.core.geometry.Rect(c.x*256f,c.y*256f,(c.x+1)*256f,(c.y+1)*256f).expanded(halo.toFloat()),
                source.canvasWidth,source.canvasHeight)
        }.filterTo(mutableSetOf()) { c -> selectionTiles == null || c in selectionTiles }
        val output=TileStore(source.canvasWidth,source.canvasHeight)
        try {
            dirty.forEach { c ->
                check(!cancelled()) { "Cancelled" }
                val width=256+halo*2; val left=c.x*256-halo; val top=c.y*256-halo
                val pixels=source.readPatch(left,top,width,width)
                val filtered=RasterEffects.apply(pixels,width,width,settings,left,top,source.canvasWidth,source.canvasHeight,cancelled)
                val tilePixels=IntArray(256*256) { i ->
                    val x=c.x*256+i%256; val y=c.y*256+i/256; val p=(i/256+halo)*width+i%256+halo
                    if(x>=source.canvasWidth || y>=source.canvasHeight) 0
                    else if(selection!=null && !selection.contains(Point(x+.5f,y+.5f))) pixels[p] else filtered[p]
                }
                if(tilePixels.any { it ushr 24 != 0 }) {
                    val bitmap=Bitmap.createBitmap(tilePixels,256,256,Bitmap.Config.ARGB_8888)
                    output.putPreparedTile(c,bitmap)
                }
            }
            return output to dirty
        } catch(error: Throwable) { output.discard(); throw error }
    }
}

/** A bounded source for slider feedback. Full-resolution work starts only on Apply. */
internal class EffectSource(val layer: CanvasLayerRuntime, val width: Int, val height: Int,
    val selection: SelectionRegion?) {
    private val store = when (layer) {
        is RasterLayerRuntime -> layer.tiles
        is ImageLayerRuntime -> layer.mask
    }
    private val revision = store.revision
    private val transform = (layer as? ImageLayerRuntime)?.transform
    init {
        require(layer.visible && layer.activeAtFrame && transform?.coverageOnly != true && store.isResident) { "Select a visible, loaded layer on this frame." }
    }
    // Take tile ownership on the surface thread. Capture and filter the pixels on the worker.
    private val frozen = store.duplicate()
    private val photo by lazy { (layer as? ImageLayerRuntime)?.source?.readForEffect() }
    private val scale = minOf(1f, 448f / maxOf(width, height))
    private val w = kotlin.math.ceil(width * scale).toInt()
    private val h = kotlin.math.ceil(height * scale).toInt()
    private val pixels by lazy {
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(bitmap)
            canvas.scale(w.toFloat() / width, h.toFloat() / height)
            drawSource(canvas)
            IntArray(w * h).also { bitmap.getPixels(it, 0, w, 0, 0, w, h) }
        } finally { bitmap.recycle() }
    }
    fun release() = frozen.discard()
    fun valid(current: CanvasLayerRuntime) = current === layer && store.revision == revision &&
        layer.visible && layer.activeAtFrame && when (layer) {
            is RasterLayerRuntime -> layer.tiles === store
            is ImageLayerRuntime -> layer.transform == transform
        }
    private fun drawSource(canvas: Canvas) {
        val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        when (layer) {
            is RasterLayerRuntime -> frozen.draw(canvas, paint)
            is ImageLayerRuntime -> canvas.drawPhoto(requireNotNull(photo), layer.source.width, layer.source.height,
                requireNotNull(transform), paint, frozen.photoMaskTiles())
        }
    }
    fun preview(settings: RasterEffectSettings, cancelled: () -> Boolean): Bitmap {
        val scaled = settings.copy(radius = (settings.radius * scale + .5f).toInt().coerceAtLeast(1))
        val result = RasterEffects.apply(pixels, w, h, scaled, cancelled = cancelled)
        if (selection != null) for (y in 0 until h) for (x in 0 until w) {
            if (!selection.contains(Point((x + .5f) * width / w, (y + .5f) * height / h))) result[y*w+x] = pixels[y*w+x]
        }
        return Bitmap.createBitmap(result, w, h, Bitmap.Config.ARGB_8888)
    }
    fun render(settings: RasterEffectSettings, cancelled: () -> Boolean): Pair<TileStore, Set<TileCoordinate>> {
        val raster = layer as? RasterLayerRuntime
        val input = if (raster != null) frozen else TileStore(width, height)
        try {
            val coordinates = if (raster != null) frozen.residentCoordinates() else {
                val image = layer as ImageLayerRuntime
                val bounds = requireNotNull(transform).photoBounds(image.source.width, image.source.height)
                val keys = TileGrid.intersecting(dev.tipstroke.core.geometry.Rect(bounds.left, bounds.top, bounds.right, bounds.bottom), width, height)
                require(keys.size.toLong() * 256 * 256 * 8 <= TileStore.defaultHistoryBudget(width, height)) {
                    "The filtered image exceeds this device's editing memory budget."
                }
                for (key in keys) {
                    check(!cancelled()) { "Cancelled" }
                    val tile = Bitmap.createBitmap(256, 256, Bitmap.Config.ARGB_8888)
                    Canvas(tile).apply { translate(-key.x * 256f, -key.y * 256f); drawSource(this) }
                    input.putPreparedTile(key, tile)
                }
                keys.toSet()
            }
            val result = RasterAdjustment.render(input, coordinates, settings, selection, cancelled)
            if (raster == null) for ((key, tile) in input.residentTiles()) {
                if (key !in result.second) result.first.putPreparedTile(key, tile.copy(Bitmap.Config.ARGB_8888, true))
            }
            return result
        } finally { if (raster == null) input.discard() }
    }
}
