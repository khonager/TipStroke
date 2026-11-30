#include <jni.h>
#include "eraser.h"

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_tipstroke_drawing_android_NativeEraser_applySegment(
    JNIEnv* env, jobject, jintArray pixelArray, jintArray originalArray,
    jbyteArray alphaArray, jfloatArray distanceArray,
    jint stride, jint x0, jint x1, jint y0, jint y1,
    jfloat ax, jfloat ay, jfloat dx, jfloat dy, jfloat inverseLengthSquared,
    jfloat sizeA, jfloat sizeB, jfloat alphaA, jfloat alphaB, jfloat hardness) {
    // These gesture-owned arrays are fixed at one 256px tile. Pin only for this
    // bounded rectangle; no allocation, callbacks, I/O or blocking while pinned.
    auto* pixels = static_cast<jint*>(env->GetPrimitiveArrayCritical(pixelArray, nullptr));
    if (!pixels) return JNI_FALSE;
    auto* originals = static_cast<jint*>(env->GetPrimitiveArrayCritical(originalArray, nullptr));
    if (!originals) { env->ReleasePrimitiveArrayCritical(pixelArray, pixels, 0); return JNI_FALSE; }
    auto* alpha = static_cast<jbyte*>(env->GetPrimitiveArrayCritical(alphaArray, nullptr));
    if (!alpha) {
        env->ReleasePrimitiveArrayCritical(originalArray, originals, JNI_ABORT);
        env->ReleasePrimitiveArrayCritical(pixelArray, pixels, 0); return JNI_FALSE;
    }
    auto* distances = static_cast<jfloat*>(env->GetPrimitiveArrayCritical(distanceArray, nullptr));
    if (!distances) {
        env->ReleasePrimitiveArrayCritical(alphaArray, alpha, 0);
        env->ReleasePrimitiveArrayCritical(originalArray, originals, JNI_ABORT);
        env->ReleasePrimitiveArrayCritical(pixelArray, pixels, 0); return JNI_FALSE;
    }
    const bool changed = tipstroke_erase_segment(
        pixels, originals, reinterpret_cast<uint8_t*>(alpha), distances, stride, x0, x1, y0, y1,
        ax, ay, dx, dy, inverseLengthSquared, sizeA, sizeB, alphaA, alphaB, hardness);
    env->ReleasePrimitiveArrayCritical(distanceArray, distances, 0);
    env->ReleasePrimitiveArrayCritical(alphaArray, alpha, 0);
    env->ReleasePrimitiveArrayCritical(originalArray, originals, JNI_ABORT);
    env->ReleasePrimitiveArrayCritical(pixelArray, pixels, 0);
    return changed ? JNI_TRUE : JNI_FALSE;
}
