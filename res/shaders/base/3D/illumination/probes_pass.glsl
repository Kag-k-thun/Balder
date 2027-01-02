// Trace some of the probes of the world, one by group, a ray by invocation: what they see is blended with what they held, half of them
// in the first cascade, a quarter in the next one, and the rest in the last two

layout (local_size_x = 64) in;

#define VOXEL_SET 0
#define VOXEL_BITS_ACCESS readonly
#define VOXEL_LIGHT_ACCESS readonly
#define PROBE_ACCESS
#include "voxels.glsl"
#include "probes.glsl"
#include "sky.glsl"
#include "noise.glsl"

const uint RAYS = 64u;
const float PI = 3.14159265359;

// The weight of what a probe sees in what it holds, and when it changed a lot (a light switched on)
const float BLEND = 0.1;
const float CHANGED_BLEND = 0.35;

// The same while the lights just changed, all of them going the same way then
const float STIRRED_BLEND = 0.6;

/**
 * @returns: the weight of a ray in the depth of a direction, the cosine between them to the 64: wider, the rays passing by the sides of
 * a wall would make it farther, and the light would go through its corners
 */
float depthWeight (float c) {
    c = max (c, 0.0);
    c *= c;
    c *= c;
    c *= c;
    c *= c;
    c *= c;
    return c * c + 1e-6;
}

// The light and the distance seen by each ray, and its direction
shared vec4 seen [RAYS];
shared vec3 rays [RAYS];
shared bool isFresh;
shared bool isBuried;

// The rays hitting the back of a surface, and the most of them a probe out of the solids has
shared uint behind;
const uint MOST_BEHIND = RAYS / 4u;

// The most light a ray brings
const float MOST_LIGHT = 4096.0;

/**
 * @returns: a direction of a spiral over the sphere, turned as the others of the probe
 */
vec3 spiral (uint i, mat3 turn, float offset) {
    float z = 1.0 - (2.0 * float (i) + 1.0) / float (RAYS);
    float phi = (float (i) + offset) * 2.39996322973;
    return turn * vec3 (cos (phi) * sqrt (1.0 - z * z), sin (phi) * sqrt (1.0 - z * z), z);
}

