// The probes of the world, a grid of them in each cascade of the voxels, holding the light reaching them from all around
// @assume: voxels.glsl is included before, PROBE_ACCESS is how the shader uses the buffer

// The probes on a side of a cascade, and the voxels between two of them
const int PROBES = 16;
const int PROBE_STEP = GRID / PROBES;
const uint PROBE_COUNT = uint (PROBES * PROBES * PROBES);

// The directions on a side of the depths a probe holds, folded on an octahedron
const int DEPTHS = 8;

// The words of a probe: its place, then its light, 16 halves, then its depths, one word each
const uint PROBE_LIGHT = 1u;
const uint PROBE_DEPTHS = 9u;
const uint PROBE_WORDS = PROBE_DEPTHS + uint (DEPTHS * DEPTHS);

// The word of a probe holding nothing: inside a surface, or never traced
const uint NO_PROBE = 0u;

// How far from the camera a cascade is always there, however far it is from following it, and where it starts leaving its place to the
// next one before, in steps of the probes
const float FOLLOWED = 5.0;
const float LEAVES = 1.0;

layout (std430, set = VOXEL_SET, binding = 4) PROBE_ACCESS buffer Probes {
    uint probes [];
};

// The light reaching a point from all around: its mean over the directions, and for each of its colours its mean times the direction;
// the same for the share of the directions which see the sky, in the w of the mean and in s
struct Light {
    vec4 mean;
    vec3 r, g, b, s;
};

const Light NO_LIGHT = Light (vec4 (0.0), vec3 (0.0), vec3 (0.0), vec3 (0.0), vec3 (0.0));

/**
 * @returns: a direction folded on an octahedron, in [-1, 1]
 */
