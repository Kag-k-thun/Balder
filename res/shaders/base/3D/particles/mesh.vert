#version 450 core

// The meshes of the particles of a system in the g-buffer, an instance for each place of its ring, those without a particle drawing
// nothing, shaded as the instances of the scene are (see pbr.vert, whose outputs these are)

#define PARTICLES_SET 0
#define PARTICLES_ACCESS readonly
#include "particles.glsl"

layout (location = 0) in vec3 inPosition;
layout (location = 1) in vec3 inNormals;
layout (location = 2) in vec4 inTangents;
layout (location = 3) in vec2 inUV;

layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
    mat4 prevViewProj;
    uint debugView;
} camera;

layout (push_constant) uniform Part {
    // The centre of the mesh, the particle turning about it
    vec4 center;

    // The material of the part of the mesh drawn
    uint material;
} part;

layout (location = 0) out vec3 outNormals;
layout (location = 1) out vec2 outUV;
layout (location = 2) flat out vec2 outFade;
layout (location = 3) flat out uint outMaterial;
layout (location = 4) out vec4 outTangents;
layout (location = 5) out vec4 outCurrent;
layout (location = 6) out vec4 outPrevious;
layout (location = 8) out vec3 outFromEye;

#ifdef BALDER_DEBUG
layout (location = 7) flat out uvec4 outDebug;
#endif

// The facing of the particles turned along the way they go (see ParticleFacing)
const uint VELOCITY = 1u;

/**
 * @returns: the rotation about a unit axis by an angle
 */
mat3 turnAbout (vec3 axis, float angle) {
    float c = cos (angle), s = sin (angle), k = 1.0 - c;
    return mat3 (c + axis.x * axis.x * k, axis.y * axis.x * k + axis.z * s, axis.z * axis.x * k - axis.y * s,
                 axis.x * axis.y * k - axis.z * s, c + axis.y * axis.y * k, axis.z * axis.y * k + axis.x * s,
                 axis.x * axis.z * k + axis.y * s, axis.y * axis.z * k - axis.x * s, c + axis.z * axis.z * k);
}

/**
 * @returns: how the mesh of a particle is turned: about an axis of its own, or its y axis along the way it goes
 */
mat3 turnOf (Particle p) {
    float speed = length (p.velocity);
    if (system.kinds.z == VELOCITY && speed > 1e-6) {
        vec3 y = p.velocity / speed;
        vec3 x = normalize (cross (abs (y.y) < 0.99 ? vec3 (0.0, 1.0, 0.0) : vec3 (1.0, 0.0, 0.0), y));
        return mat3 (x, y, cross (x, y)) * turnAbout (vec3 (0.0, 1.0, 0.0), p.rotation);
    }

    float y = randomOf (p.seed, 11u) * 2.0 - 1.0, a = randomOf (p.seed, 12u) * 6.2831853;
    float r = sqrt (max (1.0 - y * y, 0.0));
    return turnAbout (vec3 (r * cos (a), y, r * sin (a)), p.rotation);
}

void main () {
    Particle p = particles [placeOf (uint (gl_InstanceIndex))];
    float at = p.life > 0.0 ? p.age / p.life : 1.0;
    float size = p.size * sizeAt (at);

    outUV = inUV;
    outFade = vec2 (1.0, 0.0);
    outMaterial = part.material;
#ifdef BALDER_DEBUG
    outDebug = uvec4 (camera.debugView, uint (gl_InstanceIndex), 0xffffffffu, 0u);
#endif

    if (!isThere (p) || size <= 0.0) {
        outNormals = outFromEye = vec3 (0.0);
        outTangents = outCurrent = outPrevious = vec4 (0.0);
        gl_Position = vec4 (0.0, 0.0, 0.0, 1.0);
        return;
    }

    mat3 turn = turnOf (p);
    bool follows = (system.kinds.y & FOLLOWS) != 0u;

    // a system left where it is keeps the scale of its node, not the way it is turned
    vec3 offset = turn * (inPosition - part.center.xyz) * size * (follows ? 1.0 : system.sheet.w);
    vec3 position = p.position + offset;
    vec3 previous = ((system.kinds.y & STILL) != 0u ? p.position : p.previous) + offset;
    outNormals = turn * inNormals;
    outTangents = vec4 (turn * inTangents.xyz, inTangents.w);
    if (follows) {
        position = (system.world * vec4 (position, 1.0)).xyz;
        previous = (system.worldBefore * vec4 (previous, 1.0)).xyz;
        outNormals = transpose (mat3 (system.worldInverse)) * outNormals;
        outTangents.xyz = mat3 (system.world) * outTangents.xyz;
    }

    outCurrent = camera.viewProj * vec4 (position, 1.0);
    outPrevious = camera.prevViewProj * vec4 (previous, 1.0);
    outFromEye = position - camera.eyePos;
    gl_Position = camera.proj * camera.view * vec4 (position, 1.0);
}
