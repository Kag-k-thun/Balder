#version 450
#extension GL_EXT_nonuniform_qualifier : require

// The surfaces tessellated of pbr_forward.frag
#define BALDER_RELIEF
#define BALDER_FORWARD
#define LIGHTING_SET 3
#include "pbr.glsl"
