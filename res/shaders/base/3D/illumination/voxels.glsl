// The voxels of a scene and the rays going through them, shared by the passes of the global illumination (see
// balder::scene::utils::illumination)
// @assume: VOXEL_SET is the descriptor set of the bindings, the same ones whatever the shader

#include "grid.glsl"

// The global illumination of a frame (IlluminationParams)
layout (std140, set = VOXEL_SET, binding = 0) uniform Illumination {
    // .xyz: the lowest voxel of each cascade, in voxels of the cascade from the origin of the world, .w: 1 when the frame draws the
    // voxels of the cascade again
    ivec4 origins [CASCADES];

    // The light missing every surface while no environment lights the scene
    vec3 ambient;

    // The side of a voxel of the first cascade, in world units
    float voxel;

    // The scale of the light of the environment, and 1 when it lights the scene
    float environment;
    uint lit;

    // The frames drawn
    uint frame;

    // 1 when the frame forgets what the frames before it gathered
    uint reset;

    // The scale of the light bounced
    float intensity;

    // The number of probes traced by a frame
    uint probes;

    // The level of the environment the rays missing every surface read
    float skyLevel;

    // 1 when the probes of the screen gather the light, 0 for the probes of the world alone
    uint screen;

    // The position of the camera
    vec3 eye;
} gi;

// The occupancy of the bricks, two words each, a bit by voxel
layout (std430, set = VOXEL_SET, binding = 1) VOXEL_BITS_ACCESS buffer VoxelBits {
    uint voxelBits [];
};

// The surface of each voxel: its base colour and the sides it is seen from above it, a bit by face, then the light it emits (see
// packLight)
#ifndef VOXEL_SURFACE_ACCESS
#define VOXEL_SURFACE_ACCESS readonly
#endif
layout (std430, set = VOXEL_SET, binding = 2) VOXEL_SURFACE_ACCESS buffer VoxelSurfaces {
    uvec2 voxelSurfaces [];
};

// The light each of the six faces of each voxel reflects (see packLight)
layout (std430, set = VOXEL_SET, binding = 3) VOXEL_LIGHT_ACCESS buffer VoxelLights {
    uint voxelLights [];
};

/**
 * @returns: the side of a voxel of a cascade, in world units
 */
float voxelSize (uint cascade) {
    return gi.voxel * float (1u << cascade);
}

/**
 * @returns: true iif a cascade holds a voxel
 */
bool holds (uint cascade, ivec3 v) {
    ivec3 local = v - gi.origins [cascade].xyz;
    return all (greaterThanEqual (local, ivec3 (0))) && all (lessThan (local, ivec3 (GRID)));
}

/**
 * @returns: the first cascade holding a point at least a margin of voxels inside it, CASCADES when none does
 */
uint cascadeOf (vec3 world, float margin) {
    for (uint c = 0u; c < CASCADES; c++) {
        vec3 local = world / voxelSize (c) - vec3 (gi.origins [c].xyz);
        if (all (greaterThanEqual (local, vec3 (margin))) && all (lessThanEqual (local, vec3 (float (GRID) - margin)))) return c;
    }

    return CASCADES;
}

/**
 * @returns: true iif a surface crosses a voxel
 */
bool isSolid (uint cascade, ivec3 v) {
    uint bit = bitIndex (v);
    return (voxelBits [brickIndex (cascade, v) + (bit >> 5)] & (1u << (bit & 31u))) != 0u;
}

// The face of a voxel a direction leaves it by is 2 * axis, 1 more toward the negative side
const vec3 FACES [6] = vec3 [6] (vec3 (1, 0, 0), vec3 (-1, 0, 0), vec3 (0, 1, 0), vec3 (0, -1, 0), vec3 (0, 0, 1), vec3 (0, 0, -1));

// What a ray hits
struct VoxelHit {
    // The distance along the ray, the farthest one searched when it hits nothing
    float t;

