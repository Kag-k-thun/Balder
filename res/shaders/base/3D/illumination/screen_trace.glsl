// Trace the probes of the screen, one by group, a ray by invocation over the half of the sphere its surface faces

layout (local_size_x = 64) in;

#define VOXEL_SET 0
#define VOXEL_BITS_ACCESS readonly
#define VOXEL_LIGHT_ACCESS readonly
#define BRICK_MARKS_ACCESS writeonly
#define MARKS_SEEN
#include "voxels.glsl"
#include "sky.glsl"
#include "screen.glsl"
#include "march.glsl"
#include "noise.glsl"
#include "screen_probes.glsl"

layout (std430, set = 0, binding = 20) writeonly buffer ScreenProbes {
    uint screenProbes [];
};

const float PI = 3.14159265359;
const int SIDE = 8;

// How far the rays are followed along what the camera sees, in voxels of the first cascade: past it the voxels are fine enough
const float MARCHED = 8.0;
const int STEPS = 10;

shared vec3 rays [SIDE * SIDE];
shared vec3 lights [SIDE * SIDE];
shared vec3 sums [9];

void main () {
    ivec2 size = textureSize (depthTex, 0);
    ivec2 tiles = (size + TILE - 1) / TILE;
    ivec2 tile = ivec2 (gl_WorkGroupID.xy);
    if (any (greaterThanEqual (tile, tiles))) return;

    // half of them at each frame, as a checkerboard: the others keep their light, and the place in the world they read it at
    if (gi.reset == 0u && ((uint (tile.x + tile.y) + gi.frame) & 1u) != 0u) return;

    uint own = gl_LocalInvocationIndex;
    uint at = uint (tile.x + tile.y * tiles.x) * SCREEN_WORDS;
    ivec2 pixel = probePixel (tile, size);
    float d = texelFetch (depthTex, pixel, 0).x;
    if (d >= 1.0) {
        if (own == 0u) screenProbes [at + 3u] = 0u;
        return;
    }

    vec3 world = worldAt ((vec2 (pixel) + 0.5) / vec2 (size), d);
    vec3 n = normalAt (pixel);

    // the half sphere cut in cells of the same area, a ray somewhere in each
    uint seed = scramble (own + 64u * scramble (uint (tile.x + tile.y * tiles.x) + 65536u * (gi.frame & 1023u)));
    vec2 cell = (vec2 (own % uint (SIDE), own / uint (SIDE)) + vec2 (random (seed), random (seed))) / float (SIDE);
    float across = sqrt (max (1.0 - cell.x * cell.x, 0.0)), phi = 2.0 * PI * cell.y;
    vec3 direction = baseAround (n) * vec3 (across * cos (phi), across * sin (phi), cell.x);

    rays [own] = direction;
    lights [own] = lightAlong (world, n, direction, MARCHED * gi.voxel, STEPS, random (seed), gi.skyLevel);

    memoryBarrierShared ();
    barrier ();

    if (own < 9u) {
        vec3 sum = vec3 (0.0);
        for (int i = 0; i < SIDE * SIDE; i++) sum += lights [i] * harmonicsOf (rays [i]) [own];
        sums [own] = sum * (2.0 * PI / float (SIDE * SIDE));
    }

    memoryBarrierShared ();
    barrier ();

    if (own == 0u) {
        screenProbes [at] = floatBitsToUint (world.x);
        screenProbes [at + 1u] = floatBitsToUint (world.y);
        screenProbes [at + 2u] = floatBitsToUint (world.z);
        screenProbes [at + 3u] = floatBitsToUint (abs (viewDepth (d)));
        screenProbes [at + 4u] = packNormal (n);
    } else if (own <= 14u) {
        uint a = (own - 1u) * 2u, b = a + 1u;
        screenProbes [at + SCREEN_LIGHT + own - 1u] = packHalf2x16 (vec2 (sums [a / 3u] [a % 3u], b < 27u ? sums [b / 3u] [b % 3u] : 0.0));
    }
}
