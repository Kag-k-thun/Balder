#version 450 core

// The images of the particles, laid over what is behind them: the light they give times what they hide, and in alpha what they
// hide, nothing for those only adding their light

#define PARTICLES_SET 0
#define PARTICLES_ACCESS readonly
#include "particles.glsl"

#define LIGHTING_SET 2
#include "../lighting/lighting.glsl"

layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
} camera;

// The depth of the g-buffer, what the particles are behind
layout (set = LIGHTING_SET, binding = 3) uniform sampler2D sceneDepth;

// The image of the particles, or the sheet holding their images, white without one
layout (set = 0, binding = 2) uniform sampler2D image;

layout (location = 0) in vec2 inUV;
layout (location = 1) in vec2 inNextUV;
layout (location = 2) in vec3 inCornerMix;
layout (location = 3) flat in vec4 inColor;
layout (location = 4) in vec3 inFromEye;
layout (location = 5) flat in vec3 inRight;
layout (location = 6) flat in vec3 inUp;

layout (location = 0) out vec4 radiance;

// The blend of the particles only adding their light (see ParticleBlend)
const uint ADDITIVE = 1u;

/**
 * @returns: the depth in the view of the camera of a point, from its depth
 */
float viewDepth (float d) {
    mat4 p = camera.proj;
    return (p [3][2] - d * p [3][3]) / (d * p [2][3] - p [2][2]);
}

/**
 * @returns: the light of the scene a particle sends to the eye, shaded as a ball
 */
vec3 shaded (vec3 color) {
    vec2 c = inCornerMix.xy;
    vec3 position = inFromEye + camera.eyePos;

    LitSurface s;
    s.V = normalize (-inFromEye);
    s.N = normalize (inRight * c.x + inUp * c.y + s.V * sqrt (max (1.0 - dot (c, c), 0.05)));
    s.diffuse = color;
    s.F0 = vec3 (0.0);
    s.roughness = 1.0;
    s.through = 0u;

    hold (s);
    vec3 lit = shadeDirections (s, position, shadeIndirect (s, 1.0));
    for (uint i = 0u; i < pointLights.nbLights; i++) lit += shadePoint (s, position, i);
    for (uint i = 0u; i < spotLights.nbLights; i++) lit += shadeSpot (s, position, i);
    return lit;
}

void main () {
    // the depth of the scene hides the particles, the forward pass having none of its own
    float behind = texelFetch (sceneDepth, ivec2 (gl_FragCoord.xy), 0).x;
    if (gl_FragCoord.z >= behind) discard;

    vec4 texel = texture (image, inUV);
    if (inCornerMix.z > 0.0) texel = mix (texel, texture (image, inNextUV), inCornerMix.z);

    // a soft disc without an image
    if ((system.kinds.y & HAS_IMAGE) == 0u) {
        float r = clamp (1.0 - length (inCornerMix.xy), 0.0, 1.0);
        texel.a = r * r * (3.0 - 2.0 * r);
    }

    float opacity = texel.a * inColor.a;
    if (system.hitsLook.z > 0.0 && behind < 1.0) {
        opacity *= clamp (abs (viewDepth (behind) - viewDepth (gl_FragCoord.z)) / system.hitsLook.z, 0.0, 1.0);
    }

    if (opacity <= 0.0) discard;

    vec3 color = texel.rgb * inColor.rgb;
    if ((system.kinds.y & LIT) != 0u) color = shaded (color);
    radiance = vec4 (color * system.hitsLook.w * opacity, system.kinds.w == ADDITIVE ? 0.0 : opacity);
}
