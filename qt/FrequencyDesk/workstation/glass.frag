// Bake with Qt Shader Baker: qsb --qt6 --qsbversion 65 -o glass.frag.qsb glass.frag
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 sizePx;
    float corner;
    float blurPixels;
    float filterPass;
    vec2 filterTexel;
    float padding;
    float lensScale;
    vec4 dye;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D clearSource;

// Pairs of neighboring Gaussian weights share one bilinear texture read.
vec4 blurAxis(vec2 uv, vec2 stepUV)
{
    vec4 sum = 0.09513167 * texture(source, uv);
    sum += 0.17769467 * (texture(source, uv + 1.4792507 * stepUV) + texture(source, uv - 1.4792507 * stepUV));
    sum += 0.13524317 * (texture(source, uv + 3.4517081 * stepUV) + texture(source, uv - 3.4517081 * stepUV));
    sum += 0.08273675 * (texture(source, uv + 5.4244582 * stepUV) + texture(source, uv - 5.4244582 * stepUV));
    sum += 0.04068232 * (texture(source, uv + 7.3976599 * stepUV) + texture(source, uv - 7.3976599 * stepUV));
    sum += 0.01607726 * (texture(source, uv + 9.3714616 * stepUV) + texture(source, uv - 9.3714616 * stepUV));
    return sum;
}

void main()
{
    vec2 size = max(sizePx, vec2(1.0));
    vec2 captureSize = size + 2.0 * padding;
    if (filterPass > 0.5) {
        if (filterPass > 2.5) {
            // Trilinear mip filtering integrates the footprint before decimation.
            fragColor = texture(source, qt_TexCoord0) * qt_Opacity;
        } else {
            vec2 axis = filterPass > 1.5 ? vec2(0.0, filterTexel.y) : vec2(filterTexel.x, 0.0);
            fragColor = blurAxis(qt_TexCoord0, axis) * qt_Opacity;
        }
        return;
    }
    vec2 p = (qt_TexCoord0 - 0.5) * size;
    float radius = min(corner, 0.5 * min(size.x, size.y));
    vec2 q = abs(p) - (0.5 * size - radius);
    float distanceToEdge = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float coverage = 1.0 - smoothstep(-0.9, 0.3, distanceToEdge);
    // Analytic outward normal for both the flat sides and the curved corners.
    vec2 outside = max(q, 0.0);
    float cornerLength = length(outside);
    vec2 normal = cornerLength > 0.0001 ? outside / cornerLength :
                  (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    normal *= sign(p);
    float depth = max(0.0, -distanceToEdge);
    float bevelWidth = clamp(0.75 * radius, 5.0, 16.0);
    float bevel = 1.0 - smoothstep(0.0, bevelWidth, depth);
    // A selected pill magnifies about its own centre as it moves over the scene.
    vec2 uv = 0.5 + p / (clamp(lensScale, 1.0, 1.2) * captureSize);
    bool clearLens = blurPixels <= 1.0;
    vec4 blur;
    if (clearLens) {
        // A single sharp sample preserves the text under a small magnifying pill.
        vec2 bend = normal * (1.5 * bevel * bevel) / captureSize;
        blur = texture(clearSource, uv - bend);
    } else if (blurPixels > 4.0) {
        blur = texture(source, uv);
    } else {
        vec2 stepUV = blurPixels / captureSize;
        blur = texture(source, uv) * 0.25;
        blur += 0.125 * (texture(source, uv + vec2(stepUV.x, 0.0))
                       + texture(source, uv - vec2(stepUV.x, 0.0))
                       + texture(source, uv + vec2(0.0, stepUV.y))
                       + texture(source, uv - vec2(0.0, stepUV.y)));
        blur += 0.0625 * (texture(source, uv + stepUV) + texture(source, uv - stepUV)
                        + texture(source, uv + vec2(stepUV.x, -stepUV.y))
                        + texture(source, uv + vec2(-stepUV.x, stepUV.y)));
    }
    // The curved rim reveals a displaced, sharp sample of the original scene.
    // Sampling the preblurred pass here would turn the deflection into a grey border.
    if (!clearLens && bevel > 0.0) {
        float shift = (3.0 + 0.65 * bevelWidth) * bevel * bevel;
        vec4 refracted = texture(clearSource, uv - normal * shift / captureSize);
        blur = mix(blur, refracted, 0.80 * bevel * bevel);
    }
    vec3 tint = dye.rgb / max(dye.a, 0.001);
    vec3 base = blur.rgb + (1.0 - blur.a) * tint;
    const vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    float darkDye = 1.0 - smoothstep(0.22, 0.58, dot(tint, luma));
    float tintWeight = dye.a * mix(0.68, 1.0, smoothstep(0.65, 0.98, dye.a));
    vec3 glass = mix(base, tint, tintWeight);
    // Compress bright scenery without washing out the blues and oranges in shadow.
    float brightness = dot(glass * glass, luma);
    float shoulder = inversesqrt(1.0 + 4.5 * max(brightness - 0.14, 0.0));
    glass *= mix(1.0, shoulder, darkDye);

    vec2 local = 2.0 * p / size;
    float cool = max(dot(normal, normalize(vec2(0.68, -0.94) - 0.43 * local)), 0.0);
    float warm = max(dot(normal, normalize(vec2(-0.75, 0.82) - 0.36 * local)), 0.0);
    float coolFalloff = 0.42 + 0.58 * smoothstep(-0.95, 0.68, local.x - local.y * 0.32);
    float warmFalloff = 0.38 + 0.62 * smoothstep(-0.92, 0.70, -local.x + local.y * 0.24);
    float rim = 1.0 - smoothstep(0.35, 1.65, depth);
    float inner = smoothstep(0.75, 2.7, depth) * (1.0 - smoothstep(3.0, bevelWidth, depth));
    glass *= 1.0 - inner * (0.10 + 0.15 * warm);
    glass = mix(glass, vec3(0.71, 0.91, 1.0), rim * cool * coolFalloff * 0.77);
    glass = mix(glass, vec3(1.0, 0.82, 0.68), rim * warm * warmFalloff * 0.64);
    fragColor = vec4(glass, 1.0) * coverage * qt_Opacity;
}

