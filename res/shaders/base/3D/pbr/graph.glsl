// The graph of a material, and the functions its nodes call (see SurfaceShader), shared by the g-buffer, the forward pass and the voxels
// @assume: maps.glsl and bent.glsl are included before, inPosition is the position of the fragment in world space, inFromEye the one
// from the eye, and camera holds the time

/**
 * @returns: a value in [0, 1] picked by the corner of a grid
 */
float cornerValue (ivec3 corner) {
    uvec3 c = uvec3 (corner) * uvec3 (1597334673u, 3812015801u, 2798796415u);
    uint h = (c.x ^ c.y ^ c.z) * 1597334673u;
    h ^= h >> 16;
    return float (h & 0xffffffu) / 16777215.0;
}

/**
 * @returns: a smooth noise in [0, 1], a value picked at each corner of a grid of size 1 and blended between them
 */
float noise (vec3 p) {
    ivec3 i = ivec3 (floor (p));
    vec3 f = fract (p);
    f = f * f * (3.0 - 2.0 * f);

    vec4 x = mix (vec4 (cornerValue (i), cornerValue (i + ivec3 (0, 1, 0)),
                        cornerValue (i + ivec3 (0, 0, 1)), cornerValue (i + ivec3 (0, 1, 1))),
                  vec4 (cornerValue (i + ivec3 (1, 0, 0)), cornerValue (i + ivec3 (1, 1, 0)),
                        cornerValue (i + ivec3 (1, 0, 1)), cornerValue (i + ivec3 (1, 1, 1))), f.x);
    vec2 y = mix (x.xz, x.yw, f.y);
    return mix (y.x, y.y, f.z);
}

/**
 * @returns: how much the surface is seen from the side, from 0 facing the eye to 1 at its edges
 */
float fresnel (float power) {
    float facing = dot (normalize (inNormals), normalize (-inFromEye));
    return pow (1.0 - clamp (gl_FrontFacing ? facing : -facing, 0.0, 1.0), max (power, 1e-3));
}

// The textures of the graph, and applyGraph (Material mat, vec2 uv, inout Surface s) giving the surface what the graph does,
// written by SurfaceWriter
#include "surface.glsl"
