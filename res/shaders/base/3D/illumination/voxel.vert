#version 450 core

// The vertex shader drawing the 3D shaders in the voxels of the global illumination, from the three sides of a cascade

layout (location = 0) in vec3 inPosition;
layout (location = 1) in vec3 inNormals;
layout (location = 3) in vec2 inUV;

// The camera of a side of a cascade (see VoxelScene)
layout (set = 1, binding = 0) uniform Camera {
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

layout (location = 0) out vec3 outWorld;
layout (location = 1) out vec3 outNormal;
layout (location = 2) out vec2 outUV;
layout (location = 3) flat out uint outMaterial;

void main () {
    Object object = objects [instances [gl_InstanceIndex] >> 2];
    vec4 world = object.model * vec4 (inPosition, 1.0);

    outWorld = world.xyz;
    outNormal = transpose (inverse (mat3 (object.model))) * inNormals;
    outUV = inUV;
    outMaterial = object.material;
    gl_Position = camera.viewProj * world;
}
