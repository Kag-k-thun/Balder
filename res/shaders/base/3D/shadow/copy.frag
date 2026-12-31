#version 450 core

// Copies the depth of the casters staying still in a tile of a shadow map, the casters moving being drawn over it; the tiles
// are at the same place in both atlases

layout (set = 0, binding = 0) uniform sampler2D still;

void main () {
    gl_FragDepth = texelFetch (still, ivec2 (gl_FragCoord.xy), 0).x;
}
