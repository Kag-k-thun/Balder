// The light reaching what the camera sees, from the probes of the screen around each pixel, and along its reflection, a ray for the
// smooth surfaces: one texel out of four, another one at each frame, blended with those of the frames before (see temporal.comp)

layout (local_size_x = 8, local_size_y = 8) in;

#define VOXEL_SET 0
#define VOXEL_BITS_ACCESS readonly
#define VOXEL_LIGHT_ACCESS readonly
#define PROBE_ACCESS readonly
#include "voxels.glsl"
#include "probes.glsl"
#include "sky.glsl"
#include "apart.glsl"
#include "screen.glsl"
#include "march.glsl"
#include "noise.glsl"
#include "screen_probes.glsl"
#include "../pbr/material.glsl"

layout (std430, set = 0, binding = 21) readonly buffer SmoothProbes {
    uint smoothProbes [];
};

// The metalness and the roughness of the maps of the materials, and the material word of each texel
layout (set = 0, binding = 12) uniform sampler2D surfaceTex;
layout (set = 0, binding = 13) uniform usampler2D materialTex;

layout (set = 0, binding = 18, rgba16f) uniform writeonly image2D diffuseOut;
layout (set = 0, binding = 19, rgba16f) uniform writeonly image2D specularOut;

const float PI = 3.14159265359;
const uint OBJECT_FLAGS = 0xC0000000u;
const float TOLERANCE = 0.03;

// The roughness up to which a reflection is traced, and the one from which the probes stand in for it
const float TRACED = 0.4;
const float UNTRACED = 0.55;
const int STEPS = 20;

// The level of the environment the reflections read
const float REFLECTED_LEVEL = 0.5;

/**
 * @returns: a normal of the microfacets the eye sees (Dupuy and Benyoub)
 * @params:
 *    - v: the direction to the eye, the normal of the surface being z
 *    - a: the roughness squared
 */
vec3 facetOf (vec3 v, float a, vec2 u) {
    vec3 stretched = normalize (vec3 (v.xy * a, v.z));
    float phi = 2.0 * PI * u.x;
    float z = (1.0 - u.y) * (1.0 + stretched.z) - stretched.z;
    float across = sqrt (clamp (1.0 - z * z, 0.0, 1.0));
    vec3 h = vec3 (across * cos (phi), across * sin (phi), z) + stretched;
    return normalize (vec3 (h.xy * a, max (h.z, 1e-4)));
}

void main () {
    ivec2 texel = ivec2 (gl_GlobalInvocationID.xy);
    if (any (greaterThanEqual (texel, imageSize (diffuseOut)))) return;

    ivec2 size = textureSize (depthTex, 0);
    float d;
    ivec2 full = drawnTexel (texel, size, d);
    if (d >= 1.0) {
        imageStore (diffuseOut, texel, vec4 (0.0));
        imageStore (specularOut, texel, vec4 (0.0));
        return;
    }

    vec3 world = worldAt ((vec2 (full) + 0.5) / vec2 (size), d);
    vec3 n = normalAt (full);
    vec3 v = normalize (camera.eyePos - world);
    vec3 r = reflect (-v, n);
    float z = abs (viewDepth (d));
    uint seed = scramble (uint (texel.x) + 8192u * uint (texel.y) + scramble (gi.frame));

    // the four probes around the pixel, looked up a little away from it so that their tiles do not show
    ivec2 tiles = (size + TILE - 1) / TILE;
    vec2 place = (vec2 (full - probePixel (ivec2 (0), size)) + (vec2 (random (seed), random (seed)) - 0.5) * float (TILE) * 0.5) / float (TILE);
    ivec2 base = ivec2 (floor (place));
    vec2 f = place - vec2 (base);

    vec4 weights = vec4 (0.0);
    uvec4 places = uvec4 (0u);
    for (int i = 0; i < 4; i++) {
        ivec2 o = ivec2 (i & 1, i >> 1);
        ivec2 t = clamp (base + o, ivec2 (0), tiles - 1);
        uint at = uint (t.x + t.y * tiles.x) * SCREEN_WORDS;
        if (uintBitsToFloat (smoothProbes [at + 3u]) <= 0.0) continue;

        vec3 away = vec3 (uintBitsToFloat (smoothProbes [at]), uintBitsToFloat (smoothProbes [at + 1u]),
                          uintBitsToFloat (smoothProbes [at + 2u])) - world;
        vec2 w2 = mix (1.0 - f, f, vec2 (o));
        float w = (w2.x * w2.y + 0.02) * max (1.0 - abs (dot (away, n)) / (TOLERANCE * z), 0.0);
        float same = max (dot (n, unpackNormal (smoothProbes [at + 4u])), 0.0);
        w *= same * same * same * same;
        places [i] = at + SCREEN_LIGHT;
        weights [i] = w > 1e-4 ? w : 0.0;
    }

    // their light read in the two directions at once, a word holding two of its 27 halves, the colours of a harmonic together
    float total = weights.x + weights.y + weights.z + weights.w;
    float facing [9] = reflectedOf (n), mirrored [9] = reflectedOf (r);
    vec3 diffuse = vec3 (0.0), rough = vec3 (0.0);
    for (uint k = 0u; k < 14u; k++) {
        vec2 pair = vec2 (0.0);
        for (int i = 0; i < 4; i++) pair += unpackHalf2x16 (smoothProbes [places [i] + k]) * weights [i];

        uint one = k * 2u, other = one + 1u;
        diffuse [one % 3u] += pair.x * facing [one / 3u];
        rough [one % 3u] += pair.x * mirrored [one / 3u];
        if (other < 27u) {
            diffuse [other % 3u] += pair.y * facing [other / 3u];
            rough [other % 3u] += pair.y * mirrored [other / 3u];
        }
    }

    diffuse = max (diffuse / max (total, 1e-6), vec3 (0.0));
    rough = max (rough / max (total, 1e-6), vec3 (0.0));

    // the probes of the world where those of the screen are on other surfaces
    float alone = clamp (1.0 - total / 0.05, 0.0, 1.0);
    if (alone > 0.0) {
        float found;
        Light l = gatherProbes (world, n, found);
        diffuse = mix (diffuse, mix (skyAround (n), diffuseOf (l, n), found), alone);
        rough = mix (rough, mix (skyAround (r), diffuseOf (l, r), found), alone);
    }

    Material m = materials [texelFetch (materialTex, full, 0).x & ~OBJECT_FLAGS];
    float roughness = texelFetch (surfaceTex, full, 0).y * m.roughness;
    float traced = 1.0 - smoothstep (TRACED, UNTRACED, roughness);
    if (traced > 0.0) {
        mat3 turn = baseAround (n);
        vec3 facet = turn * facetOf (v * turn, max (roughness * roughness, 1e-3), vec2 (random (seed), random (seed) * 0.9));
        vec3 direction = reflect (-v, facet);
        if (dot (direction, n) <= 0.0) direction = r;
        rough = mix (rough, lightAlong (world, n, direction, 0.6 * z + 4.0 * gi.voxel, STEPS, random (seed), REFLECTED_LEVEL), traced);
    }

    imageStore (diffuseOut, texel, vec4 (diffuse * gi.intensity, z));
    // how far the ray of each pixel goes from those of its neighbours, 0 for a mirror, which temporal.comp smooths them by, or -1 where
    // none is traced
    imageStore (specularOut, texel, vec4 (rough * gi.intensity, traced > 0.0 ? traced * smoothstep (0.05, 0.25, roughness) : -1.0));
}
