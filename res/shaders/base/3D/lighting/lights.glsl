// The lights of a scene and how their light fades, shared by what lights its surfaces (lighting.glsl) and by what lights its voxels (see
// illumination/light.comp)
// @assume: LIGHTING_SET is the descriptor set of the bindings below, the same ones whatever the shader

// A direction light, shining along its direction from infinitely far (DirectionLightContent)
struct DirectionLight {
    // The unit direction the light shines along, in world space
    vec3 direction;

    // The illuminance of a surface facing the light, scaling its colour
    float intensity;

    vec3 color;
    float padd;
};

// The shadow index of a point or a spot light casting no shadow
const uint NO_SHADOW = 0xFFFFFFFFu;

// A point light, shining all around its position up to its range (PointLightContent)
struct PointLight {
    vec3 position;

    // The distance from the light at which its light fades out
    float range;

    vec3 color;

    // The intensity of the light, scaling its colour, the illuminance of a surface facing it at a distance d being
    // divided by d²
    float intensity;

    // The index of the shadow of the light in the local shadows, NO_SHADOW when it casts none
    uint shadow;

    float padd1;
    float padd2;
    float padd3;
};

// A spot light, shining from its position along its direction up to its range, in a cone (SpotLightContent)
struct SpotLight {
    vec3 position;
    float range;

    vec3 direction;
    float intensity;

    vec3 color;

    // The cosines of the angles between the axis of the cone and the edges of its full light and of its light
    float cosInner;
    float cosOuter;

    // The index of the shadow of the light in the local shadows, NO_SHADOW when it casts none
    uint shadow;

    float padd1;
    float padd2;
};

layout (std430, set = LIGHTING_SET, binding = 9) readonly buffer Directions {
    uint nbLights;
    DirectionLight lights[];
} directionLights;

layout (std430, set = LIGHTING_SET, binding = 10) readonly buffer Points {
    uint nbLights;
    PointLight lights[];
} pointLights;

layout (std430, set = LIGHTING_SET, binding = 11) readonly buffer Spots {
    uint nbLights;
    SpotLight lights[];
} spotLights;

/**
 * @returns: the share of the intensity of a point or a spot light reaching a point at a distance, its inverse square
 * windowed to fade out smoothly to 0 at the range of the light
 * @info: the inverse square is 1 / (d² + 1), bounded close to the light (the falloff of Real Shading in Unreal Engine 4)
 * @params:
 *    - d: the distance from the light to the point
 *    - range: the range of the light
 */
float attenuation (float d, float range) {
    float r = d / range;
    float window = clamp (1.0 - r * r * r * r, 0.0, 1.0);

    return window * window / (d * d + 1.0);
}

/**
 * @returns: the share of the light of a spot light reaching a point in the direction of its cone, 1 inside its full
 * light, 0 outside its light, fading out smoothly between them
 * @params:
 *    - light: the spot light
 *    - L: the unit direction from the point to the light
 */
float cone (SpotLight light, vec3 L) {
    return smoothstep (light.cosOuter, light.cosInner, dot (-L, light.direction));
}
