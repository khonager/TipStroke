#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Edits a bounded rectangle within one caller-owned tile. Colors are straight ARGB32.
// Alpha and distances persist for one gesture. Returns nonzero when pixels change.
int tipstroke_erase_segment(
    int32_t* pixels, const int32_t* originals, uint8_t* alpha, float* distances,
    int stride, int x0, int x1, int y0, int y1,
    float ax, float ay, float dx, float dy, float inverseLengthSquared,
    float sizeA, float sizeB, float alphaA, float alphaB, float hardness);

#ifdef __cplusplus
}
#endif
