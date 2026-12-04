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

vec3 sampleRichBlur(vec2 uv) {
  const float r1 = 0.055;
  const float r2 = 0.135;
  const float d2 = r2 * 0.70710678;
  const float r3 = 0.220;

  vec3 sum = texture(uArtwork, clamp(uv, 0.03, 0.97)).rgb * 0.16;

  sum += texture(uArtwork, clamp(uv + vec2( r1, 0.0), 0.03, 0.97)).rgb * 0.10;
  sum += texture(uArtwork, clamp(uv + vec2(-r1, 0.0), 0.03, 0.97)).rgb * 0.10;
  sum += texture(uArtwork, clamp(uv + vec2(0.0,  r1), 0.03, 0.97)).rgb * 0.10;
  sum += texture(uArtwork, clamp(uv + vec2(0.0, -r1), 0.03, 0.97)).rgb * 0.10;

  sum += texture(uArtwork, clamp(uv + vec2( d2,  d2), 0.03, 0.97)).rgb * 0.075;
  sum += texture(uArtwork, clamp(uv + vec2(-d2,  d2), 0.03, 0.97)).rgb * 0.075;
  sum += texture(uArtwork, clamp(uv + vec2( d2, -d2), 0.03, 0.97)).rgb * 0.075;
  sum += texture(uArtwork, clamp(uv + vec2(-d2, -d2), 0.03, 0.97)).rgb * 0.075;

  sum += texture(uArtwork, clamp(uv + vec2( r3, 0.0), 0.03, 0.97)).rgb * 0.035;
  sum += texture(uArtwork, clamp(uv + vec2(-r3, 0.0), 0.03, 0.97)).rgb * 0.035;
  sum += texture(uArtwork, clamp(uv + vec2(0.0,  r3), 0.03, 0.97)).rgb * 0.035;
  sum += texture(uArtwork, clamp(uv + vec2(0.0, -r3), 0.03, 0.97)).rgb * 0.035;

  return sum;
}

void main() {
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = FlutterFragCoord().xy / safeSize;
  float aspect = safeSize.x / safeSize.y;

  float t = uTime * 0.22 * uMotionScale;

  // 有機的な Kawarp スタイルの多点ドリフトグラデーション
  vec2 pA = vec2(0.26 + 0.18 * sin(t * 0.85), 0.28 + 0.16 * cos(t * 0.72));
  vec2 pB = vec2(0.74 + 0.15 * cos(t * 0.78), 0.44 + 0.18 * sin(t * 0.95));
  vec2 pC = vec2(0.46 + 0.18 * sin(t * 0.62 + 1.4), 0.80 + 0.12 * cos(t * 0.82));

  float wA = exp(-dot(uv - pA, uv - pA) * 3.1);
  float wB = exp(-dot(uv - pB, uv - pB) * 2.8);
  float wC = exp(-dot(uv - pC, uv - pC) * 3.0);
  float wSum = max(wA + wB + wC, 0.0001);

  vec3 meshColor = (uColorA * wA + uColorB * wB + uColorC * wC) / wSum;
  vec3 baseDark = mix(uColorA, uColorC, 0.5) * 0.34;
  vec3 finalColor = mix(baseDark, meshColor, clamp(wSum * 0.78, 0.25, 0.96));

  if (uHasTexture > 0.5) {
    // アスペクト比を維持してアルバムアートを全画面カバーし、緩やかな Kawarp ワープを適用
    vec2 coverScale = aspect >= 1.0
        ? vec2(1.0, 1.0 / aspect)
        : vec2(aspect, 1.0);
    vec2 coverUv = (uv - 0.5) * coverScale / 1.18;
    vec2 rotated = rotate2d(coverUv, sin(t * 0.45) * 0.14) + 0.5;
    vec2 warp = vec2(
      sin(uv.y * 2.8 + t * 1.15) * 0.065 + cos(uv.x * 1.9 - t * 0.85) * 0.04,
      cos(uv.x * 2.5 - t * 1.05) * 0.065 + sin(uv.y * 2.1 + t * 0.90) * 0.04
    ) * uMotionScale;

    vec2 texUv = clamp(rotated + warp, 0.05, 0.95);
    vec3 texBlur = sampleRichBlur(texUv);
    finalColor = mix(finalColor * 0.85, texBlur, 0.86);
  }

  // Dynamic Background 準拠の彩度ブースト (1.48x)
  float luma = dot(finalColor, vec3(0.2126, 0.7152, 0.0722));
  finalColor = clamp(mix(vec3(luma), finalColor, 1.48), 0.0, 1.0);

  // 明部自動減光（白飛び領域での白文字視認性保護、最大約 30% 減光）
  float postLuma = dot(finalColor, vec3(0.2126, 0.7152, 0.0722));
  float autoDim = mix(0.84, 0.56, smoothstep(0.45, 0.95, postLuma));
  finalColor *= autoDim;

  // 緩やかな周辺減光（中央・左右の奥行き演出）
  float distFromCenter = length(uv - vec2(0.46, 0.48));
  float vignette = smoothstep(1.35, 0.15, distFromCenter);
  finalColor *= mix(0.74, 1.0, vignette);

  // バンディング防止用の極微ディザリング (kawarpDithering: 0.008)
  float noise = fract(
    sin(dot(FlutterFragCoord().xy, vec2(12.9898, 78.233))) * 43758.5453
  );
  finalColor += (noise - 0.5) * 0.008;

  fragColor = vec4(clamp(finalColor, 0.0, 1.0), 1.0);
}
