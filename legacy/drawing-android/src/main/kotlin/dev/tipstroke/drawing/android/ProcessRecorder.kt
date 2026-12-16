package dev.tipstroke.drawing.android

import android.graphics.*
import dev.tipstroke.core.drawing.*
import dev.tipstroke.core.geometry.*
import dev.tipstroke.core.model.*
import org.json.JSONObject
import java.io.*
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.zip.GZIPOutputStream

internal object ProcessEncoding {
    val executor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "TipStroke-process-encoding").apply { isDaemon = true }
    }
}

/** UI-thread capture; encoding has its own serial worker, independent of autosave and replay. */
internal class ProcessRecorder(val width: Int, val height: Int, saved: ProcessRecording? = null) {
    private val actions = saved?.actions?.toMutableList() ?: mutableListOf()
    private var bytes = actions.sumOf { it.size.toLong() }
    @Volatile var stoppedReason: String? = saved?.stoppedReason
        private set
    private val queued = AtomicLong()
    private var metadata: String? = null
    private var legacyImageStop = saved?.stoppedReason in setOf("Recording stopped: image layers, animation and canvas resizing are not supported yet.",
        "Recording stopped: animation and canvas resizing are not supported yet.", "iOS portable replay") && saved?.width == width && saved.height == height
    private val known = mutableSetOf<String>()
    private val initializedStores = mutableSetOf<String>()
    private val boundStores = mutableMapOf<String, TileStore>()
    private val storeIds = java.util.IdentityHashMap<TileStore, String>()
    private val stores = mutableSetOf<TileStore>()
    fun stop(reason: String) {
        if (stoppedReason == null) {
            stoppedReason = reason
            LocalDiagnostics.record("process recording stopped: $reason")
        }
    }
    fun detach() { stores.forEach { it.recordingListener = null }; stores.clear() }
    // Request this barrier on the UI thread at the same instant as the artwork snapshot.
    fun captureSnapshot(): Future<ProcessRecording> = ProcessEncoding.executor.submit<ProcessRecording> {
        ProcessRecording(width, height, actions.toList(), stoppedReason)
    }
    fun snapshot(): ProcessRecording = captureSnapshot().get()

    fun sync(stack: LayerStack, animated: Boolean, restoring: Boolean = false, animation: AnimationRuntime? = null) {
        val recovering = legacyImageStop && stack.canvasWidth == width && stack.canvasHeight == height
        if (recovering) {
            legacyImageStop = false
            stoppedReason = null
            known.clear()
            // Explicit discontinuity: old unrecorded edits cannot be reconstructed.
            enqueue(32) { it.writeByte(4) }
        }
        val restore = restoring && !recovering && animation == null
        if ((animated && animation == null) || stack.canvasWidth != width || stack.canvasHeight != height) {
            stop("Recording stopped: animation and canvas resizing are not supported yet.")
        }
        if (stoppedReason != null) { detach(); return }
        val liveStores = stack.layers.mapTo(mutableSetOf()) {
            when (it) { is RasterLayerRuntime -> it.tiles; is ImageLayerRuntime -> it.mask }
        }
        animation?.rasterCels?.values?.forEach { liveStores.addAll(it.values) }
        boundStores.entries.removeAll { (_, store) ->
            if (store in liveStores) false else {
                store.recordingListener = null; stores.remove(store); storeIds.remove(store); true
            }
        }
        fun rasterId(layerId: LayerId, frameId: FrameId? = null, store: TileStore): String =
            storeIds[store] ?: if (frameId != null) "${layerId.value}:frame:${frameId.value}" else layerId.value
        val currentStores = stack.layers.filterIsInstance<RasterLayerRuntime>().associate { layer ->
            layer.id to rasterId(layer.id, animation?.takeUnless { it.isBackground(layer.id) }?.currentFrame?.id, layer.tiles)
        }
        val json = JSONObject().put("background", stack.backgroundColor).put("opacity", stack.backgroundOpacity)
        val layers = org.json.JSONArray()
        stack.layers.forEach { layer ->
            val item = JSONObject().put("id", layer.id.value).put("visible", layer.visible && layer.activeAtFrame).put("opacity", layer.opacity).put("blendMode", layer.blendMode.name)
            currentStores[layer.id]?.let { item.put("store", it) }
            layer.clipSourceId?.let { item.put("clipSourceId", it.value) }
            if (layer is ImageLayerRuntime) {
                item.put("image", true).put("x", layer.transform.centerX).put("y", layer.transform.centerY)
                    .put("scale", layer.transform.scale).put("rotation", layer.transform.rotationDegrees).putPhotoTransform(layer.transform)
                    .put("width", layer.source.width).put("height", layer.source.height)
            }
            layers.put(item)
        }
        // Retain inactive cels in the bounded replay tile cache when presentation changes.
        val retained = boundStores.keys.toMutableSet().apply {
            addAll(currentStores.values)
            animation?.rasterCels?.forEach { (id, cels) -> cels.forEach { (frame, store) -> add(rasterId(id, frame, store)) } }
        }
        val state = json.put("layers", layers).put("stores", org.json.JSONArray(retained.toList())).toString()
        if (state.toByteArray(Charsets.UTF_8).size > 60_000) { stop("Recording stopped: photo edit metadata exceeds the recording limit."); detach(); return }
        if (!restore && (metadata != state || recovering)) enqueue(2048) { out -> out.writeByte(0); out.writeUTF(state) }
        metadata = state
        stack.layers.forEach { layer ->
            val id = layer.id.value
            val first = known.add(id)
            val store = when (layer) {
                is RasterLayerRuntime -> layer.tiles
                is ImageLayerRuntime -> layer.mask
            }
            val storeId = if (layer is ImageLayerRuntime) "$id:mask" else currentStores.getValue(layer.id)
            if (first && !restore) {
                if (layer is ImageLayerRuntime) {
                    enqueue(layer.source.width.toLong() * layer.source.height * 4) { out ->
                        val png = layer.source.recordingPng()
                        out.writeByte(3); out.writeUTF(id); out.writeInt(png.size); out.write(png)
                    }
                }
            }
            bindStore(storeId, store, restore, layer is ImageLayerRuntime, restoring && !restore)
        }
        animation?.rasterCels?.forEach { (id, cels) ->
            cels.forEach { (frame, store) -> bindStore(rasterId(id, frame, store), store, restore, false, restoring && !restore) }
        }
    }

