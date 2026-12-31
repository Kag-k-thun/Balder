#version 450
#extension GL_EXT_nonuniform_qualifier : require

// The forward pass of the materials reading their maps in the images of the scene (see pbr.frag), the lights in the set after
// those images
#define BALDER_FORWARD
#define LIGHTING_SET 3
#include "pbr.glsl"
