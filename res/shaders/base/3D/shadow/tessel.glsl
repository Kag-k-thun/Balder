// The vertices of the surfaces tessellated in the shadow maps, compiled by shadow_tessel.vert and by shadow_skin_tessel.vert for the
// skinned ones (BALDER_SKINNED), moved by the stages after (see tessel/evaluation.glsl) as pbr_tessel.vert has them moved in the
// g-buffer

layout (location = 0) in vec3 inPosition;
layout (location = 1) in vec3 inNormals;
layout (location = 2) in vec4 inTangents;
layout (location = 3) in vec2 inUV;

// The camera of a view of a shadow map, its projection holding the view of the light
layout(set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
} camera;

// The data of an object, in the slot given by the words of its instances (see the draws of IndexedMesh3D)
struct Object {
    mat4 model;
    float fade;
    uint material;
    vec4 boxCenter;
    vec4 boxExtent;
    mat4 previousModel;
};

layout (std430, set = 0, binding = 0) readonly buffer Objects {
    Object objects [];
};

// The word of each instance drawn: the slot of its object above the two low bits
layout (std430, set = 0, binding = 1) readonly buffer Instances {
    uint instances [];
};

#include "../tessel/direction.glsl"

layout (location = 0) out vec3 outAt;
layout (location = 1) out vec2 outUV;
layout (location = 2) out float outDensity;
layout (location = 3) out vec3 outDirection;
layout (location = 4) out vec3 outRest;
layout (location = 5) flat out uint outMaterial;
layout (location = 6) flat out uint outSeams;

void main () {
    Object object = objects [instances [gl_InstanceIndex] >> 2];
    mat3 linear = mat3 (object.model);
    outAt = (object.model * vec4 (inPosition, 1.0)).xyz;
    outUV = inUV;
    outDensity = length (linear * inTangents.xyz);
    outDirection = normalize (transpose (inverse (linear)) * reliefDirection (inNormals, inTangents));
    outMaterial = object.material;
    outSeams = reliefSeams (inTangents);
#ifdef BALDER_SKINNED
    outRest = vec3 (inUV, 0.0);
#else
    outRest = inPosition * vec3 (length (linear [0]), length (linear [1]), length (linear [2]));
#endif
}
