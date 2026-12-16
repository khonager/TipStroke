package dev.tipstroke.drawing.android

import android.graphics.*
import dev.tipstroke.core.drawing.*
import dev.tipstroke.core.geometry.*
import dev.tipstroke.core.geometry.Point
import androidx.ink.strokes.Stroke
import androidx.ink.strokes.MutableStrokeInputBatch
import androidx.ink.brush.Brush
import androidx.ink.brush.InputToolType
import androidx.ink.rendering.android.canvas.CanvasStrokeRenderer
import kotlin.math.roundToInt
import dev.tipstroke.core.model.*
import org.json.JSONObject
import java.io.*
import java.util.zip.GZIPInputStream
import java.util.zip.GZIPOutputStream

internal data class ReplayPaint(
    val stroke: CompletedStroke, val overlay: Boolean = false,
    val capStart: Boolean = false, val capEnd: Boolean = false, val skipFirst: Boolean = false,
    val ink: Stroke? = null,
)

/** Encoded immutable actions, not video frames. Captured on the serial encoding worker. */
class ProcessRecording internal constructor(
    val width: Int, val height: Int, internal val actions: List<ByteArray>, val stoppedReason: String?,
) {
    val hasRecoveryGap: Boolean by lazy {
        actions.any { bytes -> DataInputStream(GZIPInputStream(ByteArrayInputStream(bytes))).use { it.readUnsignedByte() == 4 } }
    }
    val actionCount get() = actions.size
    val bytes get() = actions.sumOf { it.size.toLong() }
    companion object {
        internal const val MAX_BYTES = 32L * 1024 * 1024
        internal const val MAX_ACTIONS = 30_000
        internal fun read(file: File): ProcessRecording? {
            if (!file.exists()) return null
            require(file.length() <= MAX_BYTES + 200_000) { "Recording exceeds storage limit" }
            return DataInputStream(file.inputStream().buffered()).use { input ->
                require(input.readUTF() in setOf("TipStroke-process-1", "TipStroke-process-2", "TipStroke-process-3")) { "Unsupported process recording version" }
                val width = input.readInt(); val height = input.readInt()
                require(width in 16..8192 && height in 16..8192)
                val reason = input.readUTF().ifEmpty { null }
                val count = input.readInt(); require(count in 0..MAX_ACTIONS)
                var total = 0L
                val actions = List(count) {
                    val size = input.readInt(); require(size in 1..MAX_BYTES.toInt())
                    total += size; require(total <= MAX_BYTES)
                    ByteArray(size).also(input::readFully)
                }
                require(input.read() == -1)
                ProcessRecording(width, height, actions, reason)
            }
        }
    }
    internal fun write(file: File) = DataOutputStream(file.outputStream().buffered()).use { out ->
        out.writeUTF("TipStroke-process-3"); out.writeInt(width); out.writeInt(height)
        out.writeUTF(stoppedReason.orEmpty()); out.writeInt(actions.size)
        actions.forEach { out.writeInt(it.size); out.write(it) }
    }
}

