// The light of what the rays of the global illumination miss everything for
// @assume: voxels.glsl is included before

// The prefiltered environment, its levels for a growing roughness (a black cube while none lights the scene)
layout (set = VOXEL_SET, binding = 17) uniform samplerCube prefilteredMap;

/**
 * @returns: the light coming from a direction nothing is in
 * @params:
 *    - level: the level of the environment read, the higher the smoother
 */
vec3 sky (vec3 direction, float level) {
    return gi.lit != 0u ? textureLod (prefilteredMap, direction, level).rgb * gi.environment : gi.ambient;
}
