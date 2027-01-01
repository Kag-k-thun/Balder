#version 450 core
#extension GL_GOOGLE_include_directive : enable
#extension GL_EXT_nonuniform_qualifier : require

// The voxels, the maps of the materials read in the images of the scene
#define VOXEL_SET 3
#include "voxel.glsl"
