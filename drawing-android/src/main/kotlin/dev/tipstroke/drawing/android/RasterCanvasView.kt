package dev.tipstroke.drawing.android

import android.content.Context
import android.graphics.*
import android.view.View
import dev.tipstroke.core.drawing.CompletedStroke
import dev.tipstroke.core.geometry.CanvasTransform
import dev.tipstroke.core.geometry.TileCoordinate
import dev.tipstroke.core.geometry.TileGrid
import dev.tipstroke.core.geometry.transformed
import dev.tipstroke.core.geometry.Point
import dev.tipstroke.core.geometry.SelectionRegion
import dev.tipstroke.core.model.BlendBehavior
import dev.tipstroke.core.model.LayerId
import kotlin.math.ceil
import kotlin.math.floor

internal data class StylusHoverPreview(
    val position: Point,
    val width: Float,
    val height: Float,
    val rotationRadians: Float,
)

internal class RasterCanvasView(context: Context, var layerStack: LayerStack) : View(context) {
    var animation: AnimationRuntime? = null
        set(value) { field = value; invalidate() }
    var hardwareVideo = false
    var animationPlaying: Boolean = false
        set(value) { field = value; invalidate() }
    val transformMatrix = Matrix()
    private val bitmapPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val layerOpacityPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val canvasPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }
    private val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.argb(80, 255, 255, 255); style = Paint.Style.STROKE; strokeWidth = 2f }
    private val transformBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(237, 106, 90); style = Paint.Style.STROKE }
    private val transformHandlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.FILL }
    private val previewOutlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val selectionPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.rgb(237, 106, 90); style = Paint.Style.STROKE
        pathEffect = DashPathEffect(floatArrayOf(12f, 8f), 0f)
    }
    var selectionRegion: SelectionRegion? = null
        set(value) { field = value; invalidate() }
    var previousSelectionOutline: SelectionRegion? = null
        set(value) { field = value; invalidate() }
    var selectionDraftVertices = false
    var selectionDraftPoints: List<Point> = emptyList()
        set(value) { field = value; invalidate() }
    var movingLayerIds: Set<LayerId> = emptySet()
    var movingSelectionPath: Path? = null
    var selectionMeshTransform: dev.tipstroke.core.geometry.SelectionTransform? = null
    val selectionSources = mutableMapOf<LayerId, TileStore>()
    var transformMeshDivisions = 4
    var transformHandles = false
    var selectionPreviewMatrix: Matrix? = null
        set(value) { field = value; invalidate() }
    var selectionPreviewFiltered = true
    var selectionPreviewOffset = Point(0f, 0f)
        set(value) { field = value; invalidate() }
    var photoBrushArea: Pair<dev.tipstroke.core.geometry.Point, Float>? = null
    var showImageTransformBounds = false
        set(value) { field = value; invalidate() }
    private val airbrushPreview = AirbrushPreview()
    internal var effectPreview: Pair<CanvasLayerRuntime, Bitmap>? = null
    internal var adjustmentPreview: RasterAdjustmentPreview? = null
    internal var shadowPreview: ShadowPullPreview? = null
    var perspective: dev.tipstroke.core.geometry.PerspectiveRuler? = null
    var mirrorCenter: dev.tipstroke.core.geometry.Point? = null
    var mirrorEnabled = false
    var previewStroke: CompletedStroke? = null
        set(value) {
            field = value
            if (value == null) airbrushPreview.close()
            postInvalidateOnAnimation()
        }
    private var pencilPreviewStore: TileStore? = null
    private var pencilPreviewLayerId: LayerId? = null
    var adjustmentPreviewStroke: CompletedStroke? = null
        set(value) { field = value; postInvalidateOnAnimation() }
    var stylusHoverPreview: StylusHoverPreview? = null
        set(value) { field = value; postInvalidateOnAnimation() }
    var transform = CanvasTransform(0f, 0f, 1f, 0f); private set
    var pixelToolActive = false
        set(value) { if (field != value) { field = value; invalidate() } }
    private val pixelArtCanvas get() =
        pixelToolActive || (layerStack.canvasWidth <= 128 && layerStack.canvasHeight <= 128) || transform.scale >= dev.tipstroke.core.drawing.PixelTool.SHORTCUT_ZOOM
    var transformChangedListener: ((CanvasTransform) -> Unit)? = null

    internal data class FillFeedback(val x: Float, val y: Float, val color: Int, val startedAt: Long)
    internal var fillFeedback: FillFeedback? = null
        private set
    private val fillFeedbackPaint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var fillPreparationPreview: Bitmap? = null
    private var fillPreparationCellSize = 1
    private val fillPreparationBounds = RectF()

    fun showFillFeedback(x: Float, y: Float, color: Int) {
        clearFillFeedback()
        fillFeedback = FillFeedback(x, y, color, android.os.SystemClock.uptimeMillis())
        fillFeedbackPaint.colorFilter = PorterDuffColorFilter(color or 0xff000000.toInt(), PorterDuff.Mode.SRC_IN)
        invalidateFillFeedback()
    }

    fun updateFillPreparation(preview: Bitmap, cellSize: Int) {
        if (fillFeedback == null) { preview.recycle(); return }
        fillPreparationPreview?.recycle()
        fillPreparationPreview = preview
        fillPreparationCellSize = cellSize
        invalidate()
    }

    fun clearFillFeedback() {
        if (fillPreparationPreview != null) invalidate() else invalidateFillFeedback()
        fillPreparationPreview?.recycle()
        fillPreparationPreview = null
        fillFeedback = null
    }

    fun invalidateFillFeedback() {
        val feedback = fillFeedback ?: return
        if (fillPreparationPreview != null) return // Worker snapshots drive updates once progress arrives.
        val point = floatArrayOf(feedback.x, feedback.y)
        transformMatrix.mapPoints(point)
        val radius = 32f * resources.displayMetrics.density
        postInvalidateOnAnimation((point[0] - radius).toInt(), (point[1] - radius).toInt(),
            (point[0] + radius).toInt() + 1, (point[1] + radius).toInt() + 1)
    }

    private fun drawFillFeedback(canvas: Canvas) {
        val feedback = fillFeedback ?: return
        val paint = fillFeedbackPaint
        paint.style = Paint.Style.FILL
        paint.isFilterBitmap = true
        val preview = fillPreparationPreview
        if (preview != null) {
            // A translucent skeleton of the reachable region, not permanent paint.
            paint.alpha = 72
            fillPreparationBounds.set(0f, 0f, (preview.width * fillPreparationCellSize).toFloat(),
                (preview.height * fillPreparationCellSize).toFloat())
            canvas.drawBitmap(preview, null, fillPreparationBounds, paint)
        } else {
            // Immediate outward response before the worker returns its first bounded batch.
            val units = resources.displayMetrics.density / transform.scale
            val elapsed = (android.os.SystemClock.uptimeMillis() - feedback.startedAt).coerceAtLeast(0L)
            val progress = (elapsed / 120f).coerceAtMost(1f)
            paint.color = feedback.color
            paint.alpha = 60
            canvas.drawCircle(feedback.x, feedback.y, (3f + 9f * progress) * units, paint)
        }
    }

    fun setPencilPreview(store: TileStore?, layerId: LayerId?) {
        pencilPreviewStore = store
        pencilPreviewLayerId = layerId
        postInvalidateOnAnimation()
    }

    fun updateTransform(panX: Float, panY: Float, scale: Float, rotation: Float) {
        transform = CanvasTransform(panX, panY, scale, rotation)
        rebuildMatrix(); invalidate(); transformChangedListener?.invoke(transform)
    }

    fun updateTransformAround(
        documentX: Float,
        documentY: Float,
        screenX: Float,
        screenY: Float,
        scale: Float,
        rotation: Float,
    ) {
        val anchor = floatArrayOf(documentX, documentY)
        Matrix().apply {
            postTranslate(-layerStack.canvasWidth / 2f, -layerStack.canvasHeight / 2f)
            postScale(scale, scale)
            postRotate(rotation)
            mapPoints(anchor)
        }
        updateTransform(screenX - anchor[0], screenY - anchor[1], scale, rotation)
    }

    private var fitAnimator: android.animation.ValueAnimator? = null
    fun stopFitting() { fitAnimator?.cancel(); fitAnimator = null }

    fun fitCanvas(rotationDegrees: Float = 0f, animated: Boolean = false) {
        stopFitting()
        if (width == 0 || height == 0) return
        val radians = Math.toRadians(rotationDegrees.toDouble())
        val rotatedWidth = kotlin.math.abs(kotlin.math.cos(radians)) * layerStack.canvasWidth +
            kotlin.math.abs(kotlin.math.sin(radians)) * layerStack.canvasHeight
        val rotatedHeight = kotlin.math.abs(kotlin.math.sin(radians)) * layerStack.canvasWidth +
            kotlin.math.abs(kotlin.math.cos(radians)) * layerStack.canvasHeight
        val scale = minOf(width * .76f / rotatedWidth.toFloat(), height * .83f / rotatedHeight.toFloat())
        val cx = width / 2f
        val cy = height / 2f
        if (!animated || !android.animation.ValueAnimator.areAnimatorsEnabled()) {
            updateTransform(cx, cy, scale, rotationDegrees)
            return
        }
        val start = transform
        val anchor = screenToDocument(cx, cy)
        val turn = ((rotationDegrees - start.rotationDegrees) % 360f + 540f) % 360f - 180f
        fitAnimator = android.animation.ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 220
            interpolator = android.view.animation.DecelerateInterpolator(1.6f)
            addUpdateListener {
                val t = it.animatedValue as Float
                val zoom = start.scale * kotlin.math.exp(kotlin.math.ln(scale / start.scale) * t)
                updateTransformAround(anchor.x + (layerStack.canvasWidth / 2f - anchor.x) * t,
                    anchor.y + (layerStack.canvasHeight / 2f - anchor.y) * t, cx, cy, zoom, start.rotationDegrees + turn * t)
            }
            start()
        }
    }

    private fun rebuildMatrix() {
        transformMatrix.reset()
        transformMatrix.postTranslate(-layerStack.canvasWidth / 2f, -layerStack.canvasHeight / 2f)
        transformMatrix.postScale(transform.scale, transform.scale)
        transformMatrix.postRotate(transform.rotationDegrees)
        transformMatrix.postTranslate(transform.panX, transform.panY)
    }

    fun screenToDocument(x: Float, y: Float): android.graphics.PointF {
        val inverse = viewToDocumentMatrix()
        val points = floatArrayOf(x, y); inverse.mapPoints(points)
        return android.graphics.PointF(points[0], points[1])
    }

    fun viewToDocumentMatrix() = Matrix().also { transformMatrix.invert(it) }

    fun invalidateTiles(tiles: Set<TileCoordinate>) {
        if (tiles.isEmpty()) return
        val documentBounds = RectF(
            (tiles.minOf { it.x } * TileGrid.DEFAULT_TILE_SIZE).toFloat(),
            (tiles.minOf { it.y } * TileGrid.DEFAULT_TILE_SIZE).toFloat(),
            ((tiles.maxOf { it.x } + 1) * TileGrid.DEFAULT_TILE_SIZE).toFloat(),
            ((tiles.maxOf { it.y } + 1) * TileGrid.DEFAULT_TILE_SIZE).toFloat(),
        )
        transformMatrix.mapRect(documentBounds)
        postInvalidateOnAnimation(
            floor(documentBounds.left).toInt() - 2,
            floor(documentBounds.top).toInt() - 2,
            ceil(documentBounds.right).toInt() + 2,
            ceil(documentBounds.bottom).toInt() + 2,
        )
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        if (w > 0 && h > 0 && (w != oldw || h != oldh)) fitCanvas(transform.rotationDegrees)
    }

    override fun onDetachedFromWindow() {
        stopFitting()
        airbrushPreview.close()
        super.onDetachedFromWindow()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        bitmapPaint.isFilterBitmap = !pixelArtCanvas
        canvas.save(); canvas.concat(transformMatrix)
        canvasPaint.color = layerStack.backgroundColor
        canvasPaint.alpha = (layerStack.backgroundOpacity * 255).toInt()
        val backgroundSave = canvas.save()
        if (hardwareVideo) animation?.media?.let { canvas.clipOutRect(0f, 0f, it.width.toFloat(), it.height.toFloat()) }
        canvas.drawRect(0f, 0f, layerStack.canvasWidth.toFloat(), layerStack.canvasHeight.toFloat(), canvasPaint)
        canvas.restoreToCount(backgroundSave)
        canvas.clipRect(0f, 0f, layerStack.canvasWidth.toFloat(), layerStack.canvasHeight.toFloat())
        animation?.let { active -> active.media?.let { media -> active.mediaPreview?.takeIf { (animationPlaying || it.timeUs == active.mediaPositionUs) }?.bitmap?.let { frame ->
            bitmapPaint.alpha = 255
            canvas.drawBitmap(frame, null, RectF(0f, 0f, media.width * media.canvasScale, media.height * media.canvasScale), bitmapPaint)
        } } }
        layerStack.layers.forEach { layer ->
            drawOnionForLayer(canvas, layer)
            if (layer.id in adjustmentPreview?.hiddenLayers.orEmpty()) return@forEach
            if ((!layer.visible && adjustmentPreview?.layer?.id != layer.id) || !layer.activeAtFrame || layer.opacity <= 0f) return@forEach
            layerStack.withClip(canvas, layer, blend = true) {
                val proxy = effectPreview
                if (proxy?.first === layer && proxy != null) {
                    bitmapPaint.alpha = (layer.opacity * 255).toInt()
                    canvas.drawBitmap(proxy.second, null, RectF(0f, 0f, layerStack.canvasWidth.toFloat(), layerStack.canvasHeight.toFloat()), bitmapPaint)
                    return@withClip
                }
                when (layer) {
                    is RasterLayerRuntime -> {
                        val preview = pencilPreviewStore?.takeIf { layer.id == pencilPreviewLayerId }
                        val strokePreview = previewStroke?.takeIf { layer.id == layerStack.selectedId }
                        val movingPath = movingSelectionPath.takeIf { layer.id in movingLayerIds }
                        val shadow = shadowPreview?.takeIf { it.layer.id == layer.id }
                        val adjustment=adjustmentPreview?.takeIf { it.layer.id==layer.id }
                        if(adjustment!=null) {
                            layerOpacityPaint.alpha=(layer.opacity*255).toInt().coerceIn(0,255)
                            val saved=canvas.saveLayer(null,layerOpacityPaint)
                            bitmapPaint.alpha=255; adjustment.draw(canvas,bitmapPaint)
                            canvas.restoreToCount(saved)
                        } else if (shadow != null) {
                            layerOpacityPaint.alpha = (layer.opacity * 255).toInt().coerceIn(0,255)
                            val saved = canvas.saveLayer(null, layerOpacityPaint)
                            shadow.draw(canvas)
                            bitmapPaint.alpha = 255
                            layer.tiles.draw(canvas, bitmapPaint)
                            canvas.restoreToCount(saved)
                        } else if (movingPath != null) {
                            drawMovingRaster(canvas, layer, movingPath)
                        } else if (preview == null && strokePreview == null) {
                            bitmapPaint.alpha = (layer.opacity * 255).toInt().coerceIn(0, 255)
                            layer.tiles.draw(canvas, bitmapPaint)
                        } else if (layer.opacity >= .999f && strokePreview?.style?.blend != BlendBehavior.ERASE) {
                            bitmapPaint.alpha = 255
                            layer.tiles.draw(canvas, bitmapPaint)
                            preview?.draw(canvas, bitmapPaint)
                            strokePreview?.let { drawStrokePreview(canvas, it) }
                        } else {
                            layerOpacityPaint.alpha = (layer.opacity * 255).toInt().coerceIn(0, 255)
                            val visible = canvas.clipBounds
                            val group = canvas.saveLayer(
                                visible.left.toFloat(), visible.top.toFloat(),
                                visible.right.toFloat(), visible.bottom.toFloat(),
                                layerOpacityPaint,
                            )
                            bitmapPaint.alpha = 255
                            layer.tiles.draw(canvas, bitmapPaint)
                            preview?.draw(canvas, bitmapPaint)
                            strokePreview?.let { drawStrokePreview(canvas, it) }
                            canvas.restoreToCount(group)
                        }
                    }
                    is ImageLayerRuntime -> layer.source.bitmapOrRequest()?.let { bitmap ->
                        bitmapPaint.alpha = (layer.opacity * 255).toInt().coerceIn(0, 255)
                        val offset = selectionPreviewOffset
                        val imageTransform = if (layer.id in movingLayerIds) layer.transform.copy(
                            centerX = layer.transform.centerX + offset.x, centerY = layer.transform.centerY + offset.y,
                        ) else layer.transform
                        drawImageLayer(canvas, layer, bitmap, imageTransform)
                    }
                }
            }
        }
        perspective?.let { ruler ->
            val guide = Paint(Paint.ANTI_ALIAS_FLAG).apply { color=Color.argb(85,70,145,245); strokeWidth=1f/transform.scale }
            val extent = kotlin.math.hypot(layerStack.canvasWidth.toFloat(),layerStack.canvasHeight.toFloat())*4f
            val points = if (ruler.mode == dev.tipstroke.core.geometry.PerspectiveMode.TWO_POINT) listOf(ruler.first,ruler.second) else listOf(ruler.first)
            points.forEach { vp ->
                for (i in 0 until 16) {
                    val a=i*kotlin.math.PI.toFloat()/8
                    canvas.drawLine(vp.x,vp.y,vp.x+kotlin.math.cos(a)*extent,vp.y+kotlin.math.sin(a)*extent,guide)
                }
                guide.style=Paint.Style.STROKE
                canvas.drawCircle(vp.x,vp.y,6f/transform.scale,guide)
            }
        }
        if (mirrorEnabled) {
            val center = mirrorCenter ?: dev.tipstroke.core.geometry.Point(layerStack.canvasWidth / 2f, layerStack.canvasHeight / 2f)
            val guide = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.GRAY; strokeWidth = 1.5f / transform.scale }
            val r = 8f / transform.scale
            canvas.drawLine(center.x-r, center.y, center.x+r, center.y, guide)
            canvas.drawLine(center.x, center.y-r, center.x, center.y+r, guide)
        }
        drawFillFeedback(canvas)
        stylusHoverPreview?.let { preview -> drawStylusHoverPreview(canvas, preview) }
        if (showImageTransformBounds) {
            drawSelectedImageBounds(canvas)
            photoBrushArea?.let { (center,radius) -> canvas.drawCircle(center.x,center.y,radius,transformBorderPaint) }
        }
        drawSelection(canvas)
        if (transformHandles) selectionMeshTransform?.let { edit -> edit.sourceBounds?.let { bounds ->
            drawTransformGrid(canvas) { u, v -> edit.map(Point(bounds.left+(bounds.right-bounds.left)*u, bounds.top+(bounds.bottom-bounds.top)*v)) }
        } }
        bitmapPaint.alpha = 255
        canvas.drawRect(0f, 0f, layerStack.canvasWidth.toFloat(), layerStack.canvasHeight.toFloat(), borderPaint)
        canvas.restore()
        adjustmentPreviewStroke?.let { stroke ->
            canvas.save()
            canvas.concat(transformMatrix)
            StrokeCanvasPainter.draw(canvas, stroke)
            val sample = stroke.samples.first()
            val radius = stroke.style.sizePx / 2f
            val inverseZoom = 1f / transform.scale.coerceAtLeast(.08f)
            previewOutlinePaint.color = Color.argb(150, 0, 0, 0)
            previewOutlinePaint.strokeWidth = 3f * inverseZoom
            canvas.drawCircle(sample.position.x, sample.position.y, radius, previewOutlinePaint)
            previewOutlinePaint.color = Color.argb(210, 255, 255, 255)
            previewOutlinePaint.strokeWidth = 1.25f * inverseZoom
            canvas.drawCircle(sample.position.x, sample.position.y, radius, previewOutlinePaint)
            canvas.restore()
        }
    }

    private fun drawStrokePreview(canvas: Canvas, stroke: CompletedStroke) {
        if (stroke.style.blend == BlendBehavior.PAINT && stroke.style.mirrorWheel == null && !stroke.style.lassoFill && stroke.style.pixelTool == null && stroke.style.brush.engine == dev.tipstroke.core.model.BrushEngine.AIRBRUSH) {
            airbrushPreview.draw(canvas, stroke, transform.scale)
        } else StrokeCanvasPainter.draw(canvas, stroke)
    }

    /** Reuses sparse source tiles; pointer moves only update a translation and invalidate. */
    private fun drawMovingRaster(canvas: Canvas, layer: RasterLayerRuntime, path: Path) {
        val opacity = (layer.opacity * 255).toInt().coerceIn(0, 255)
        val group = if (opacity < 255) {
            layerOpacityPaint.alpha = opacity
            val bounds = canvas.clipBounds
            canvas.saveLayer(RectF(bounds), layerOpacityPaint)
        } else canvas.save()
        bitmapPaint.alpha = 255
        val stationary = canvas.save()
        canvas.clipOutPath(path)
        layer.tiles.draw(canvas, bitmapPaint)
        canvas.restoreToCount(stationary)
        val moving = canvas.save()
        val mesh = selectionMeshTransform
        if (mesh != null) {
            val paint = Paint(bitmapPaint).apply { isFilterBitmap = selectionPreviewFiltered }
            selectionSources[layer.id]?.drawTransformed(canvas, mesh, paint)
        } else {
        selectionPreviewMatrix?.let(canvas::concat) ?: canvas.translate(selectionPreviewOffset.x, selectionPreviewOffset.y)
        canvas.clipPath(path)
        val previousFilter = bitmapPaint.isFilterBitmap
        bitmapPaint.isFilterBitmap = selectionPreviewFiltered
        layer.tiles.draw(canvas, bitmapPaint)
        bitmapPaint.isFilterBitmap = previousFilter
        }
        canvas.restoreToCount(moving)
        canvas.restoreToCount(group)
    }

    private fun drawOnionForLayer(canvas: Canvas, layer: CanvasLayerRuntime) {
        val active = animation ?: return
        if (animationPlaying || !active.mediaDrawingActive || active.isBackground(layer.id) || !layer.visible) return
        val current = active.selectedIndex
        fun drawNeighbor(index: Int, distance: Int, tint: Int) {
            if (index !in active.frames.indices) return
            bitmapPaint.alpha = (255f * active.onionOpacity * layer.opacity / distance).toInt().coerceIn(0, 255)
            bitmapPaint.colorFilter = PorterDuffColorFilter(tint, PorterDuff.Mode.SRC_IN)
            val frameId = active.frames[index].id
            when (layer) {
                is RasterLayerRuntime -> active.celRaster(layer.id, frameId)?.draw(canvas, bitmapPaint)
                is ImageLayerRuntime -> {
                    val transform = active.celImageTransform(layer.id, frameId)
                    val bitmap = layer.source.bitmapOrRequest()
                    if (transform != null && bitmap != null) drawImageLayer(canvas, layer, bitmap, transform)
                }
            }
            bitmapPaint.colorFilter = null
        }
        for (distance in active.onionBefore.coerceAtMost(current) downTo 1) {
            drawNeighbor(current - distance, distance, Color.rgb(239, 98, 108))
        }
        for (distance in active.onionAfter.coerceAtMost(active.frames.lastIndex - current) downTo 1) {
            drawNeighbor(current + distance, distance, Color.rgb(78, 149, 239))
        }
    }

    private fun drawStylusHoverPreview(canvas: Canvas, preview: StylusHoverPreview) {
        val halfWidth = preview.width.coerceAtLeast(.5f) / 2f
        val halfHeight = preview.height.coerceAtLeast(.5f) / 2f
        val bounds = RectF(
            preview.position.x - halfWidth,
            preview.position.y - halfHeight,
            preview.position.x + halfWidth,
            preview.position.y + halfHeight,
        )
        val inverseZoom = 1f / transform.scale.coerceAtLeast(.08f)
        canvas.save()
        canvas.rotate(
            Math.toDegrees(preview.rotationRadians.toDouble()).toFloat(),
            preview.position.x,
            preview.position.y,
        )
        previewOutlinePaint.color = Color.argb(175, 0, 0, 0)
        previewOutlinePaint.strokeWidth = 3f * inverseZoom
        canvas.drawOval(bounds, previewOutlinePaint)
        previewOutlinePaint.color = Color.argb(235, 255, 255, 255)
        previewOutlinePaint.strokeWidth = 1.25f * inverseZoom
        canvas.drawOval(bounds, previewOutlinePaint)
        canvas.restore()
    }

    private fun drawImageLayer(canvas: Canvas, layer: ImageLayerRuntime, bitmap: Bitmap, imageTransform: dev.tipstroke.core.model.ImageTransform = layer.transform) {
        canvas.drawPhoto(bitmap, layer.source.width, layer.source.height, imageTransform, bitmapPaint, layer.mask.photoMaskTiles())
    }

    private fun drawSelection(canvas: Canvas) {
        selectionPaint.strokeWidth = 2f / transform.scale.coerceAtLeast(.08f)
        selectionPaint.pathEffect = DashPathEffect(
            floatArrayOf(10f / transform.scale.coerceAtLeast(.08f), 7f / transform.scale.coerceAtLeast(.08f)), 0f,
        )
        previousSelectionOutline?.let { canvas.drawPath(it.toAndroidPath(), selectionPaint) }
        selectionRegion?.let {
            val region = selectionMeshTransform?.let { transform -> it.transformed(transform) } ?: it
            val path = region.toAndroidPath(selectionPreviewOffset.x, selectionPreviewOffset.y)
            selectionPreviewMatrix?.let(path::transform)
            canvas.drawPath(path, selectionPaint)
        }
        if (selectionDraftVertices) {
            selectionPaint.pathEffect = null
            selectionDraftPoints.forEachIndexed { index, point ->
                canvas.drawCircle(point.x, point.y, (if (index == 0) 7f else 4f) / transform.scale.coerceAtLeast(.08f), selectionPaint)
            }
        }
        if (selectionDraftPoints.size >= 2) {
            val draft = Path().apply {
                moveTo(selectionDraftPoints.first().x, selectionDraftPoints.first().y)
                selectionDraftPoints.drop(1).forEach { lineTo(it.x, it.y) }
            }
            canvas.drawPath(draft, selectionPaint)
        }
    }

    private fun drawTransformGrid(canvas: Canvas, point: (Float, Float) -> Point) {
        val divisions = transformMeshDivisions
        transformBorderPaint.strokeWidth = 1f / transform.scale.coerceAtLeast(.08f)
        for (row in 0..divisions) {
            val horizontal = Path(); val vertical = Path()
            for (i in 0..16) {
                val h = point(i/16f, row.toFloat()/divisions)
                val v = point(row.toFloat()/divisions, i/16f)
                if (i == 0) { horizontal.moveTo(h.x,h.y); vertical.moveTo(v.x,v.y) }
                else { horizontal.lineTo(h.x,h.y); vertical.lineTo(v.x,v.y) }
            }
            canvas.drawPath(horizontal, transformBorderPaint); canvas.drawPath(vertical, transformBorderPaint)
            for (col in 0..divisions) {
                val p = point(col.toFloat()/divisions,row.toFloat()/divisions)
                canvas.drawCircle(p.x,p.y,5f/transform.scale.coerceAtLeast(.08f),transformBorderPaint)
            }
        }
    }

    private fun drawSelectedImageBounds(canvas: Canvas) {
        val image = layerStack.selectedImage() ?: return
        val lineWidth = 1f / transform.scale.coerceAtLeast(.08f)
        transformBorderPaint.strokeWidth = lineWidth
        fun point(u: Float,v: Float) = image.transform.documentPoint(u,v,image.source.width,image.source.height)
        drawTransformGrid(canvas, ::point)

    }
}
