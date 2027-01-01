// The probes of the screen: one for each tile of the image, on the surface seen at one of its pixels, another one at each frame,
// holding the light reaching it as nine spherical harmonics
// @assume: voxels.glsl is included before

// The pixels on a side of the tile of a probe
const int TILE = 16;

// The words of a probe: where it is, its depth in the view (0 where nothing is drawn), its normal, then its light, 27 halves
const uint SCREEN_WORDS = 20u;
const uint SCREEN_LIGHT = 5u;

struct Harmonics {
    vec3 c [9];
};

/**
 * @returns: the values of the nine harmonics in a direction
 */
float [9] harmonicsOf (vec3 d) {
    return float [9] (0.282095,
                      0.488603 * d.y, 0.488603 * d.z, 0.488603 * d.x,
                      1.092548 * d.x * d.y, 1.092548 * d.y * d.z, 0.315392 * (3.0 * d.z * d.z - 1.0), 1.092548 * d.x * d.z,
                      0.546274 * (d.x * d.x - d.y * d.y));
}

/**
 * @returns: the light a white surface facing a direction reflects
 */
vec3 diffuseOf (Harmonics h, vec3 n) {
    float y [9] = harmonicsOf (n);
    vec3 sum = h.c [0] * y [0];
    for (int i = 1; i < 4; i++) sum += h.c [i] * y [i] * (2.0 / 3.0);
    for (int i = 4; i < 9; i++) sum += h.c [i] * y [i] * 0.25;
    return max (sum, vec3 (0.0));
}

/**
 * @returns: the pixel of the surface the probe of a tile is on at this frame
 */
ivec2 probePixel (ivec2 tile, ivec2 size) {
    // the points of the R2 sequence, scattered over the tile
    vec2 offset = fract (vec2 (0.5) + float (gi.frame & 63u) * vec2 (0.7548776662, 0.5698402910));
    return min (tile * TILE + ivec2 (offset * float (TILE)), size - 1);
}

vec3 unpackNormal (uint word) {
    vec2 e = unpackSnorm2x16 (word);
    vec3 n = vec3 (e, 1.0 - abs (e.x) - abs (e.y));
    float t = max (-n.z, 0.0);
    n.xy += vec2 (n.x >= 0.0 ? -t : t, n.y >= 0.0 ? -t : t);
    return normalize (n);
}

uint packNormal (vec3 n) {
    n /= abs (n.x) + abs (n.y) + abs (n.z);
    vec2 e = n.z >= 0.0 ? n.xy : (1.0 - abs (n.yx)) * vec2 (n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
    return packSnorm2x16 (e);
}