/** Binary samples plus explicit, complete brush settings. No references to mutable presets. */
internal object ReplayCodec {
    private val inkBrushes by lazy { ReplayInkBrushesV1() }
    fun writePaint(out: DataOutputStream, paint: ReplayPaint) {
        val s = paint.stroke.style; val b = s.brush
        require(b.stamp == null && b.ink == null) { "Custom brushes must be recorded as raster patches." }
        out.writeInt(1) // renderer version; unsupported versions fail rather than substitute a new brush
        out.writeBoolean(paint.overlay); out.writeBoolean(paint.capStart); out.writeBoolean(paint.capEnd); out.writeBoolean(paint.skipFirst)
        out.writeInt(b.schemaVersion); out.writeUTF(b.id.value); out.writeUTF(b.displayName); out.writeUTF(b.engine.name)
        listOf(b.baseSizePx,b.opacity,b.hardness,b.spacing,b.stabilization).forEach(out::writeFloat)
        listOf(b.pressureToSize,b.pressureToOpacity).forEach { out.writeFloat(it.start); out.writeFloat(it.end); out.writeFloat(it.exponent) }
        listOf(b.speedTaper,b.pencilPointSize,b.pencilTiltSensitivity,b.pencilShadeSize,b.pencilShadeOpacity,b.pencilGrain).forEach(out::writeFloat)
        out.writeUTF(b.pencilTiltMode.name); out.writeFloat(b.pencilShadeStartRadians); out.writeFloat(b.pencilShadeTransitionRadians)
        out.writeFloat(s.sizePx); out.writeFloat(s.opacity)
        listOf(s.color.red,s.color.green,s.color.blue,s.color.alpha).forEach(out::writeFloat)
        out.writeUTF(s.blend.name); out.writeUTF(s.pixelTool?.name.orEmpty())
        val points = s.selection?.points.orEmpty(); out.writeInt(points.size)
        points.forEach { out.writeFloat(it.x); out.writeFloat(it.y) }
        out.writeInt(paint.stroke.samples.size)
        paint.stroke.samples.forEach {
            out.writeInt(it.pointerId); out.writeFloat(it.position.x); out.writeFloat(it.position.y)
            out.writeFloat(it.pressure); out.writeFloat(it.tiltRadians); out.writeFloat(it.orientationRadians)
            out.writeLong(it.elapsedNanos); out.writeInt(it.buttonState); out.writeUTF(it.kind.name); out.writeFloat(it.opacityPressure)
        }
        out.writeBoolean(paint.ink != null)
        paint.ink?.let { ink ->
            out.writeUTF("androidx-ink-1.1.0-alpha08")
            out.writeInt(ink.brush.colorIntArgb); out.writeFloat(ink.brush.size); out.writeFloat(ink.brush.epsilon)
            val inputs = ink.inputs
            out.writeInt(inputs.getNoiseSeed()); out.writeFloat(0f) // v1 families have no animated paint
            out.writeInt(inputs.size)
            for (i in 0 until inputs.size) {
                val input = inputs[i]
                out.writeInt(when(input.toolType) { InputToolType.STYLUS -> 1; InputToolType.MOUSE -> 2; InputToolType.TOUCH -> 3; else -> 0 })
                out.writeFloat(input.x); out.writeFloat(input.y); out.writeLong(input.elapsedTimeMillis)
                out.writeFloat(input.strokeUnitLengthCm); out.writeFloat(input.pressure)
                out.writeFloat(input.tiltRadians); out.writeFloat(input.orientationRadians)
            }
        }
    }
    @OptIn(androidx.ink.brush.ExperimentalInkCustomBrushApi::class)
    fun readPaint(input: DataInputStream): ReplayPaint = with(input) {
        require(readInt() == 1) { "Unsupported recording brush renderer" }
        val overlay=readBoolean(); val start=readBoolean(); val end=readBoolean(); val skip=readBoolean()
        val b = BrushPreset(readInt(), BrushId(readUTF()), readUTF(), BrushEngine.valueOf(readUTF()),
            readFloat(),readFloat(),readFloat(),readFloat(),readFloat(),
            PressureCurve(readFloat(),readFloat(),readFloat()), PressureCurve(readFloat(),readFloat(),readFloat()),
            readFloat(),readFloat(),readFloat(),readFloat(),readFloat(),readFloat(),
            PencilTiltMode.valueOf(readUTF()),readFloat(),readFloat())
        val size=readFloat(); val opacity=readFloat(); val color=RgbaColor(readFloat(),readFloat(),readFloat(),readFloat())
        val blend=BlendBehavior.valueOf(readUTF()); val pixel=readUTF().ifEmpty { null }?.let(PixelTool::valueOf)
        val points=List(count(100_000)) { Point(readFloat(),readFloat()) }
        val samples=List(count(250_000)) { StrokeSample(readInt(), Point(readFloat(),readFloat()),readFloat(),readFloat(),readFloat(),readLong(),readInt(),PointerKind.valueOf(readUTF()),readFloat()) }
        require(samples.isNotEmpty())
        val ink = if (readBoolean()) {
            require(readUTF() == "androidx-ink-1.1.0-alpha08") { "Unsupported native Ink replay version" }
            val argb=readInt(); val inkSize=readFloat(); val epsilon=readFloat()
            val inputs=MutableStrokeInputBatch()
            inputs.setNoiseSeed(readInt()); require(readFloat() == 0f) { "Animated brush recording is not supported" }
            repeat(count(250_000)) {
                val type=when(readInt()) { 1 -> InputToolType.STYLUS; 2 -> InputToolType.MOUSE; 3 -> InputToolType.TOUCH; else -> InputToolType.UNKNOWN }
                inputs.add(type,readFloat(),readFloat(),readLong(),readFloat(),readFloat(),readFloat(),readFloat())
            }
            val preset=if(replayPressureEnabledV1(b.pressureToOpacity)) b.copy(pressureToOpacity=PressureCurve(1f,1f,1f)) else b
            Stroke(Brush.createWithColorIntArgb(inkBrushes.familyFor(preset),argb,inkSize,epsilon),inputs)
        } else null
        ReplayPaint(CompletedStroke(samples, StrokeStyle(b,size,opacity,color,blend,points.takeIf { it.isNotEmpty() }?.let(::SelectionRegion),pixel)),overlay,start,end,skip,ink)
    }
    fun DataInputStream.count(max: Int): Int = readInt().also { require(it in 0..max) }
}

