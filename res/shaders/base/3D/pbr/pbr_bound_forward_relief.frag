#version 450

// The surfaces tessellated of pbr_bound_forward.frag
#define BALDER_RELIEF
#define BALDER_BOUND_MAPS
#define BALDER_FORWARD
#define LIGHTING_SET 2
#include "pbr.glsl"
