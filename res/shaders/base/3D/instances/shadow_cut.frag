#version 450
#extension GL_EXT_nonuniform_qualifier : require

// Leaves the holes of the materials cut out in the shadow maps

#include "../pbr/material.glsl"
#include "../pbr/cut.glsl"

layout (location = 0) in vec2 inUV;

layout (set = 2, binding = 0) uniform sampler2D images [4096];

void main () {
    Material mat = materials [part.material];
    vec2 uv = inUV * mat.tiling + mat.offset;
    if (mat.baseColorImage == 0u) {
        return;
    }

    float level = textureQueryLod (images [nonuniformEXT (mat.baseColorImage)], uv).x;
    if (isHole (texture (images [nonuniformEXT (mat.baseColorImage)], uv).a, level)) {
        discard;
    }
}
