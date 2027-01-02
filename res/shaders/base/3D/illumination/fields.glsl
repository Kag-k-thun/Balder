// The distances to the surfaces of a scene, and the rays going through them: the field of the whole scene around the camera, a cascade of
// GRID texels on a side after the other along z, each one where the cascade of the voxels is (see DistanceFields)
// @assume: voxels.glsl includes it, in place of the rays going from a voxel to the next (BALDER_FIELDS)

// How far the field tells, in voxels of the cascade
const float FIELD_REACH = 8.0;

layout (set = VOXEL_SET, binding = 26) uniform sampler3D fieldTex;

/**
 * @returns: the distance to the closest surface, in voxels of a cascade
 * @params:
 *    - local: the place, in voxels from the lowest one of the cascade, half a voxel inside it at least
 */
float fieldAt (uint cascade, vec3 local) {
    return textureLod (fieldTex, vec3 (local.xy, local.z + float (cascade) * float (GRID)) / vec3 (GRID, GRID, GRID * int (CASCADES)), 0.0).r * FIELD_REACH;
}

/**
 * @returns: true iif the field of a cascade is known at a place, in voxels from its lowest one
 */
bool isKnown (vec3 local) {
    return all (greaterThanEqual (local, vec3 (0.5))) && all (lessThanEqual (local, vec3 (float (GRID) - 0.5)));
}

// The distance at which a surface is hit, in voxels: the walls thinner than a voxel have no texel inside them
const float FIELD_HIT = 0.5;

// The steps of a ray at most
const int FIELD_STEPS = 64;

/**
 * Find the voxel of the surface a ray reached, the one next to it along the ray or around it
 * @returns: false iif there is none, the thing there being in no voxel
 */
bool findVoxel (uint cascade, vec3 place, vec3 dir, inout ivec3 v) {
    for (int i = 0; i < 4; i++) {
        v = ivec3 (floor (place + dir * 0.5 * float (i)));
        if (holds (cascade, v) && isSolid (cascade, v)) return true;
    }

    ivec3 at = ivec3 (floor (place + dir * 0.5));
    for (int f = 0; f < 6; f++) {
        v = at + ivec3 (FACES [f]);
        if (holds (cascade, v) && isSolid (cascade, v)) return true;
    }

    return false;
}

/**
 * @returns: the face a surface is hit by, the one it is turned to by the slope of the field, or the one behind it when the ray comes from
 * there
 */
uint faceAt (uint cascade, vec3 local, vec3 direction) {
    vec3 low = clamp (local - 1.0, vec3 (0.5), vec3 (float (GRID) - 0.5)), high = clamp (local + 1.0, vec3 (0.5), vec3 (float (GRID) - 0.5));
    vec3 slope = vec3 (
        fieldAt (cascade, vec3 (high.x, local.yz)) - fieldAt (cascade, vec3 (low.x, local.yz)),
        fieldAt (cascade, vec3 (local.x, high.y, local.z)) - fieldAt (cascade, vec3 (local.x, low.y, local.z)),
        fieldAt (cascade, vec3 (local.xy, high.z)) - fieldAt (cascade, vec3 (local.xy, low.z))
    );
    if (dot (slope, direction) > 0.0) slope = -slope;

    uint axis = mainAxis (slope);
    return axis * 2u + (slope [axis] > 0.0 ? 0u : 1u);
}

/**
 * @returns: what a ray hits first, going as far as no surface is at each step, from a cascade to the next larger one
 * @params:
 *    - origin: where it starts, in world space, off the surface it leaves
 *    - direction: its unit direction
 *    - far: how far it goes, in world units
 */
VoxelHit trace (vec3 origin, vec3 direction, float far) {
    VoxelHit hit;
    hit.t = far;
    hit.cascade = CASCADES;
    hit.voxel = ivec3 (0);
    hit.face = 0u;

    uint cascade = cascadeOf (origin, 0.5);
    if (cascade == CASCADES) return hit;

    float size = voxelSize (cascade), t = 0.0;

    // a ray starts close to the surface it leaves, which it does not hit while it goes away from it
    bool isLeaving = true;
    float before = -1e30;
    for (int i = 0; i < FIELD_STEPS && t < far; i++) {
        vec3 place = (origin + direction * t) / size;
        vec3 local = place - vec3 (gi.origins [cascade].xyz);
        if (!isKnown (local)) {
            cascade++;
            if (cascade == CASCADES) return hit;

            size *= 2.0;
            before *= 0.5;
            continue;
        }

        float d = fieldAt (cascade, local);
        isLeaving = isLeaving && d < FIELD_HIT && d >= before;
        before = d;
        if (d < FIELD_HIT && !isLeaving) {
            ivec3 v;
            if (findVoxel (cascade, place, direction, v)) {
                hit.t = t;
                hit.cascade = cascade;
                hit.voxel = v;
                hit.face = faceAt (cascade, local, direction);
                return hit;
            }
        }

        t += max (d, FIELD_HIT) * size;
    }

    return hit;
}
