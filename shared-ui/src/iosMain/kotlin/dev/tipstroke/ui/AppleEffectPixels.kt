package dev.tipstroke.ui

import dev.tipstroke.core.effects.RasterEffectSettings
import dev.tipstroke.core.effects.RasterEffects
import kotlinx.cinterop.*
import platform.Foundation.*

/** CGContext supplies contiguous, premultiplied RGBA rows. Cross the native bridge once per image. */
@OptIn(ExperimentalForeignApi::class)
class AppleEffectPixels {
    fun filter(data: NSData, width: Int, height: Int, settings: RasterEffectSettings,
               originX: Int, originY: Int, documentWidth: Int, documentHeight: Int): NSData {
        require(data.length == (width.toLong() * height * 4).toULong())
        val bytes = requireNotNull(data.bytes).reinterpret<UByteVar>()
        val input = IntArray(width * height) { i ->
            val offset = i * 4
            val alpha = bytes[offset + 3].toInt()
            if (alpha == 0) 0 else {
                fun channel(index: Int) = (bytes[offset + index].toInt() * 255 / alpha).coerceAtMost(255)
                (alpha shl 24) or (channel(0) shl 16) or (channel(1) shl 8) or channel(2)
            }
        }
        val result = RasterEffects.apply(input, width, height, settings, originX, originY, documentWidth, documentHeight)
        val output = ByteArray(input.size * 4)
        for (i in result.indices) {
            val c = result[i]
            val a = c ushr 24
            output[i*4] = (((c ushr 16 and 255) * a + 127) / 255).toByte()
            output[i*4+1] = (((c ushr 8 and 255) * a + 127) / 255).toByte()
            output[i*4+2] = (((c and 255) * a + 127) / 255).toByte()
            output[i*4+3] = a.toByte()
        }
        return output.usePinned { NSData.create(bytes = it.addressOf(0), length = output.size.toULong()) }
    }
}
