#version 450 core
#extension GL_GOOGLE_include_directive : enable

// The voxels of the shaders binding their maps one by one, those of the materials made as graphs (BALDER_GRAPH) taking the colour and the
// light of the graph
#define BALDER_BOUND_MAPS
#define VOXEL_SET 2
#include "../illumination/voxel.glsl"