vec2 foldDirection (vec3 n) {
    n /= abs (n.x) + abs (n.y) + abs (n.z);
    return n.z >= 0.0 ? n.xy : (1.0 - abs (n.yx)) * vec2 (n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
}

/**
 * @returns: the unit direction foldDirection folded
 */
vec3 unfoldDirection (vec2 e) {
    vec3 n = vec3 (e, 1.0 - abs (e.x) - abs (e.y));
    float t = max (-n.z, 0.0);
    n.xy += vec2 (n.x >= 0.0 ? -t : t, n.y >= 0.0 ? -t : t);
    return normalize (n);
}

/**
 * @returns: the place of a probe in the buffer, in words, which it keeps as the cascades follow the camera
 * @params:
 *    - p: the probe, in steps of the grid of its cascade from the origin of the world
 */
uint probeIndex (uint cascade, ivec3 p) {
    uvec3 w = uvec3 (p) & uint (PROBES - 1);
    return (cascade * PROBE_COUNT + w.x + w.y * uint (PROBES) + w.z * uint (PROBES * PROBES)) * PROBE_WORDS;
}

/**
 * @returns: the word telling a probe from those which had its place before, never NO_PROBE
 */
uint probeWord (ivec3 p) {
    uvec3 w = uvec3 (p + 512) & 1023u;
    return w.x | (w.y << 10) | (w.z << 20) | 0x80000000u;
}

/**
 * @returns: where a probe is, in world space, in the middle of its step
 */
vec3 probePosition (uint cascade, ivec3 p) {
    return (vec3 (p) + 0.5) * float (PROBE_STEP) * voxelSize (cascade);
}

/**
 * @returns: the light a probe holds
 */
Light probeLight (uint at) {
    vec2 h [8];
    for (uint i = 0u; i < 8u; i++) h [i] = unpackHalf2x16 (probes [at + PROBE_LIGHT + i]);

    return Light (vec4 (h [0], h [1]), vec3 (h [2], h [3].x), vec3 (h [3].y, h [4]), vec3 (h [5], h [6].x), vec3 (h [6].y, h [7]));
}

/**
 * @returns: one colour of the light a white surface facing a direction reflects, never negative (the reconstruction of Geomerics)
 */
float facing (float mean, vec3 slope, vec3 n) {
    float l = length (slope);
    if (mean <= 1e-6 || l <= 1e-6) return max (mean, 0.0);

    float r = min (l / mean, 1.0);
    float q = 0.5 * (1.0 + dot (slope, n) / l);
    float p = 1.0 + 2.0 * r;
    float a = (1.0 - r) / (1.0 + r);
    return mean * (a + (1.0 - a) * (p + 1.0) * pow (max (q, 1e-4), p));
}

/**
 * @returns: the light a white surface facing a direction reflects
 */
vec3 diffuseOf (Light l, vec3 n) {
    return vec3 (facing (l.mean.r, l.r, n), facing (l.mean.g, l.g, n), facing (l.mean.b, l.b, n));
}

/**
 * @returns: the share of the sky a white surface facing a direction sees
 */
float skyOf (Light l, vec3 n) {
    return clamp (facing (l.mean.w, l.s, n), 0.0, 1.0);
}

void add (inout Light to, Light l, float weight) {
    to.mean += l.mean * weight;
    to.r += l.r * weight;
    to.g += l.g * weight;
    to.b += l.b * weight;
    to.s += l.s * weight;
}

void scale (inout Light l, float by) {
    l.mean *= by;
    l.r *= by;
    l.g *= by;
    l.b *= by;
    l.s *= by;
}

/**
 * @returns: the mean of the distances seen by a probe around a direction, and of their squares, filtered between its directions
 */
vec2 probeDepth (uint at, vec3 direction) {
    vec2 place = (foldDirection (direction) * 0.5 + 0.5) * float (DEPTHS) - 0.5;
    ivec2 base = ivec2 (floor (place));
    vec2 f = place - vec2 (base);

    vec2 sum = vec2 (0.0);
    for (int i = 0; i < 4; i++) {
        ivec2 o = ivec2 (i & 1, i >> 1);
        ivec2 t = base + o;

        // past an edge, the directions go on at the mirrored place of the same edge
        if (t.x < 0 || t.x >= DEPTHS) t = ivec2 (clamp (t.x, 0, DEPTHS - 1), DEPTHS - 1 - t.y);
        if (t.y < 0 || t.y >= DEPTHS) t = ivec2 (DEPTHS - 1 - t.x, clamp (t.y, 0, DEPTHS - 1));
        t = clamp (t, ivec2 (0), ivec2 (DEPTHS - 1));

        vec2 w = mix (1.0 - f, f, vec2 (o));
        sum += unpackHalf2x16 (probes [at + PROBE_DEPTHS + uint (t.x + t.y * DEPTHS)]) * w.x * w.y;
    }

    return sum;
}

/**
 * Add the light of a probe to what a point gathers, none when the probe does not see it
 * @params:
 *    - p: the probe
 *    - from: the point, looked up off its surface
 *    - share: the weight of the place of the point between the probes
 */
void addProbe (uint cascade, ivec3 p, vec3 world, vec3 from, vec3 normal, float share, inout Light light, inout float total) {
    ivec3 local = p - gi.origins [cascade].xyz / PROBE_STEP;
    if (any (lessThan (local, ivec3 (0))) || any (greaterThanEqual (local, ivec3 (PROBES)))) return;

    uint at = probeIndex (cascade, p);
    if (probes [at] != probeWord (p)) return;

    float size = voxelSize (cascade), w = max (share, 1e-3);
    vec3 position = probePosition (cascade, p), away = from - position;
    float d = length (away);

    // a probe behind the surface lights it less, never cut off sharply
    float side = dot (normalize (position - world), normal) * 0.5 + 0.5;
    w *= side * side + 0.05;

    // how likely the probe sees the point, from the distances it sees around its direction (Chebyshev)
    vec2 seen = probeDepth (at, away / max (d, 1e-4));
    float beyond = d - seen.x - 0.25 * size;
    if (beyond > 0.0) {
        float variance = max (seen.y - seen.x * seen.x, 0.02 * size * size);
        float chance = variance / (variance + beyond * beyond);
        w *= max (chance * chance * chance, 1e-4);
    }

    // the faint weights fall faster, so that a point only hidden probes surround is not lit by the noise of them
    if (w < 0.05) w *= w * 400.0 * w;

    // the light of the probes which hardly count is not read, unless no other one is there
    if (w < 1e-3 && total > 1e-2) return;

    add (light, probeLight (at), w);
    total += w;
}

// The sum of the weights of four probes under which the eight ones are read: most of the four do not see the point
const float ENOUGH = 0.1;

/**
 * Gather the light of the probes of a cascade around a point, those which do not see it left out
 * @info: the four probes of the tetrahedron the point is in, the cube of eight being split in six along its diagonal, half the cost of
 * the eight, which are read where the four are hidden
 * @params:
 *    - world: the point
 *    - normal: the unit normal of its surface
 * @returns: the sum of their weights, 0 when none holds light
 */
float gatherCascade (uint cascade, vec3 world, vec3 normal, out Light light) {
    light = NO_LIGHT;

    // looked up off the surface, whose own voxels would hide it
    float size = voxelSize (cascade);
    vec3 from = world + normal * size * 1.25;
    vec3 place = from / (size * float (PROBE_STEP)) - 0.5;
    ivec3 base = ivec3 (floor (place));
    vec3 f = place - vec3 (base);

    // from the first corner to the last one, an axis at a time, the one the point is the farthest along first
    ivec3 first = f.x >= f.y && f.x >= f.z ? ivec3 (1, 0, 0) : (f.y >= f.z ? ivec3 (0, 1, 0) : ivec3 (0, 0, 1));
    ivec3 last = f.z < f.x && f.z <= f.y ? ivec3 (0, 0, 1) : (f.y < f.x ? ivec3 (0, 1, 0) : ivec3 (1, 0, 0));
    if (first == last) last = first.x == 1 ? ivec3 (0, 0, 1) : ivec3 (1, 0, 0);

    float most = dot (f, vec3 (first)), least = dot (f, vec3 (last)), middle = f.x + f.y + f.z - most - least;
    float total = 0.0;
    addProbe (cascade, base, world, from, normal, 1.0 - most, light, total);
    addProbe (cascade, base + first, world, from, normal, most - middle, light, total);
    addProbe (cascade, base + 1 - last, world, from, normal, middle - least, light, total);
    addProbe (cascade, base + 1, world, from, normal, least, light, total);

    if (total < ENOUGH) {
        Light all = NO_LIGHT;
        float sum = 0.0;
        for (int i = 0; i < 8; i++) {
            ivec3 o = ivec3 (i & 1, (i >> 1) & 1, i >> 2);
            vec3 w3 = mix (1.0 - f, f, vec3 (o));
            addProbe (cascade, base + o, world, from, normal, w3.x * w3.y * w3.z, all, sum);
        }

        // from the four to the eight without a step
        float few = total / ENOUGH;
        scale (light, total > 1e-9 ? few / total : 0.0);
        if (sum > 1e-9) add (light, all, (1.0 - few) / sum);
        return sum > 1e-9 ? sum : total;
    }

    scale (light, 1.0 / total);
    return total;
}

/**
 * @returns: the light reaching a point, from the first cascade holding it, blended into the next one near its sides
 * @params:
 *    - found: the share of it the probes hold, 0 out of the cascades
 */
Light gatherProbes (vec3 world, vec3 normal, out float found) {
    Light result = NO_LIGHT;
    found = 0.0;

    for (uint c = 0u; c < CASCADES && found < 0.999; c++) {
        // the distance to the closest side of the cascade, in steps of the probes
        vec3 local = (world / voxelSize (c) - vec3 (gi.origins [c].xyz)) / float (PROBE_STEP);
        vec3 inside = min (local, float (PROBES) - local);
        float share = clamp (min (inside.x, min (inside.y, inside.z)) - 0.5, 0.0, 1.0);

        // from a cascade to the next by the distance to the camera, which goes on as they jump after it: their sides, farther, are never
        // seen going by
        if (c + 1u < CASCADES) {
            vec3 away = abs (world - gi.eye) / (voxelSize (c) * float (PROBE_STEP));
            share = min (share, clamp ((FOLLOWED - max (away.x, max (away.y, away.z))) / LEAVES, 0.0, 1.0));
        }

        if (share <= 0.0) continue;

        Light l;
        if (gatherCascade (c, world, normal, l) <= 1e-7) continue;

        share *= 1.0 - found;
        add (result, l, share);
        found += share;
    }

    if (found > 0.0) scale (result, 1.0 / found);

    return result;
}
