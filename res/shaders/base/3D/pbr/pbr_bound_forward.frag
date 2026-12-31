#version 450

// The forward pass of the materials binding their maps one by one (see pbr_bound.frag)
#define BALDER_BOUND_MAPS
#define BALDER_FORWARD
#define LIGHTING_SET 2
#include "pbr.glsl"
