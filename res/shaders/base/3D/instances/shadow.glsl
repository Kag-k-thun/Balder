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

#ifdef BALDER_TESSEL
layout (location = 1) in vec3 inNormals;
layout (location = 2) in vec4 inTangents;
layout (location = 3) in vec2 inUV;

layout (push_constant) uniform Part {
    // The material of the part of the mesh drawn
    uint material;
} part;

// What the tessellation stages read (see tessel/control.glsl)
layout (location = 0) out vec3 outAt;
layout (location = 1) out vec2 outUV;
layout (location = 2) out float outDensity;
layout (location = 3) out vec3 outDirection;
layout (location = 4) out vec3 outRest;
layout (location = 5) flat out uint outMaterial;
layout (location = 6) flat out uint outSeams;
#endif

#ifdef BALDER_CUT
layout (location = 3) in vec2 inUV;
layout (location = 0) out vec2 outUV;
#endif

void main () {
    uvec2 seen = visible [gl_InstanceIndex];
    uint index = seen.x & PLACE_MASK;
    Place p = placeAt (index, field.clock.x, false);
    Sway sway;
    vec3 at = pointOf (index, p, seen.y, inPosition, false, sway);
    gl_Position = camera.viewProj * vec4 (at, 1.0);

#ifdef BALDER_TESSEL
    mat3 linear = mat3 (field.world);
    outAt = at;
    outUV = inUV;
    outDensity = length (linear * turned (p.turn, inTangents.xyz)) * p.scale;
    outDirection = normalize (transpose (inverse (linear)) * turned (p.turn, reliefDirection (inNormals, inTangents)));
    outRest = restOf (index, inPosition, p.scale);
    outMaterial = part.material;
    outSeams = reliefSeams (inTangents);
#endif

#ifdef BALDER_CUT
    outUV = inUV;
#endif
}
