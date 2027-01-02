// The voxels the triangles cross, compiled by voxel.frag and, the maps of the materials not being in one array, by pbr_bound_voxel.frag
// (BALDER_BOUND_MAPS), which takes their base colour for the one of their maps
// @info: the pass has no colour; its depth hides nothing, a shader storing in a buffer being run before the depth is tested

#include "grid.glsl"

layout (location = 0) in vec3 inWorld;
layout (location = 1) in vec3 inNormal;
layout (location = 2) in vec2 inUV;
layout (location = 3) flat in uint inMaterial;

// The camera of a side of a cascade: in place of the eye, the lowest voxel of the cascade, in place of the exposure, the side of its
// voxels, and in place of the debug view, the cascade, and its side above the two low bits
layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 origin;
    float size;
    mat4 prevViewProj;
    uint side;

#ifdef BALDER_GRAPH
    // The time, always the start: the voxels are those of the things staying still
    float time;
#endif
} camera;

#include "../pbr/material.glsl"

#ifdef BALDER_GRAPH
// The surface of the graph, seen from in front of it, without a tangent: its colour and its light alone are kept
#define inNormals inNormal
#define inFromEye (-inNormal)
const vec4 inTangents = vec4 (0.0);
vec3 inPosition = inWorld;

#include "../pbr/maps.glsl"
#include "../pbr/bent.glsl"
#include "../pbr/graph.glsl"
#endif

#ifndef BALDER_BOUND_MAPS
// The images of the materials of the scene (see ImageTable), the index 0 being no image
layout (set = 2, binding = 0) uniform sampler2D images [4096];
#endif

layout (std430, set = VOXEL_SET, binding = 0) buffer VoxelBits {
    uint voxelBits [];
};

layout (std430, set = VOXEL_SET, binding = 1) buffer VoxelSurfaces {
    uvec2 voxelSurfaces [];
};

// The flags of the material word of an object (see pbr.glsl)
const uint OBJECT_FLAGS = 0xC0000000u;

// How much a normal goes along an axis at least for the side of the voxel there to be one of the surface
const float SIDE_SEEN = 0.3;

void main () {
    // each triangle is drawn from the side it faces the most, where it has no hole
    vec3 facing = abs (cross (dFdx (inWorld), dFdy (inWorld)));
    uint axis = facing.x > facing.y ? (facing.x > facing.z ? 0u : 2u) : (facing.y > facing.z ? 1u : 2u);

    Material m = materials [inMaterial & ~OBJECT_FLAGS];
    vec3 color = m.baseColor, emitted = m.emissive * m.emissiveStrength;
    vec2 uv = inUV * m.tiling + m.offset;
#ifdef BALDER_GRAPH
    Surface s;
    s.baseColor = texture (baseColorMap, uv).rgb;
    s.opacity = 1.0;
    s.occlusion = 1.0;
    s.metallic = 1.0;
    s.roughness = 1.0;
    s.emissive = texture (emissiveMap, uv).rgb;
    s.translucency = 1.0;
    s.normal = inNormal;
    applyGraph (m, uv, s);
    color *= clamp (s.baseColor, 0.0, 1.0);
    emitted *= s.emissive;
#elif !defined (BALDER_BOUND_MAPS)
    if (m.baseColorImage != 0u) color *= texture (images [nonuniformEXT (m.baseColorImage)], uv).rgb;
    if (m.emissiveImage != 0u) emitted *= texture (images [nonuniformEXT (m.emissiveImage)], uv).rgb;
#endif

    uint cascade = camera.side >> 2;
    if (axis != (camera.side & 3u)) return;

    // a little under the surface, so that a floor between two voxels is always in the one below
    float l = length (inNormal);
    ivec3 v = ivec3 (floor (inWorld / camera.size - (l > 0.0 ? inNormal * (0.05 / l) : vec3 (0.0))));
    ivec3 local = v - ivec3 (camera.origin);
    if (any (lessThan (local, ivec3 (0))) || any (greaterThanEqual (local, ivec3 (GRID)))) return;

    uint bit = bitIndex (v);
    atomicOr (voxelBits [brickIndex (cascade, v) + (bit >> 5)], 1u << (bit & 31u));

    uint brick = bitIndex (v >> 2);
    atomicOr (voxelBits [blockIndex (cascade, v) + (brick >> 5)], 1u << (brick & 31u));

    // the sides of the voxel the surface is seen from, those of all its triangles kept, its colour being the one of the first
    vec3 n = l > 0.0 ? inNormal / l : vec3 (0.0);
    uint sides = l > 0.0 ? 0u : 63u;
    for (uint i = 0u; i < 3u; i++) {
        if (n [i] >  SIDE_SEEN) sides |= 1u << (i * 2u);
        if (n [i] < -SIDE_SEEN) sides |= 2u << (i * 2u);
    }

    uint index = voxelIndex (cascade, v);
    uint surface = (packUnorm4x8 (vec4 (color, 0.0)) & 0xFFFFFFu) | (sides << 24);
    if (atomicCompSwap (voxelSurfaces [index].x, 0u, surface) == 0u) voxelSurfaces [index].y = packLight (emitted);
    else atomicOr (voxelSurfaces [index].x, sides << 24);
}
