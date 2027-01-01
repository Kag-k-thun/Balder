// The light of the probes as the composition reads it: the one of the sky apart from the one of the surfaces
// @assume: probes.glsl and sky.glsl are included before

// The irradiance of the environment divided by PI (a black cube while none lights the scene)
layout (set = VOXEL_SET, binding = 16) uniform samplerCube irradianceMap;

/**
 * @returns: the light a white surface facing a direction reflects, when nothing hides the sky
 */
vec3 skyAround (vec3 n) {
    return gi.lit != 0u ? textureLod (irradianceMap, n, 0.0).rgb * gi.environment : gi.ambient;
}

/**
 * @returns: the light coming around a direction without the one of the sky, which the composition reads in the prefiltered environment,
 * sharper than the probes, and the share of the sky seen
 */
vec4 apart (Light l, vec3 r) {
    float seen = skyOf (l, r);
    return vec4 (max (diffuseOf (l, r) - seen * skyAround (r), vec3 (0.0)) * gi.intensity, seen);
}
