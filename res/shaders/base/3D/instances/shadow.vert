#version 450 core

// The instances of a field in a cascade of the shadow map, those the pass before found (scatter.comp); the shader of the
// materials cut out reads the maps too (BALDER_CUT, compiled by shadow_cut.vert)

#include "shadow.glsl"
