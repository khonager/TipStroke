package dev.tipstroke.core.effects

import kotlin.math.*

enum class RasterEffect { GAUSSIAN, MOTION, PERSPECTIVE, BLOOM }
data class RasterEffectSettings(val effect: RasterEffect = RasterEffect.GAUSSIAN, val radius: Int = 8,
    val angle: Float = 0f, val centerX: Float = .5f, val centerY: Float = .5f,
    val threshold: Float = .7f, val intensity: Float = 1f) {
    init { require(radius in 1..(if (effect == RasterEffect.MOTION) 128 else 32) && angle in -180f..180f && centerX in 0f..1f && centerY in 0f..1f && threshold in 0f..1f && intensity in 0f..3f) }
}

/** Bounded tile+halo processing. Channels stay premultiplied until final encoding. */
object RasterEffects {
    fun apply(pixels: IntArray, width: Int, height: Int, settings: RasterEffectSettings,
        originX: Int = 0, originY: Int = 0, documentWidth: Int = width, documentHeight: Int = height,
        cancelled: () -> Boolean = { false }): IntArray {
        require(pixels.size == width*height)
        val source = FloatArray(pixels.size*4)
        pixels.forEachIndexed { i,c ->
            val a=(c ushr 24)/255f; source[i*4]=a
            for (channel in 1..3) source[i*4+channel]=((c ushr (24-channel*8)) and 255)/255f*a
        }
        val input = if (settings.effect == RasterEffect.BLOOM) source.copyOf().also { bright ->
            for (i in pixels.indices) {
                val a=source[i*4]
                val light=if(a>0) (.2126f*source[i*4+1]+.7152f*source[i*4+2]+.0722f*source[i*4+3])/a else 0f
                val amount=((light-settings.threshold)/(1-settings.threshold).coerceAtLeast(.001f)).coerceIn(0f,1f)
                for(c in 0..3) bright[i*4+c]*=amount
            }
        } else source
        val out=FloatArray(source.size)
        val r=settings.radius
        if (settings.effect == RasterEffect.GAUSSIAN || settings.effect == RasterEffect.BLOOM) {
            // Three sliding box passes approximate a Gaussian in constant work per pixel.
            // Their support adds up to the tile halo, including at small radii.
            val temp = FloatArray(source.size)
            var passInput = input
            for (pass in 0 until minOf(3, r)) {
                val box = r / 3 + if (pass < r % 3) 1 else 0
                lineBlur(passInput, temp, width, height, box, true, 0f, originX, cancelled)
                lineBlur(temp, out, width, height, box, false, 0f, originY, cancelled)
                passInput = out
            }
        } else if (settings.effect == RasterEffect.MOTION) {
            val radians = settings.angle * PI / 180
            val dx = cos(radians)
            val dy = sin(radians)
            val horizontal = abs(dx) >= abs(dy)
            val major = if (horizontal) dx else dy
            val slope = (if (horizontal) dy / dx else dx / dy).toFloat()
            lineBlur(source, out, width, height, (r * abs(major)).roundToInt().coerceAtLeast(1),
                horizontal, slope, if (horizontal) originX else originY, cancelled)
        } else {
            val diagonal=hypot(documentWidth.toFloat(),documentHeight.toFloat()).coerceAtLeast(1f)
            for(y in 0 until height) {
                check(!cancelled()) { "Cancelled" }
                for(x in 0 until width) {
                    val dx=(originX+x-settings.centerX*documentWidth)/diagonal
                    val dy=(originY+y-settings.centerY*documentHeight)/diagonal
                    for(k in -r..r) {
                        val sx=x+dx*k; val sy=y+dy*k; val ix=floor(sx).toInt(); val iy=floor(sy).toInt()
                        val fx=sx-ix; val fy=sy-iy
                        for(oy in 0..1) for(ox in 0..1) {
                            if(ix+ox !in 0 until width || iy+oy !in 0 until height) continue
                            val weight=(if(ox==0) 1-fx else fx)*(if(oy==0) 1-fy else fy)/(2*r+1)
                            val from=((iy+oy)*width+ix+ox)*4; val to=(y*width+x)*4
                            for(c in 0..3) out[to+c]+=source[from+c]*weight
                        }
                    }
                }
            }
        }
        return IntArray(pixels.size) { i ->
            val o=i*4
            if(settings.effect==RasterEffect.BLOOM) for(c in 0..3) out[o+c]=(source[o+c]+out[o+c]*settings.intensity).coerceAtMost(1f)
            val alpha=out[o].coerceIn(0f,1f)
            if(alpha<.5f/255) 0 else {
                var result=(alpha*255).roundToInt() shl 24
                for(c in 1..3) result=result or ((out[o+c]/alpha*255).roundToInt().coerceIn(0,255) shl (24-c*8))
                result
            }
        }
    }

    /** Scan parallel lines in document coordinates so neighboring tiles use the same samples. */
    private fun lineBlur(input: FloatArray, output: FloatArray, width: Int, height: Int, radius: Int,
        horizontal: Boolean, slope: Float, origin: Int, cancelled: () -> Boolean) {
        val length = if (horizontal) width else height
        val breadth = if (horizontal) height else width
        val shifts = IntArray(length) { ((origin + it) * slope).roundToInt() }
        val inverseCount = 1f / (2 * radius + 1)
        val sums = FloatArray(4)
        fun index(major: Int, minor: Int) = 4 * (if (horizontal) minor * width + major else major * width + minor)
        for (line in -maxOf(shifts.first(), shifts.last()) until breadth - minOf(shifts.first(), shifts.last())) {
            check(!cancelled()) { "Cancelled" }
            sums.fill(0f)
            for (step in -radius until length) {
                val entering = step + radius
                if (entering in 0 until length && line + shifts[entering] in 0 until breadth) {
                    val i = index(entering, line + shifts[entering])
                    for (c in 0..3) sums[c] += input[i + c]
                }
                val leaving = step - radius - 1
                if (leaving >= 0 && line + shifts[leaving] in 0 until breadth) {
                    val i = index(leaving, line + shifts[leaving])
                    for (c in 0..3) sums[c] -= input[i + c]
                }
                if (step >= 0 && line + shifts[step] in 0 until breadth) {
                    val i = index(step, line + shifts[step])
                    for (c in 0..3) output[i + c] = sums[c] * inverseCount
                }
            }
        }
    }
}