    // The voxel hit and its cascade, CASCADES when nothing is hit
    uint cascade;
    ivec3 voxel;

    // The face it is hit by
    uint face;
};

// The steps of a ray at most, a brick or a voxel each
const int MAX_STEPS = 128;

/**
 * @returns: what a ray hits first among the voxels, stepping over the empty bricks, from a cascade to the next larger one
 * @params:
 *    - origin: where it starts, in world space, out of the voxel of the surface it leaves
 *    - direction: its unit direction
 *    - far: how far it goes, in world units
 */
VoxelHit trace (vec3 origin, vec3 direction, float far) {
    VoxelHit hit;
    hit.t = far;
    hit.cascade = CASCADES;
    hit.voxel = ivec3 (0);
    hit.face = 0u;

    vec3 dir = mix (direction, vec3 (1e-6), lessThan (abs (direction), vec3 (1e-6)));
    vec3 inverse = 1.0 / dir;
    bvec3 positive = greaterThan (dir, vec3 (0.0));

    uint cascade = cascadeOf (origin, 0.01);
    if (cascade == CASCADES) return hit;

    float size = voxelSize (cascade);
    float t = 0.0;
    uint axis = abs (dir.x) > abs (dir.y) ? (abs (dir.x) > abs (dir.z) ? 0u : 2u) : (abs (dir.y) > abs (dir.z) ? 1u : 2u);

    // the voxel the ray is in, followed by whole steps rather than found from its place, whose rounding would miss some
    ivec3 v = ivec3 (floor (origin / size));
    for (int i = 0; i < MAX_STEPS && t < far; i++) {
        if (!holds (cascade, v)) {
            cascade++;
            if (cascade == CASCADES) return hit;

            size *= 2.0;
            v = ivec3 (floor ((origin + dir * t) / size + (1e-3 * vec3 (sign (dir)))));
            if (!holds (cascade, v)) return hit;
        }

        uint brick = brickIndex (cascade, v);
        uint low = voxelBits [brick], high = voxelBits [brick + 1u];
        bool empty = (low | high) == 0u;
        if (!empty) {
            uint bit = bitIndex (v);
            if ((((bit < 32u ? low : high) >> (bit & 31u)) & 1u) != 0u) {
                hit.t = t;
                hit.cascade = cascade;
                hit.voxel = v;
                hit.face = axis * 2u + (positive [axis] ? 1u : 0u);
                return hit;
            }
        }

        // the sides the ray leaves the brick, or the voxel, by
        ivec3 low3 = empty ? (v & ~3) : v;
        int side = empty ? BRICK : 1;
        vec3 edge = vec3 (low3 + mix (ivec3 (0), ivec3 (side), positive)) * size;
        vec3 leave = (edge - origin) * inverse;
        axis = leave.x < leave.y ? (leave.x < leave.z ? 0u : 2u) : (leave.y < leave.z ? 1u : 2u);
        t = max (leave [axis], t);

        ivec3 next = ivec3 (floor ((origin + dir * t) / size));
        next = clamp (next, low3, low3 + side - 1);
        next [axis] = positive [axis] ? low3 [axis] + side : low3 [axis] - 1;
        v = next;
    }

    return hit;
}

/**
 * @returns: true iif nothing is between two points
 */
bool isFree (vec3 origin, vec3 direction, float far) {
    return trace (origin, direction, far).cascade == CASCADES;
}

/**
 * @returns: true iif a voxel is hit from behind its surface, from the inside of a solid
 */
bool isBehind (VoxelHit hit) {
    return ((voxelSurfaces [voxelIndex (hit.cascade, hit.voxel)].x >> (24u + hit.face)) & 1u) == 0u;
}

/**
 * @returns: the light a voxel hit reflects toward where the ray comes from
 */
vec3 lightOf (VoxelHit hit) {
    return unpackLight (voxelLights [voxelIndex (hit.cascade, hit.voxel) * 6u + hit.face]);
}
