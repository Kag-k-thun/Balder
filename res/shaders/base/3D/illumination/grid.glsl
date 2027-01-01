// The layout of the voxels of the global illumination, shared by the passes drawing them and those reading them: a clipmap of cascades
// around the camera, each of GRID voxels on a side, twice as large as those of the cascade before it (see Clipmap)

// The number of cascades, and of voxels on a side of each
const uint CASCADES = 4u;
const int GRID = 64;

// The voxels on a side of a brick, whose occupancy is two words
const int BRICK = 4;
const int BRICKS = GRID / BRICK;
const uint BRICK_COUNT = uint (BRICKS * BRICKS * BRICKS);
const uint VOXEL_COUNT = uint (GRID * GRID * GRID);

/**
 * @returns: an unbounded colour in a word, 9 bits by part and a shared exponent
 */
uint packLight (vec3 c) {
    c = clamp (c, vec3 (0.0), vec3 (65408.0));
    float top = max (max (c.r, c.g), max (c.b, 1.52587890625e-5));
    int e = max (-16, int (floor (log2 (top)))) + 16;
    float scale = exp2 (float (e - 24));
    if (uint (top / scale + 0.5) == 512u) {
        e += 1;
        scale *= 2.0;
    }

    uvec3 m = uvec3 (c / scale + 0.5);
    return m.r | (m.g << 9) | (m.b << 18) | (uint (e) << 27);
}

/**
 * @returns: the colour packLight packed
 */
vec3 unpackLight (uint v) {
    return vec3 (v & 511u, (v >> 9) & 511u, (v >> 18) & 511u) * exp2 (float (v >> 27) - 24.0);
}

/**
 * @returns: the place of the two words of the brick holding a voxel
 */
uint brickIndex (uint cascade, ivec3 v) {
    uvec3 b = (uvec3 (v) & uint (GRID - 1)) >> 2;
    return 2u * (cascade * BRICK_COUNT + b.x + b.y * uint (BRICKS) + b.z * uint (BRICKS * BRICKS));
}

/**
 * @returns: the place of a voxel among the 64 bits of its brick
 */
uint bitIndex (ivec3 v) {
    uvec3 b = uvec3 (v) & 3u;
    return b.x + b.y * 4u + b.z * 16u;
}

/**
 * @returns: the place of a voxel in the buffers holding something for each, those of a brick together
 */
uint voxelIndex (uint cascade, ivec3 v) {
    return brickIndex (cascade, v) * 32u + bitIndex (v);
}
