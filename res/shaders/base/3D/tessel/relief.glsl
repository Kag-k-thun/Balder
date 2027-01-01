// The relief of the surfaces tessellated (see MaterialConfig.tessellation): how far under the mesh the heights of a material are,
// its height map then octaves of noise, shared by the stages moving the points (evaluation.glsl) and by the g-buffer, which bends
// the normals along the noise (BALDER_RELIEF of pbr.glsl). Nothing goes over the mesh: white is the mesh itself
// @assume: material.glsl is included before

// The octaves of the noise read at most, each half as large and half as deep as the one before
const int OCTAVES = 10;

// How close to the zeros of the noise the cracks are, narrower as it grows
const float NARROW = 3.2;

// How many footprints an octave has to cover to be drawn: none under the first, whole from the second
const vec2 DRAWN_OCTAVE = vec2 (2.0, 4.0);

// How many pixels deep a relief has to be seen to be drawn: none under the first, whole from the second
const vec2 DRAWN_DEPTH = vec2 (1.0, 4.0);

/**
 * @returns: a gradient picked by the corner of a grid, each coordinate in [-1, 1]
 */
vec3 cornerGradient (ivec3 corner) {
    uvec3 v = uvec3 (corner) * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return vec3 (v >> 8u) * (2.0 / 16777215.0) - 1.0;
}

/**
 * @returns: a smooth noise about 0 in x, and how it changes along each axis in yzw (gradient noise, derived as it is computed)
 */
vec4 slopedNoise (vec3 p) {
    vec3 cell = floor (p), w = p - cell;
    ivec3 i = ivec3 (cell);
    vec3 u = w * w * w * (w * (w * 6.0 - 15.0) + 10.0);
    vec3 du = 30.0 * w * w * (w * (w - 2.0) + 1.0);

    vec3 ga = cornerGradient (i), gb = cornerGradient (i + ivec3 (1, 0, 0));
    vec3 gc = cornerGradient (i + ivec3 (0, 1, 0)), gd = cornerGradient (i + ivec3 (1, 1, 0));
    vec3 ge = cornerGradient (i + ivec3 (0, 0, 1)), gf = cornerGradient (i + ivec3 (1, 0, 1));
    vec3 gg = cornerGradient (i + ivec3 (0, 1, 1)), gh = cornerGradient (i + ivec3 (1, 1, 1));

    float va = dot (ga, w), vb = dot (gb, w - vec3 (1, 0, 0));
    float vc = dot (gc, w - vec3 (0, 1, 0)), vd = dot (gd, w - vec3 (1, 1, 0));
    float ve = dot (ge, w - vec3 (0, 0, 1)), vf = dot (gf, w - vec3 (1, 0, 1));
    float vg = dot (gg, w - vec3 (0, 1, 1)), vh = dot (gh, w - vec3 (1, 1, 1));

    float xy = va - vb - vc + vd, yz = va - vc - ve + vg, zx = va - vb - ve + vf;
    float xyz = -va + vb + vc - vd + ve - vf - vg + vh;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.z * (ve - va) + u.x * u.y * xy + u.y * u.z * yz + u.z * u.x * zx
                  + u.x * u.y * u.z * xyz;

    vec3 slope = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.z * (ge - ga) + u.x * u.y * (ga - gb - gc + gd)
                 + u.y * u.z * (ga - gc - ge + gg) + u.z * u.x * (ga - gb - ge + gf)
                 + u.x * u.y * u.z * (-ga + gb + gc - gd + ge - gf - gg + gh)
                 + du * (vec3 (vb - va, vc - va, ve - va) + u.yzx * vec3 (xy, yz, zx) + u.zxy * vec3 (zx, xy, yz)
                         + u.yzx * u.zxy * xyz);
    return vec4 (value, slope);
}

/**
 * @returns: how deep the cracks of an octave are at a point, from 0 to 1, in x, and how it changes along each axis in yzw
 * @params:
 *    - often: how many times smaller than the largest they are
 */
vec4 crack (vec3 p, float often) {
    vec4 n = slopedNoise (p);
    float ridge = max (1.0 - NARROW * abs (n.x), 0.0);
    return vec4 (ridge * ridge, -2.0 * ridge * NARROW * (n.x < 0.0 ? -1.0 : 1.0) * often * n.yzw);
}

/**
 * @returns: how deep the noise digs at a point, from 0 to 1, in x, and how it changes along each axis in yzw: cracks, each octave
 * adding smaller ones, those smaller than what is drawn being left out, which makes them come as the eye does
 * @params:
 *    - p: the point, the largest cracks being about 1 apart
 *    - footprint: the distance between two points drawn
 *    - leftOut: how deep the octaves left out dig, from 0 for not at all to 1 for all they can
 */
vec4 cracks (vec3 p, float footprint, float leftOut) {
    vec4 sum = vec4 (0.0);
    float deep = 0.5, often = 1.0;
    for (int i = 0; i < OCTAVES; i++) {
        float seen = smoothstep (DRAWN_OCTAVE.x, DRAWN_OCTAVE.y, 1.0 / max (often * footprint, 1e-9));
        sum.x += (1.0 - seen) * deep * leftOut;
        if (seen > 0.0) {
            sum += seen * deep * crack (p * often + float (i) * vec3 (17.13, 5.71, 11.37), often);
        }
        deep *= 0.5;
        often *= 2.0;
    }

    return sum;
}

/**
 * @returns: how much of a relief is drawn, from 0 where it is less deep than a pixel
 */
float drawnPart (float depth, float pixel) {
    return depth <= 0.0 ? 0.0 : smoothstep (DRAWN_DEPTH.x, DRAWN_DEPTH.y, depth / max (pixel, 1e-9));
}
