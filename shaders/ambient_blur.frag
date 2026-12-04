#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uTime;
uniform float uMotionScale;
uniform vec3 uColorA;
uniform vec3 uColorB;
uniform vec3 uColorC;
uniform float uHasTexture;
uniform sampler2D uArtwork;

out vec4 fragColor;

vec2 rotate2d(vec2 p, float angle) {
  float c = cos(angle);
  float s = sin(angle);
  return mat2(c, -s, s, c) * p;
}

vec3 sampleKawaseApprox(vec2 uv, float spread) {
  vec3 sum = texture(uArtwork, clamp(uv, 0.02, 0.98)).rgb * 0.28;
  sum += texture(uArtwork, clamp(uv + vec2( spread,  spread), 0.02, 0.98)).rgb * 0.18;
  sum += texture(uArtwork, clamp(uv + vec2(-spread,  spread), 0.02, 0.98)).rgb * 0.18;
  sum += texture(uArtwork, clamp(uv + vec2( spread, -spread), 0.02, 0.98)).rgb * 0.18;
  sum += texture(uArtwork, clamp(uv + vec2(-spread, -spread), 0.02, 0.98)).rgb * 0.18;
  return sum;
}

void main() {
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = FlutterFragCoord().xy / safeSize;
  float aspect = safeSize.x / safeSize.y;

  float t = uTime * 0.18 * uMotionScale;

  // 有機的なドリフトを持つ3点メッシュグラデーション座標
  vec2 centered = (uv - 0.5) * vec2(aspect, 1.0);
  vec2 drifted = rotate2d(centered, t * 0.35) * 0.85 + 0.5;
  vec2 wave = vec2(
    sin(uv.y * 3.1 + t * 1.3) * 0.08,
    cos(uv.x * 2.7 - t * 1.1) * 0.08
  ) * uMotionScale;

  vec2 pA = vec2(0.24 + 0.16 * sin(t * 0.9), 0.26 + 0.14 * cos(t * 0.7));
  vec2 pB = vec2(0.76 + 0.14 * cos(t * 0.8), 0.42 + 0.18 * sin(t * 1.0));
  vec2 pC = vec2(0.45 + 0.18 * sin(t * 0.6 + 1.5), 0.82 + 0.10 * cos(t * 0.85));

  float wA = exp(-dot(uv - pA, uv - pA) * 3.6);
  float wB = exp(-dot(uv - pB, uv - pB) * 3.2);
  float wC = exp(-dot(uv - pC, uv - pC) * 3.4);
  float wSum = max(wA + wB + wC, 0.0001);

  vec3 meshColor = (uColorA * wA + uColorB * wB + uColorC * wC) / wSum;
  vec3 baseDark = mix(uColorA, uColorC, 0.5) * 0.24;
  vec3 gradientBg = mix(baseDark, meshColor, clamp(wSum * 0.65, 0.15, 0.90));

  vec3 finalColor = gradientBg;
  if (uHasTexture > 0.5) {
    vec2 texUv = clamp(drifted + wave, 0.04, 0.96);
    vec3 texBlur = sampleKawaseApprox(texUv, 0.16);
    finalColor = mix(gradientBg, texBlur * 0.78, 0.68);
  }

  // 歌詞（白文字）の可読性を確保するための暗めビネットとコントラスト調整
  float distFromCenter = length(uv - vec2(0.5, 0.46));
  float vignette = smoothstep(1.15, 0.15, distFromCenter);
  finalColor *= mix(0.32, 0.66, vignette);

  // わずかな深度感を与える下部暗化
  finalColor *= mix(1.0, 0.72, smoothstep(0.55, 1.0, uv.y));

  fragColor = vec4(clamp(finalColor, 0.0, 1.0), 1.0);
}
