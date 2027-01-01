// What the tessellation stages read of the view they draw: the camera of the scene, or the view of a light (BALDER_SHADOW), the
// matrix holding both the view and the projection there

layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
    mat4 prevViewProj;
    uint debugView;
} camera;

#include "../pbr/material.glsl"
#include "relief.glsl"

// The bits of the material word set when the object is outlined, and dimmed, the other bits holding its material
const uint OBJECT_FLAGS = 0xC0000000u;

#ifdef BALDER_SHADOW
// The points a shadow map is thought to have from a side to the other, and those between two points of a triangle cut: coarser
// than what the eye sees
const float VIEW_POINTS = 1024.0;
const float SEGMENT = 10.0;
#else
// The same for the camera: the cuts do not depend on the resolution of the image
const float VIEW_POINTS = 1080.0;
const float SEGMENT = 7.0;
#endif

/**
 * @returns: the size in the world of a point of the view (a pixel) at a place
 * @params:
 *    - at: the place, from the eye for the camera, in the world for a light
 */
float pixelAt (vec3 at) {
#ifdef BALDER_SHADOW
    mat4 m = camera.viewProj;
    vec3 up = vec3 (m [0][1], m [1][1], m [2][1]), deep = vec3 (m [0][3], m [1][3], m [2][3]);
    float away = dot (deep, deep) > 1e-6 ? max (dot (deep, at) + m [3][3], 1e-3) : 1.0;
    return 2.0 * away / (length (up) * VIEW_POINTS);
#else
    float away = abs (camera.proj [2][3]) > 0.5 ? max (length (at), 1e-3) : 1.0;
    return 2.0 * away / (abs (camera.proj [1][1]) * VIEW_POINTS);
#endif
}