    private fun bindStore(id: String, store: TileStore, restoring: Boolean, mask: Boolean, rebaseline: Boolean = false) {
        if (boundStores[id] === store) return
        boundStores.put(id, store)?.let { previous ->
            previous.recordingListener = null
            stores.remove(previous)
            storeIds.remove(previous)
        }
        storeIds[store] = id
        val existed = !initializedStores.add(id)
        if (!restoring) {
            if (existed || rebaseline) enqueue(64) { it.writeByte(5); it.writeUTF(id) }
            val encoded = store.encodedBacking
            if (encoded != null && encoded.isNotEmpty()) {
                enqueue(encoded.values.sumOf { it.byteCount }) { out ->
                    out.writeByte(2); out.writeUTF(id); out.writeInt(encoded.size)
                    encoded.forEach { (coordinate, tile) ->
                        val bytes = tile.readBytes()
                        out.writeInt(coordinate.x); out.writeInt(coordinate.y); out.writeInt(bytes.size); out.write(bytes)
                    }
                }
            } else if (store.allocatedTileBytes > QUEUE_LIMIT) stop("Recording stopped: initial artwork is too large.")
            else if (store.allocatedTileCount > 0) capture(id, null, store.snapshotTiles(), recycle = true)
        }
        stores += store
        store.recordingListener = { commands, patches -> capture(id, if (mask) null else commands, patches) }
    }

