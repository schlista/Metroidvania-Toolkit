#version 140
in vec2 var_uv;
out vec4 color_out;
uniform sampler2D scene;
uniform fs_uniforms {
    vec4 tone;
    vec4 tint;
    vec4 crt;
    vec4 grade; // channel count, base saturation, base-only grade, unused
    vec4 grade_ch1;
    vec4 grade_ch2;
    vec4 grade_ch3;
    vec4 grade_ch4;
    vec4 grade_ch5;
    vec4 grade_ch6;
};

float band_level(float hue, vec4 ch, float level) {
    float d = abs(fract(hue - ch.x + 0.5) - 0.5);
    float w = 1.0 - smoothstep(ch.y, ch.y + max(ch.z, 0.0001), d);
    return max(level, mix(grade.y, ch.w, w));
}

vec3 restore_color(vec3 c) {
    float hi = max(c.r, max(c.g, c.b));
    float lo = min(c.r, min(c.g, c.b));
    float chroma = hi - lo;
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    float hue = 0.0;
    if (chroma >= 0.00001) {
        if (hi == c.r) {
            hue = (c.g - c.b) / chroma;
        } else if (hi == c.g) {
            hue = 2.0 + (c.b - c.r) / chroma;
        } else {
            hue = 4.0 + (c.r - c.g) / chroma;
        }
        hue = fract(hue / 6.0);
    }

    float s = grade.y;
    if (grade.x > 0.5) s = band_level(hue, grade_ch1, s);
    if (grade.x > 1.5) s = band_level(hue, grade_ch2, s);
    if (grade.x > 2.5) s = band_level(hue, grade_ch3, s);
    if (grade.x > 3.5) s = band_level(hue, grade_ch4, s);
    if (grade.x > 4.5) s = band_level(hue, grade_ch5, s);
    if (grade.x > 5.5) s = band_level(hue, grade_ch6, s);
    // Fade in hue-dependent restoration where hue becomes stable.
    s = mix(grade.y, s, smoothstep(0.00001, 0.0001, chroma));
    return mix(vec3(luma), c, s);
}

void main() {
    vec2 p = var_uv * 2.0 - 1.0;
    vec2 uv = (p * (1.0 + crt.z * dot(p, p))) * 0.5 + 0.5;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        color_out = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    vec3 c = texture(scene, uv).rgb;
    if (grade.x > 0.5 || grade.z > 0.5) c = restore_color(c);
    c = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, tone.z);
    c = mix(c, c * tint.rgb, tint.a);
    c = pow(max(c * tone.x, vec3(0.0)), vec3(tone.y));
    c *= 1.0 - crt.x * (0.5 - 0.5 * cos(uv.y * crt.y * 6.28318530718));
    c *= 1.0 - crt.w * clamp(dot(p, p) * 0.5, 0.0, 1.0);
    color_out = vec4(c, 1.0);
}
