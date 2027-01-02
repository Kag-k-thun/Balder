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

    // The instances of the field of the scene, for the pass merging them
    uint fields;

    // How much the lights changed just before, from 0 to 1: the light gathered before is forgotten sooner
    float changed;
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

#ifdef BRICK_MARKS_ACCESS
// The frames each brick was lit at last, and its light read at last by what the camera sees
struct BrickMarks {
    uint lit;
    uint seen;
};

layout (std430, set = VOXEL_SET, binding = 27) BRICK_MARKS_ACCESS buffer Marks {
    BrickMarks marks [];
};
#endif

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

/**
 * @returns: the axis a direction goes along the most
 */
uint mainAxis (vec3 d) {
    d = abs (d);
    return d.x > d.y ? (d.x > d.z ? 0u : 2u) : (d.y > d.z ? 1u : 2u);
}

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

#ifdef BALDER_FIELDS
#include "fields.glsl"
#else
// The steps of a ray at most, a brick or a voxel each
const int MAX_STEPS = 128;

/**
 * @returns: what a ray hits first among the voxels, stepping over the empty blocks and the empty bricks, from a cascade to the next
 * larger one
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
    uint axis = mainAxis (dir);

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

        // the brick and its block read at once, waiting for one then for the other costing more than the block saves
        uint brick = brickIndex (cascade, v), block = blockIndex (cascade, v), bit = bitIndex (v);
        uvec2 voxels = uvec2 (voxelBits [brick], voxelBits [brick + 1u]), bricks = uvec2 (voxelBits [block], voxelBits [block + 1u]);
        if ((((bit < 32u ? voxels.x : voxels.y) >> (bit & 31u)) & 1u) != 0u) {
            hit.t = t;
            hit.cascade = cascade;
            hit.voxel = v;
            hit.face = axis * 2u + (positive [axis] ? 1u : 0u);
            return hit;
        }

        int side = (voxels.x | voxels.y) != 0u ? 1 : ((bricks.x | bricks.y) != 0u ? BRICK : BLOCK);

        // the sides the ray leaves the block, the brick or the voxel by, a block going on past the sides of its cascade
        ivec3 low = v & ~(side - 1), high = low + side;
        if (side == BLOCK) {
            low = max (low, gi.origins [cascade].xyz);
            high = min (high, gi.origins [cascade].xyz + GRID);
        }

        vec3 leave = (vec3 (mix (low, high, positive)) * size - origin) * inverse;
        axis = leave.x < leave.y ? (leave.x < leave.z ? 0u : 2u) : (leave.y < leave.z ? 1u : 2u);
        t = max (leave [axis], t);

        ivec3 next = clamp (ivec3 (floor ((origin + dir * t) / size)), low, high - 1);
        next [axis] = positive [axis] ? high [axis] : low [axis] - 1;
        v = next;
    }

    return hit;
}
#endif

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
 * Turn a hit toward a side the surface of the voxel is seen from, the one the ray goes against the most, when it has one: the voxels
 * are entered by any of their sides, those of a corner by the edge of the surface
 * @returns: false iif the ray goes against none of them, any of its sides being kept then, rather than one nothing lights: it leaves
 * the surface from behind, or comes from the inside of a solid
 */
bool faceSurface (inout VoxelHit hit, vec3 direction) {
    uint sides = voxelSurfaces [voxelIndex (hit.cascade, hit.voxel)].x >> 24;
    if (((sides >> hit.face) & 1u) != 0u) return true;

    uvec3 faces = uvec3 (0u, 2u, 4u) + uvec3 (greaterThan (direction, vec3 (0.0)));
    vec3 against = abs (direction) * vec3 ((uvec3 (sides) >> faces) & 1u);
    bool isAgainst = against.x + against.y + against.z > 0.0;
    hit.face = isAgainst ? faces [mainAxis (against)] : uint (max (findLSB (sides), 0));
    return isAgainst;
}

/**
 * @returns: what a ray leaving a surface hits first, on a side it is lit: in a corner the ray starts in the voxels of the other
 * surface, which it hits when it goes toward it and leaves otherwise
 * @params:
 *    - origin: where it starts, in world space, off the surface
 */
VoxelHit traceFrom (vec3 origin, vec3 direction) {
    VoxelHit start;
    start.t = 0.0;
    start.cascade = cascadeOf (origin, 0.01);
    if (start.cascade != CASCADES) {
        start.voxel = ivec3 (floor (origin / voxelSize (start.cascade)));
        uint axis = mainAxis (direction);
        start.face = axis * 2u + (direction [axis] > 0.0 ? 1u : 0u);
        if (isSolid (start.cascade, start.voxel)) {
            if (faceSurface (start, direction)) return start;

            // two voxels further, those of a surface being as thick as it
            origin += direction * 2.0 * voxelSize (start.cascade);
        }
    }

    VoxelHit hit = trace (origin, direction, 1e6);
    if (hit.cascade != CASCADES) faceSurface (hit, direction);
    return hit;
}

/**
 * @returns: the light a voxel hit reflects toward where the ray comes from
 */
vec3 lightOf (VoxelHit hit) {
#ifdef MARKS_SEEN
    marks [brickIndex (hit.cascade, hit.voxel) >> 1].seen = gi.frame;
#endif
    return unpackLight (voxelLights [voxelIndex (hit.cascade, hit.voxel) * 6u + hit.face]);
}