    private fun capture(id: String, capturedCommands: List<ReplayPaint>?, patches: Map<TileCoordinate, Bitmap?>, recycle: Boolean = false) {
        val commands = capturedCommands?.takeIf { ops -> ops.none {
            it.stroke.style.referenceStrokes != null || it.stroke.style.selection?.left != null ||
                it.stroke.style.blend == dev.tipstroke.core.model.BlendBehavior.ERASE ||
                it.stroke.style.brush.stamp != null || it.stroke.style.brush.ink != null ||
                it.stroke.style.brush.engine == dev.tipstroke.core.model.BrushEngine.AIRBRUSH ||
                it.stroke.isClosed || (it.stroke.style.brush.engine == dev.tipstroke.core.model.BrushEngine.PENCIL && it.ink == null)
        } }?.takeIf { ops -> ops.sumOf { it.stroke.samples.size.toLong() + (it.ink?.inputs?.size ?: 0) } <= 100_000 }
        val cost = commands?.sumOf { it.stroke.samples.size.toLong() * 64 + (it.ink?.inputs?.size ?: 0) * 48L + 512 }
            ?: patches.values.sumOf { it?.allocationByteCount?.toLong() ?: 32L }
        enqueue(cost, { if (recycle) patches.values.forEach { it?.recycle() } }) { out ->
            out.writeByte(if (commands != null) 1 else 2); out.writeUTF(id)
            if (commands != null) {
                out.writeInt(commands.size)
                commands.forEach { ReplayCodec.writePaint(out, it) }
            } else {
                out.writeInt(patches.size)
                patches.forEach { (coordinate, bitmap) ->
                    out.writeInt(coordinate.x); out.writeInt(coordinate.y)
                    val data = bitmap?.let { ByteArrayOutputStream().also { stream -> check(it.compress(Bitmap.CompressFormat.PNG, 100, stream)) }.toByteArray() }
                    out.writeInt(data?.size ?: 0); if (data != null) out.write(data)
                }
            }
        }
    }
    private fun enqueue(cost: Long, cleanup: () -> Unit = {}, write: (DataOutputStream) -> Unit) {
        if (stoppedReason != null) { cleanup(); return }
        if (queued.addAndGet(cost) > QUEUE_LIMIT) {
            queued.addAndGet(-cost); cleanup(); stop("Recording stopped: recording queue reached its memory budget."); return
        }
        ProcessEncoding.executor.execute {
            try {
                val buffer = ByteArrayOutputStream()
                DataOutputStream(GZIPOutputStream(buffer)).use(write)
                val encoded = buffer.toByteArray()
                if (bytes + encoded.size > ProcessRecording.MAX_BYTES || actions.size >= ProcessRecording.MAX_ACTIONS) {
                    stop("Recording stopped: 32 MiB or 30,000-action limit reached.")
                    // Never append later actions after a missing action.
                    accepting = false
                } else if (accepting) { actions += encoded; bytes += encoded.size }
            } catch (failure: Exception) {
                accepting = false
                LocalDiagnostics.record("process action encoding failed", failure)
                stop("Recording stopped: an action could not be saved.")
            }
            finally { queued.addAndGet(-cost); cleanup() }
        }
    }
    private var accepting = true // executor-confined
    companion object { private const val QUEUE_LIMIT = 128L * 1024 * 1024 }
}

/** Latest-request-wins preview. Seeking is cancellable between complete actions; stale frames
 * never change the displayed position. Its worker cannot be delayed by autosave or encoding.
 */
class ProcessPreview(recording: ProcessRecording, cacheDirectory: File? = null) : AutoCloseable {
    private val replay = ProcessReplay(recording, cacheDirectory)
    private val executor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "TipStroke-process-preview").apply { isDaemon = true }
    }
    private val generation = AtomicLong()
    @Volatile private var closed = false
    fun frame(index: Int, callback: (Result<Bitmap>) -> Unit) {
        val request = generation.incrementAndGet()
        if (closed) return
        executor.execute {
            fun obsolete() = closed || generation.get() != request
            if (obsolete()) return@execute
            val started = android.os.SystemClock.uptimeMillis()
            val result = runCatching { replay.frame(index, 960, ::obsolete) }
            val elapsed = android.os.SystemClock.uptimeMillis() - started
            if (!obsolete() && (result.isFailure || elapsed > 500)) {
                LocalDiagnostics.record("process preview step=${index + 1} elapsedMs=$elapsed", result.exceptionOrNull())
            }
            ProjectPersistence.mainHandler.post {
                if (obsolete()) result.getOrNull()?.recycle() else callback(result)
            }
        }
    }
    override fun close() {
        if (closed) return
        closed = true; generation.incrementAndGet()
        executor.execute { replay.close() }
        executor.shutdown()
    }
}

/** Bound extra per-gesture recording references; oversized gestures fall back to exact tiles. */
internal class ReplayCapture {
    private val paints = mutableListOf<ReplayPaint>()
    private var samples = 0
    private var overflow = false
    fun add(paint: ReplayPaint) {
        if (overflow) return
        samples += paint.stroke.samples.size
        if (samples > 100_000) { paints.clear(); overflow = true } else paints += paint
    }
    fun commands(): List<ReplayPaint>? = paints.takeIf { !overflow && it.isNotEmpty() }?.toList()
    fun clear() { paints.clear(); samples = 0; overflow = false }
}
