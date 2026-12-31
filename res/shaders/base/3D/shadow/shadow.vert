#version 450 core

// The vertex shader drawing the 3D shaders in the shadow maps, reading the positions only, the first entry of their
// vertices; no fragment shader follows it, a caster being drawn at one level of detail alone

layout (location = 0) in vec3 inPosition;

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

void main () {
    uint word = instances [gl_InstanceIndex];
    gl_Position = camera.viewProj * (objects [word >> 2].model * vec4 (inPosition, 1.0));
}