/** Sequential native replay. No video, frame archive, or modifications to the live artwork. */
class ProcessReplay internal constructor(
    private val recording: ProcessRecording,
    cacheDirectory: File? = null,
    residentTileLimit: Int = 128,
) : AutoCloseable {
    private val cache = ReplayTileCache(cacheDirectory, residentTileLimit)
    private val inkRenderer by lazy { CanvasStrokeRenderer.create(ReplayInkBrushesV1().textureStore) }
    private val layers = linkedMapOf<String, ReplayTileCache.Layer>()
    private val images = mutableMapOf<String, ByteArray>()
    private var metadata = JSONObject().put("layers", org.json.JSONArray()).put("background", Color.WHITE).put("opacity", 1)
    private var position = -1
    fun frame(index: Int, maxEdge: Int = 1280, cancelled: () -> Boolean = { false }): Bitmap {
        require(index in recording.actions.indices)
        if (index < position) { close(); position = -1 }
        while (position < index) {
            if (cancelled()) throw java.util.concurrent.CancellationException()
            try {
                apply(recording.actions[position + 1], cancelled)
                position++
            } catch (failure: Exception) {
                // A failed action may have partially modified tiles. Never skip it on retry.
                close()
                throw failure
            }
        }
        if (cancelled()) throw java.util.concurrent.CancellationException()
        val scale = minOf(1f, maxEdge.toFloat()/recording.width, maxEdge.toFloat()/recording.height)
        val output = Bitmap.createBitmap((recording.width*scale).toInt().coerceAtLeast(1), (recording.height*scale).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val canvas=Canvas(output); canvas.drawColor(Color.WHITE); canvas.scale(scale,scale)
        canvas.drawColor(metadata.getInt("background").let { (it and 0xffffff) or ((metadata.getDouble("opacity")*255).roundToInt() shl 24) })
        val order=metadata.getJSONArray("layers")
        val ordered = (0 until order.length()).map { order.getJSONObject(it) }
        fun drawLayer(layer: JSONObject, coverage: Boolean = false, ancestors: Set<String> = emptySet()) {
            val id = layer.getString("id")
            if (id in ancestors || (!coverage && !layer.getBoolean("visible"))) return
            val source = ordered.firstOrNull { it.getString("id") == layer.optString("clipSourceId") }
            drawWithLayerClip(canvas, source?.let { { drawLayer(it, true, ancestors + id) } }, if (coverage) LayerBlendMode.NORMAL else LayerBlendMode.fromStorage(layer.optString("blendMode"))) {
                val paint=Paint().apply { alpha=if (coverage) 255 else (layer.getDouble("opacity")*255).roundToInt() }
                if (layer.optBoolean("image")) {
                    val encoded = images[id] ?: return@drawWithLayerClip // metadata precedes the initial image asset
                    val bitmap = requireNotNull(BitmapFactory.decodeByteArray(encoded, 0, encoded.size))
                    try {
                        val transform = layer.readPhotoTransform(dev.tipstroke.core.model.ImageTransform(
                            layer.getDouble("x").toFloat(), layer.getDouble("y").toFloat(),
                            layer.getDouble("scale").toFloat(), layer.getDouble("rotation").toFloat()))
                        canvas.drawPhoto(bitmap, layer.getInt("width"), layer.getInt("height"), transform, paint, coverage = coverage, visitMasks = layers["$id:mask"]?.let { mask -> { draw -> mask.forEach(draw) } })
                    } finally { bitmap.recycle() }
                } else layers[layer.optString("store", id)]?.forEach { xy,b -> canvas.drawBitmap(b,xy.x*256f,xy.y*256f,paint) }
            }
        }
        ordered.forEach { drawLayer(it) }
        return output
    }
    /** Portable companions retain metadata, assets and patches verbatim. Only frozen native brush
     * commands need a replacement raster action, using the same renderer as Android playback. */
    internal fun portableRecording(): ProcessRecording? {
        if (recording.actions.none { bytes ->
                DataInputStream(GZIPInputStream(ByteArrayInputStream(bytes))).use { it.readUnsignedByte() == 1 }
            }) return null
        val portable = ArrayList<ByteArray>(recording.actions.size)
        var bytesUsed = 0L
        recording.actions.forEach { encoded ->
            val changed = mutableSetOf<TileCoordinate>()
            var layerId: String? = null
            apply(encoded, { false }) { id, key -> layerId = id; changed += key }
            if (layerId == null) {
                DataInputStream(GZIPInputStream(ByteArrayInputStream(encoded))).use {
                    if (it.readUnsignedByte() == 1) layerId = it.readUTF()
                }
            }
            val converted = layerId?.let { id ->
                val buffer = ByteArrayOutputStream()
                DataOutputStream(GZIPOutputStream(buffer)).use { out ->
                    out.writeByte(2); out.writeUTF(id); out.writeInt(changed.size)
                    val layer = layers.getValue(id)
                    changed.forEach { key ->
                        out.writeInt(key.x); out.writeInt(key.y)
                        val pixels = layer.read(key)
                        if (pixels == null) out.writeInt(0) else {
                            val png = ByteArrayOutputStream()
                            check(pixels.compress(Bitmap.CompressFormat.PNG, 100, png)) { "Cannot export a playback tile" }
                            out.writeInt(png.size()); png.writeTo(out)
                        }
                    }
                }
                buffer.toByteArray()
            } ?: encoded
            bytesUsed += converted.size
            // Artwork and the original TSR still travel if a second representation cannot fit.
            if (bytesUsed > ProcessRecording.MAX_BYTES) return null
            portable += converted
        }
        return ProcessRecording(recording.width, recording.height, portable, recording.stoppedReason)
    }

    private fun apply(bytes: ByteArray, cancelled: () -> Boolean, changed: ((String, TileCoordinate) -> Unit)? = null) = DataInputStream(GZIPInputStream(ByteArrayInputStream(bytes))).use { input ->
        when (input.readUnsignedByte()) {
            0 -> {
                metadata=JSONObject(input.readUTF())
                val order=metadata.getJSONArray("layers")
                val retained=(0 until order.length()).map { order.getJSONObject(it).getString("id") }.toMutableSet()
                metadata.optJSONArray("stores")?.let { ids -> repeat(ids.length()) { retained += ids.getString(it) } }
                images.keys.retainAll(retained)
                layers.keys.toList().filter { it !in retained && !(it.endsWith(":mask") && it.removeSuffix(":mask") in retained) }.forEach { layers.remove(it)?.clear() }
            }
            1 -> {
                val id = input.readUTF()
                val tiles=layers.getOrPut(id) { cache.layer(id) }
                val count=input.readInt(); require(count in 1..250_000)
                val overlay=cache.layer("\u0000overlay")
                try {
                    repeat(count) {
                        if (cancelled()) throw java.util.concurrent.CancellationException()
                        val op=ReplayCodec.readPaint(input)
                        val target=if(op.overlay) overlay else tiles
                        TileGrid.intersecting(op.stroke.replayBoundsV1(),recording.width,recording.height).forEach { xy ->
                            if (cancelled()) throw java.util.concurrent.CancellationException()
                            // Erasing empty space must not allocate transparent tiles.
                            if (op.stroke.style.blend == BlendBehavior.ERASE && !target.contains(xy)) return@forEach
                            changed?.invoke(id, xy)
                            val bitmap=target.edit(xy)
                            val canvas=Canvas(bitmap); canvas.translate(-xy.x*256f,-xy.y*256f)
                            if (op.ink != null) {
                                val pressure = replayPressureEnabledV1(op.stroke.style.brush.pressureToOpacity)
                                val rendered = if(pressure) Bitmap.createBitmap(256,256,Bitmap.Config.ARGB_8888) else bitmap
                                val nativeCanvas=Canvas(rendered)
                                nativeCanvas.translate(-xy.x*256f,-xy.y*256f)
                                op.stroke.style.selection?.let { nativeCanvas.clipPath(it.toAndroidPath()) }
                                inkRenderer.draw(nativeCanvas,op.ink,Matrix())
                                if(pressure) {
                                    ReplayPainterV1.applyPressureOpacityMask(rendered,op.stroke,xy.x*256,xy.y*256)
                                    Canvas(bitmap).drawBitmap(rendered,0f,0f,null); rendered.recycle()
                                }
                            } else if(op.overlay) ReplayPainterV1.drawPencilOverlay(canvas,op.stroke,op.capStart,op.capEnd,op.skipFirst)
                            else ReplayPainterV1.draw(canvas,op.stroke)
                        }
                    }
                    overlay.forEach { xy,b -> Canvas(tiles.edit(xy)).drawBitmap(b,0f,0f,null) }
                } finally { overlay.clear() }
            }
            2 -> {
                val id = input.readUTF()
                val tiles=layers.getOrPut(id) { cache.layer(id) }
                val count=input.readInt(); require(count in 0..1024)
                repeat(count) {
                    if (cancelled()) throw java.util.concurrent.CancellationException()
                    val xy=TileCoordinate(input.readInt(),input.readInt()); val size=input.readInt(); require(size in 0..1_048_576)
                    tiles.remove(xy)
                    if(size>0) {
                        val data=ByteArray(size).also(input::readFully)
                        val decoded=requireNotNull(BitmapFactory.decodeByteArray(data,0,size))
                        require(decoded.width==256 && decoded.height==256)
                        try { Canvas(tiles.edit(xy)).drawBitmap(decoded,0f,0f,null) } finally { decoded.recycle() }
                    }
                }
            }
            3 -> {
                val id = input.readUTF()
                val size = input.readInt(); require(size in 1..ProcessRecording.MAX_BYTES.toInt())
                images[id] = ByteArray(size).also(input::readFully)
            }
            4 -> { cache.close(); layers.clear(); images.clear() }
            5 -> { layers.remove(input.readUTF())?.clear() }
            else -> error("Unsupported process action")
        }
    }
    override fun close() { cache.close(); layers.clear(); images.clear(); position = -1 }

}
