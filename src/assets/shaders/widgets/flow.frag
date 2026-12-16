#version 440

// Flux lines: a bundle of soft ribbons that drift along a slowly changing
// field. Every line is an analytic curve, so the cost is a handful of sines
// per line and pixel, independent of the item size.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec4 fillColor;
    vec4 accentColor;
    // x: time (s), y: line count, z: base thickness (px), w: shadow strength
    vec4 params;
    // x: amplitude (px), y: spacing between lines (px), z: wave length (px), w: edge fade (0..1)
    vec4 shape;
};

const int MAX_LINES = 9;

float lineCenter(float x, float t, float fi, float base, float amp, float k) {
    float a = sin(x * k + t * 0.55 + fi * 0.32);
    float b = sin(x * k * 2.17 - t * 0.38 + fi * 0.55);
    float c = sin(x * k * 0.53 + t * 0.21 - fi * 0.18);
    return base + amp * (0.55 * a + 0.25 * b + 0.45 * c);
}

void main() {
    vec2 p = qt_TexCoord0 * itemSize;
    float t = params.x;
    int count = int(clamp(params.y, 1.0, float(MAX_LINES)));
    float thick = params.z;
    float shadowStrength = params.w;
    float amp = shape.x;
    float spacing = shape.y;
    float k = 6.2831853 / max(shape.z, 1.0);
    float aa = 1.0;

    float mid = 0.5 * float(count - 1);
    float cy = itemSize.y * 0.5;
    float eps = 1.0;

    vec4 color = vec4(0.0);
    for (int i = 0; i < MAX_LINES; ++i) {
        if (i >= count) break;
        float fi = float(i);
        float rel = (fi - mid) / max(mid, 1.0);          // -1 .. 1 across the bundle
        float base = cy + (fi - mid) * spacing;

        float y0 = lineCenter(p.x, t, fi, base, amp, k);
        float y1 = lineCenter(p.x + eps, t, fi, base, amp, k);
        float slope = (y1 - y0) / eps;
        float d = abs(p.y - y0) / sqrt(1.0 + slope * slope);

        // ribbons swell and thin as they travel
        float w = thick * (0.45 + 0.55 * (0.5 + 0.5 * sin(p.x * k * 1.7 - t * 0.9 + fi * 2.1)));
        w *= 1.0 - 0.35 * abs(rel);

        // soft drop shadow first, so the ribbon is composited over it
        float sd = abs(p.y - (y0 + thick * 0.6)) / sqrt(1.0 + slope * slope);
        float shadow = (1.0 - smoothstep(w * 0.4, w * 2.2, sd)) * shadowStrength * 0.35;
        color = color * (1.0 - shadow) + vec4(0.0, 0.0, 0.0, shadow) * (1.0 - color.a);

        float cover = 1.0 - smoothstep(w - aa, w + aa, d);
        // a brighter pulse runs along each line
        float pulse = 0.78 + 0.22 * sin(p.x * k * 3.1 - t * 1.8 + fi * 0.9);
        float weight = mix(1.0, 0.45, abs(rel));
        vec3 rgb = mix(fillColor.rgb, accentColor.rgb, 0.5 + 0.5 * rel) * pulse;
        float a = cover * weight * fillColor.a;
        color = vec4(rgb * a, a) + color * (1.0 - a);
    }

    float fade = shape.w;
    if (fade > 0.0) {
        float fx = fade * itemSize.x;
        color *= smoothstep(0.0, fx, p.x) * smoothstep(itemSize.x, itemSize.x - fx, p.x);
    }

    fragColor = color * qt_Opacity;
}
