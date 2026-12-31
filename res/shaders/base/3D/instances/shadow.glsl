#define INSTANCES_SET 0
#define VISIBLE_ACCESS readonly
#include "instances.glsl"

layout (location = 0) in vec3 inPosition;

// The camera of a view of a shadow map, its projection holding the view of the light
layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
} camera;

#ifdef BALDER_CUT
layout (location = 3) in vec2 inUV;
layout (location = 0) out vec2 outUV;
#endif

void main () {
    uint index = visible [gl_InstanceIndex] & PLACE_MASK;
    gl_Position = camera.viewProj * vec4 (pointOf (index, inPosition, false), 1.0);

#ifdef BALDER_CUT
    outUV = inUV;
#endif
}
