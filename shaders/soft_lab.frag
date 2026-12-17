#include <flutter/runtime_effect.glsl>
uniform vec2 size;
uniform vec3 ink;
uniform vec4 particles[16];
uniform sampler2D previous;
out vec4 fragColor;

void main() {
  vec2 p = FlutterFragCoord().xy;
  float alpha = texture(previous, p / size).a;
  const float tail = 0.006737946999;
  for (int i = 0; i < 16; ++i) {
    vec4 dab = particles[i];
    if (dab.w > 0.0) {
      vec2 uv = (p - dab.xy) / dab.z;
      float q = dot(uv, uv);
      if (q < 1.0) {
        float edge = clamp((1.0 - sqrt(q))*dab.z + 0.5, 0.0, 1.0);
        float a = dab.w * edge * (exp(-5.0*q) - tail) / (1.0 - tail);
        alpha = floor(255.0 * (a + alpha*(1.0-a)) + 0.5) / 255.0;
      }
    }
  }
  fragColor = vec4(ink * alpha, alpha);
}