void main () {
    // the cascade of the group, and the next probe of this cascade, scattered over it by an odd factor
    uint group = gl_WorkGroupID.x, cascade = 0u, first = 0u, by = gi.probes / 2u;

    // half of them in the first cascade, half of what is left in the next one, the last two having as many
    while (group >= first + by && cascade < CASCADES - 1u) {
        first += by;
        cascade++;
        if (cascade < CASCADES - 1u) by /= 2u;
    }

    uint turn = ((gi.frame * by + group - first) * 1597u) & (PROBE_COUNT - 1u);

    ivec3 origin = gi.origins [cascade].xyz / PROBE_STEP;
    ivec3 p = origin + ivec3 (turn % uint (PROBES), (turn / uint (PROBES)) % uint (PROBES), turn / uint (PROBES * PROBES));
    uint at = probeIndex (cascade, p);
    uint word = probeWord (p);

    float size = voxelSize (cascade);
    vec3 position = probePosition (cascade, p);
    uint own = gl_LocalInvocationIndex;

    if (own == 0u) {
        isFresh = probes [at] != word || gi.reset != 0u;
        behind = 0u;
        isBuried = isSolid (cascade, ivec3 (floor (position / size)));
    }

    memoryBarrierShared ();
    barrier ();

    if (isBuried) {
        if (own == 0u) probes [at] = NO_PROBE;
        return;
    }

    uint seed = scramble (gi.frame * 16384u + cascade * PROBE_COUNT + turn);
    float z = random (seed) * 2.0 - 1.0, phi = random (seed) * 2.0 * PI;
    vec3 pole = vec3 (sqrt (1.0 - z * z) * vec2 (cos (phi), sin (phi)), z);
    vec3 direction = spiral (own, baseAround (pole), random (seed) * 64.0);

    VoxelHit hit = trace (position, direction, 1e6);
    bool missed = hit.cascade == CASCADES;
    seen [own] = vec4 (missed ? sky (direction, gi.skyLevel) : lightOf (hit), missed ? -1.0 : hit.t);
    if (!missed && isBehind (hit)) atomicAdd (behind, 1u);

    // a texel of the environment which is no number, or brighter than the halves of the probes hold, would stay in them
    vec3 light = seen [own].rgb;
    seen [own].rgb = any (isnan (light)) ? vec3 (0.0) : min (light, vec3 (MOST_LIGHT));
    rays [own] = direction;

    memoryBarrierShared ();
    barrier ();

    // inside a solid, whose voxels are those of its surface only
    if (behind > MOST_BEHIND) {
        if (own == 0u) probes [at] = NO_PROBE;
        return;
    }

    // the distances past the next probes tell nothing more
    float farthest = 2.0 * float (PROBE_STEP) * size;
    vec3 facing = unfoldDirection ((vec2 (own % uint (DEPTHS), own / uint (DEPTHS)) + 0.5) / float (DEPTHS) * 2.0 - 1.0);
    vec2 depth = vec2 (0.0);
    float total = 0.0;

    // each invocation makes its depth and the light, which the first one writes: reading the rays again would cost more
    Light l = NO_LIGHT;
    for (uint i = 0u; i < RAYS; i++) {
        vec4 light = seen [i];
        vec3 ray = rays [i];
        bool isSky = light.w < 0.0;
        float w = depthWeight (dot (ray, facing)), d = isSky ? farthest : min (light.w, farthest);
        depth += vec2 (d, d * d) * w;
        total += w;

        l.mean += vec4 (light.rgb, isSky ? 1.0 : 0.0);
        l.r += light.r * ray;
        l.g += light.g * ray;
        l.b += light.b * ray;
        if (isSky) l.s += ray;
    }

    depth /= total;
    uint slot = at + PROBE_DEPTHS + own;
    if (!isFresh) {
        // a wall appearing or going is taken at once, or the light would go through it meanwhile
        vec2 old = unpackHalf2x16 (probes [slot]);
        float change = abs (depth.x - old.x);
        depth = mix (old, depth, change > float (PROBE_STEP) * size ? 1.0 : (change > size ? CHANGED_BLEND : BLEND));
    }

    probes [slot] = packHalf2x16 (depth);

    if (own == 0u) {
        scale (l, 1.0 / float (RAYS));
        if (!isFresh) {
            Light old = probeLight (at);
            float a = dot (old.mean.rgb, vec3 (1.0)), b = dot (l.mean.rgb, vec3 (1.0));
            if (!isnan (a) && !isinf (a)) {
                float blend = abs (a - b) > 0.5 * max (a, b) ? CHANGED_BLEND : BLEND;
                blend = mix (blend, STIRRED_BLEND, gi.changed);
                scale (l, blend);
                add (l, old, 1.0 - blend);
            }
        }

        probes [at + PROBE_LIGHT] = packHalf2x16 (l.mean.xy);
        probes [at + PROBE_LIGHT + 1u] = packHalf2x16 (l.mean.zw);
        probes [at + PROBE_LIGHT + 2u] = packHalf2x16 (l.r.xy);
        probes [at + PROBE_LIGHT + 3u] = packHalf2x16 (vec2 (l.r.z, l.g.x));
        probes [at + PROBE_LIGHT + 4u] = packHalf2x16 (l.g.yz);
        probes [at + PROBE_LIGHT + 5u] = packHalf2x16 (l.b.xy);
        probes [at + PROBE_LIGHT + 6u] = packHalf2x16 (vec2 (l.b.z, l.s.x));
        probes [at + PROBE_LIGHT + 7u] = packHalf2x16 (l.s.yz);
        probes [at] = word;
    }
}
