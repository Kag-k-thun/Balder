// A metallic/roughness material (MaterialConfig), laid out as the composition reads it
struct Material {
    vec3 baseColor;
    float metallic;
    vec3 emissive;
    float roughness;
    float specular;
    float occlusion;

    // How far the normal map bends the normals, scaling the slopes it gives them
    float normalStrength;
    float emissiveStrength;

    // The tiling and the offset of the texture coordinates of the maps
    vec2 tiling;
    vec2 offset;

    // What the material gives the parameters of its graph (see SurfaceParameter)
    float parameters [16];

    // The indices of the maps in the images of the scene, 0 for those the material has not and when they are bound
    uint baseColorImage;
    uint metallicRoughnessImage;
    uint normalImage;
    uint occlusionImage;
    uint emissiveImage;
    uint heightImage;

    // How far under the surface the black of the height map is, in world units
    float heightDepth;

    // How much the surface hides what is behind it, from 0 to 1, how it is blended (see BlendMode), and the depth over which it
    // fades in front of what is behind it, in world units, read by the forward pass
    float opacity;
    uint blend;
    float softness;

    // How much of the light reaching the other side of the surface goes through it, 0 for none, and the colour it takes, that
    // of the surface multiplying it
    float translucency;

    // The index of its map, past those above, the vector after it leaving this place
    uint translucencyImage;
    vec3 translucencyColor;

    // In how many pieces the sides of the triangles are cut at most, 1 or less for none, how deep the noise digs in the surface and how
    // far apart its largest cracks are, in world units (see tessel/relief.glsl)
    float tessellation;
    float noiseDepth;
    float noiseSize;
    vec2 pad1;
};

// The materials of the scene, by the index the material word of an object holds
layout (std430, set = 0, binding = 7) readonly buffer Materials {
    Material materials [];
};
