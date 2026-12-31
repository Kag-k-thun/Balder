#version 450
#extension GL_EXT_nonuniform_qualifier : require

// The materials cut out by the alpha of their base colour, both their faces drawn
#define BALDER_CUT
#include "pbr.glsl"
