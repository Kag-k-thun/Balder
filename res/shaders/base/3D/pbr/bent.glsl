// What the maps or the graph of a material give at a fragment, and the normals bent by a normal map
// @assume: inNormals and inTangents are the normal and the tangent of the fragment in world space

// What a material writes in the g-buffer, the factors of the material multiplying it in the composition but its normal
struct Surface {
    vec3 baseColor;

    // How much the surface hides what is behind it, read by the forward pass only
    float opacity;
    float occlusion;
    float metallic;
    float roughness;
    vec3 emissive;

    // How much of the light behind the surface goes through it, multiplying the factor of the material
    float translucency;

    // In world space
    vec3 normal;
};

/**
 * @returns: the normal of the surface at the fragment, its interpolated normal bent by a texel of a normal map, its slopes
 * scaled by a strength
 * @info: the tangent space is the tangent, along the growing u, the bitangent, along the growing v, which runs down the
 * images (the texture coordinates of the meshes start at the top left), and the normal; the normal maps point their y up
 * the images (as glTF and OpenGL read them), against the bitangent; the handedness flips the bitangent where the
 * texture is mirrored
 */
vec3 bentNormal (vec3 texel, float strength) {
    vec3 N = normalize (inNormals);

    // the tangent made perpendicular to the interpolated normal; none where the texture coordinates are degenerate
    vec3 T = inTangents.xyz - N * dot (N, inTangents.xyz);
    if (dot (T, T) < 1e-12 || any (isnan (T))) {
        return N;
    }

    T = normalize (T);
    vec3 B = cross (N, T) * (inTangents.w < 0.0 ? -1.0 : 1.0);

    vec3 m = texel * 2.0 - 1.0;
    m.xy *= strength;
    return normalize (T * m.x - B * m.y + N * m.z);
}
