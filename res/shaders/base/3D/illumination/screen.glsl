// The surfaces the camera sees, read by the passes of the global illumination gathering the light which reaches them

layout (set = VOXEL_SET, binding = 5) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
    mat4 prevViewProj;
    uint debugView;
} camera;

// The depth of the g-buffer, 1 where nothing is drawn, and its normals folded on an octahedron
layout (set = VOXEL_SET, binding = 6) uniform sampler2D depthTex;
layout (set = VOXEL_SET, binding = 8) uniform sampler2D normalsTex;

/**
 * @returns: the unit direction a normal of the g-buffer was folded from
 */
vec3 normalAt (ivec2 texel) {
    vec2 e = texelFetch (normalsTex, texel, 0).xy;
    vec3 n = vec3 (e, 1.0 - abs (e.x) - abs (e.y));
    float t = max (-n.z, 0.0);
    n.xy += vec2 (n.x >= 0.0 ? -t : t, n.y >= 0.0 ? -t : t);
    return normalize (n);
}

/**
 * @returns: the depth in the view of a depth of the g-buffer (see compose.comp)
 */
float viewDepth (float d) {
    mat4 p = camera.proj;
    return (p [3][2] - d * p [3][3]) / (d * p [2][3] - p [2][2]);
}

/**
 * @returns: the position in world space of a depth of the g-buffer, seen at a place of the image from 0 to 1 (see compose.comp)
 */
vec3 worldAt (vec2 uv, float d) {
    mat4 p = camera.proj;
    vec2 ndc = uv * 2.0 - 1.0;
    float z = viewDepth (d);
    float w = p [2][3] * z + p [3][3];
    vec2 xy = (ndc * w - vec2 (p [2][0], p [2][1]) * z - vec2 (p [3][0], p [3][1])) / vec2 (p [0][0], p [1][1]);
    return transpose (mat3 (camera.view)) * (vec3 (xy, z) - camera.view [3].xyz);
}

/**
 * @returns: the texel of the g-buffer a texel of an image half its size stands for, another one of its four at each frame
 */
ivec2 fullTexel (ivec2 half2, ivec2 size) {
    return min (half2 * 2 + ivec2 (gi.screen != 0u ? gi.frame & 1u : 0u, gi.screen != 0u ? (gi.frame >> 1) & 1u : 0u), size - 1);
}

// How much further than the nearest of its four pixels another one of a texel is on another surface
const float APART = 1.03;

/**
 * @returns: the texel of the g-buffer a texel of an image half its size gathers the light at: the one of fullTexel, or the nearest of
 * its four on the borders, always the same, which would be on a surface then on the other from a frame to the next
 * @params:
 *    - d: the depth there, 1 when nothing is drawn in the four
 */
ivec2 drawnTexel (ivec2 half2, ivec2 size, out float d) {
    ivec2 full = fullTexel (half2, size), nearest = full;
    d = texelFetch (depthTex, full, 0).x;
    float least = d, most = d;
    for (int i = 0; i < 4; i++) {
        ivec2 t = min (half2 * 2 + ivec2 (i & 1, i >> 1), size - 1);
        float other = texelFetch (depthTex, t, 0).x;
        most = max (most, other);
        if (other < least) {
            least = other;
            nearest = t;
        }
    }

    // what is left to the far plane goes as the inverse of the distance
    if (1.0 - least <= APART * (1.0 - most)) return full;

    d = least;
    return nearest;
}
