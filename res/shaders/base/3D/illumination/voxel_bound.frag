#version 450 core
#extension GL_GOOGLE_include_directive : enable

// The voxels of the shaders binding their maps one by one
#define BALDER_BOUND_MAPS
#define VOXEL_SET 2
#include "voxel.glsl"
