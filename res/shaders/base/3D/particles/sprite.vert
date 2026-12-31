#version 450 core

// The images of the particles of a system in the forward pass, a square of two triangles for each place which may hold one, from
// the oldest to the newest, those without a particle drawing nothing

#define PARTICLES_SET 0
#define PARTICLES_ACCESS readonly
#include "particles.glsl"

layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
} camera;

// Where the vertex is in the image shown and in the next one of the sheet
layout (location = 0) out vec2 outUV;
layout (location = 1) out vec2 outNextUV;

// How far from an image to the next, and where the vertex is in the square, from -1 to 1
layout (location = 2) out vec3 outCornerMix;
layout (location = 3) flat out vec4 outColor;

// The position in world space, from the eye
layout (location = 4) out vec3 outFromEye;

// The sides of the square, for a light to shade it as a ball
layout (location = 5) flat out vec3 outRight;
layout (location = 6) flat out vec3 outUp;

// The facings (see ParticleFacing)
const uint VELOCITY = 1u;
const uint GROUND = 2u;

const vec2 corners [6] = vec2 [6] (vec2 (-1.0, -1.0), vec2 (1.0, -1.0), vec2 (1.0, 1.0), vec2 (-1.0, -1.0), vec2 (1.0, 1.0),
                                   vec2 (-1.0, 1.0));

/**
 * @returns: a vector normalized, another one when it has no length
 */
vec3 along (vec3 v, vec3 otherwise) {
    float len = length (v);
    return len > 1e-6 ? v / len : otherwise;
}

/**
 * @returns: where a corner is in an image of the sheet, from its top left
 */
vec2 inSheet (float image, vec2 corner) {
    vec2 grid = system.sheet.xy;
    vec2 cell = vec2 (mod (image, grid.x), mod (floor (image / grid.x), grid.y));
    return (cell + vec2 (corner.x, -corner.y) * 0.5 + 0.5) / grid;
}

void main () {
    Particle p = particles [placeOf (uint (gl_VertexIndex) / 6u)];
    vec2 corner = corners [gl_VertexIndex % 6];

    float part = p.life > 0.0 ? p.age / p.life : 1.0;
    vec4 color = colorAt (part);
    float side = 0.5 * p.size * sizeAt (part) * system.sheet.w;
    outUV = outNextUV = vec2 (0.0);
    outCornerMix = vec3 (corner, 0.0);
    outColor = color;
    outFromEye = outRight = outUp = vec3 (0.0);
    if (!isThere (p) || side <= 0.0 || color.a <= 0.0) {
        gl_Position = vec4 (0.0, 0.0, 0.0, 1.0);
        return;
    }

    vec3 center = p.position, velocity = p.velocity;
    if ((system.kinds.y & FOLLOWS) != 0u) {
        center = (system.world * vec4 (center, 1.0)).xyz;
        velocity = mat3 (system.world) * velocity;
    }

    vec3 toEye = along (camera.eyePos - center, vec3 (0.0, 0.0, 1.0));
    vec3 right, up;
    float longer = 0.0;
    if (system.kinds.z == GROUND) {
        right = vec3 (1.0, 0.0, 0.0);
        up = vec3 (0.0, 0.0, -1.0);
    } else {
        // the sides of the view, so that the image stands upright on the screen
        mat3 view = transpose (mat3 (camera.view));
        up = view [1];
        right = along (cross (up, toEye), view [0]);
        up = cross (toEye, right);
    }

    if (system.kinds.z == VELOCITY) {
        // seen from the side: what the speed is toward the eye does not lengthen it
        vec3 across = velocity - toEye * dot (velocity, toEye);
        up = along (across, up);
        right = cross (up, toEye);
        longer = 0.5 * length (across) * system.spinAngleStretch.w;
    } else {
        float c = cos (p.rotation), s = sin (p.rotation);
        vec3 turned = right * c + up * s;
        up = up * c - right * s;
        right = turned;
    }

    vec3 position = center + right * corner.x * side + up * corner.y * (side + longer);
    outFromEye = position - camera.eyePos;
    outRight = right;
    outUp = up;

    float images = system.sheet.x * system.sheet.y;
    float at = system.sheet.z > 0.0 ? p.age * system.sheet.z : part * (images - 1.0);
    if ((system.kinds.y & ANY_IMAGE) != 0u) at += floor (randomOf (p.seed, 10u) * images);
    outUV = inSheet (floor (at), corner);
    outNextUV = inSheet (floor (at) + 1.0, corner);
    outCornerMix.z = images > 1.0 ? fract (at) : 0.0;

    gl_Position = camera.proj * camera.view * vec4 (position, 1.0);
}
