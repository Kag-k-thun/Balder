// Moves the points a triangle was cut in down to the heights of its material (compiled by surface.tese, by shadow.tese for the
// shadow maps, BALDER_SHADOW, and by their twins binding the maps one by one, BALDER_BOUND_MAPS)
// @info: a point of a side is moved the same by the two triangles sharing it, no hole opening between them: it reads the two ends of
// the side alone, which are the same in both. The heights of a map are not, along a seam of the texture coordinates: they come back to
// the mesh there (see seamPart)

layout (triangles, fractional_odd_spacing, cw) in;

#include "view.glsl"

#if defined(BALDER_BOUND_MAPS) && defined(BALDER_SHADOW)
// One draw of a shadow map draws every material there, whose maps cannot be bound one by one: the heights dig as deep as they can
#define NO_HEIGHTS
#elif defined(BALDER_BOUND_MAPS)
layout (set = 0, binding = 8) uniform sampler2D heightMap;
#define HEIGHTS heightMap
#else
layout (set = 2, binding = 0) uniform sampler2D images [4096];
#define HEIGHTS images [nonuniformEXT (mat.heightImage)]
#endif

#ifdef BALDER_SHADOW
layout (location = 0) in vec3 inAt [];
layout (location = 1) in vec2 inUV [];
layout (location = 2) in float inDensity [];
layout (location = 3) in vec3 inDirection [];
layout (location = 4) in vec3 inRest [];
layout (location = 5) flat in uint inMaterial [];
layout (location = 6) flat in uint inSeams [];
#else
layout (location = 0) in vec3 inNormals [];
layout (location = 1) in vec2 inUV [];
layout (location = 2) flat in vec2 inFade [];
layout (location = 3) flat in uint inMaterial [];
layout (location = 4) in vec4 inTangents [];
layout (location = 5) in vec4 inCurrent [];
layout (location = 6) in vec4 inPrevious [];
layout (location = 8) in vec3 inFromEye [];
layout (location = 9) in vec3 inRest [];
layout (location = 10) in vec3 inDirection [];
layout (location = 11) in vec3 inDirectionBefore [];
layout (location = 12) flat in uint inSeams [];

// What the fragment shaders of the materials read (see pbr.glsl)
layout (location = 0) out vec3 outNormals;
layout (location = 1) out vec2 outUV;
layout (location = 2) flat out vec2 outFade;
layout (location = 3) flat out uint outMaterial;
layout (location = 4) out vec4 outTangents;
layout (location = 5) out vec4 outCurrent;
layout (location = 6) out vec4 outPrevious;
layout (location = 8) out vec3 outFromEye;
layout (location = 9) out vec3 outRest;

#ifdef BALDER_DEBUG
layout (location = 7) flat in uvec4 inDebug [];
layout (location = 7) flat out uvec4 outDebug;

// The debug views showing the triangles (see DebugView)
const uint TRIANGLES_VIEW = 1u;
const uint WIREFRAME_VIEW = 4u;
#endif
#endif

#ifdef BALDER_SHADOW
// What a shadow map is too coarse to hold of a relief digs as deep as it can: the surface casting the shadows stays under the one the eye
// sees, which would be shaded by it otherwise
const float LEFT_OUT = 1.0;
#else
const float LEFT_OUT = 0.0;
#endif

#define BETWEEN(v) (v [0] * gl_TessCoord.x + v [1] * gl_TessCoord.y + v [2] * gl_TessCoord.z)

// What a vertex tells of the seams (see direction.glsl)
const uint ON_SEAM = 1u;
const uint SEAM_AFTER = 2u;
const uint SEAM_NOISE = 4u;

// How far from a seam the heights are whole again, in depths of the relief
const float SEAM_BAND = 2.0;

#ifdef BALDER_SHADOW
#define AT(i) inAt [i]
#else
#define AT(i) inFromEye [i]
#endif

/**
 * @returns: how many bands long a side is, 2 at least for the heights to be whole again at its end
 */
float bandsOf (vec3 a, vec3 b, float depth) {
    return max (length (b - a) / max (depth * SEAM_BAND, 1e-6), 2.0);
}

/**
 * @returns: the part of the heights left at the point: 0 along the seams, the two triangles sharing one reading other heights there, 1
 * away from them. Along a side which is not a seam, it is told by this side alone
 */
float seamPart (float depth) {
    if ((inSeams [0] | inSeams [1] | inSeams [2]) % SEAM_NOISE == 0u) {
        return 1.0;
    }

    // the side i goes from the point i to the next one
    vec3 w = gl_TessCoord;
    float bands [3] = float [3] (bandsOf (AT (0), AT (1), depth), bandsOf (AT (1), AT (2), depth), bandsOf (AT (2), AT (0), depth));
    precise float away = 1.0;
    for (int i = 0; i < 3; i++) {
        int next = (i + 1) % 3, last = (i + 2) % 3;
        if ((inSeams [i] & ON_SEAM) != 0u) {
            // away from the point i, along its two sides
            away = min (away, (1.0 - w [i]) * mix (bands [i], bands [last], w [last] / max (w [next] + w [last], 1e-9)));
        }

        if ((inSeams [i] & SEAM_AFTER) != 0u) {
            // away from the side i, along the two others
            away = min (away, w [last] * mix (bands [last], bands [next], w [next] / max (w [i] + w [next], 1e-9)));
        }
    }

    return smoothstep (0.0, 1.0, away);
}

/**
 * @returns: how far under the mesh the surface is at a point, in world units
 * @params:
 *    - uv: its texture coordinates, tiled
 *    - rest: where the noise is read, in world units
 *    - pixel: the size of a pixel there
 *    - density: the world units a whole texture covers there
 */
float sunkAt (Material mat, vec2 uv, vec3 rest, float pixel, float density) {
    // a mesh may have parts whose materials are not tessellated (see InstancedMesh3D)
    if (mat.tessellation <= 1.0) {
        return 0.0;
    }

    float sunk = 0.0, between = pixel * SEGMENT;
#ifdef NO_HEIGHTS
    float depth = max (mat.heightDepth, 0.0), part = seamPart (depth), drawn = 0.0;
    sunk += part * depth;
#else
#ifdef BALDER_BOUND_MAPS
    vec2 size = vec2 (textureSize (heightMap, 0));
    bool hasMap = size.x > 1.0;
#else
    vec2 size = mat.heightImage != 0u ? vec2 (textureSize (HEIGHTS, 0)) : vec2 (1.0);
    bool hasMap = mat.heightImage != 0u;
#endif

    float depth = hasMap ? max (mat.heightDepth, 0.0) : 0.0;
    float part = seamPart (depth), drawn = drawnPart (depth, pixel);
    sunk += part * (1.0 - drawn) * depth * LEFT_OUT;
    if (drawn > 0.0) {
        // the level of the map whose texels are as far from each other as the points
        vec2 texels = between * abs (mat.tiling) * size / max (density, 1e-6);
        float level = log2 (max (max (texels.x, texels.y), 1.0));
        sunk += part * drawn * depth * (1.0 - textureLod (HEIGHTS, uv, level).r);
    }
#endif

    depth = max (mat.noiseDepth, 0.0);
    part = (inSeams [0] & SEAM_NOISE) != 0u ? seamPart (depth) : 1.0;
    drawn = drawnPart (depth, pixel);
    sunk += part * (1.0 - drawn) * depth * LEFT_OUT;
    if (drawn > 0.0) {
        float apart = max (mat.noiseSize, 1e-4);
        sunk += part * drawn * depth * cracks (rest / apart, between / apart, LEFT_OUT).x;
    }

    return sunk;
}

void main () {
    Material mat = materials [inMaterial [0] & ~OBJECT_FLAGS];
    precise vec2 uv = BETWEEN (inUV);
    precise vec3 rest = BETWEEN (inRest);
    precise vec3 direction = BETWEEN (inDirection);

    // the directions of the corners are of length 1, or 0 for an instance which is not there
    float len = length (direction);
    direction = len > 1e-4 ? direction / len : vec3 (0.0);

#ifdef BALDER_SHADOW
    precise vec3 at = BETWEEN (inAt);
    precise float density = BETWEEN (inDensity);
    precise float sunk = sunkAt (mat, uv * mat.tiling + mat.offset, rest, pixelAt (at), density);
    gl_Position = camera.viewProj * vec4 (at - direction * sunk, 1.0);
#else
    precise vec3 at = BETWEEN (inFromEye);
    precise vec4 tangent = BETWEEN (inTangents);
    precise float sunk = sunkAt (mat, uv * mat.tiling + mat.offset, rest, pixelAt (at), length (tangent.xyz));
    at -= direction * sunk;

    vec3 before = BETWEEN (inDirectionBefore);
    float lenBefore = length (before);
    before = lenBefore > 1e-4 ? before / lenBefore : vec3 (0.0);

    outNormals = BETWEEN (inNormals);
    outUV = uv;
    outFade = inFade [0];
    outMaterial = inMaterial [0];
    outTangents = tangent;
    outCurrent = BETWEEN (inCurrent) - camera.viewProj * vec4 (direction * sunk, 0.0);
    outPrevious = BETWEEN (inPrevious) - camera.prevViewProj * vec4 (before * sunk, 0.0);
    outFromEye = at;
    outRest = rest;
    gl_Position = camera.proj * (camera.view * vec4 (at + camera.eyePos, 1.0));

#ifdef BALDER_DEBUG
    outDebug = inDebug [0];
    if (camera.debugView == TRIANGLES_VIEW || camera.debugView == WIREFRAME_VIEW) {
        // the triangles drawn rather than those of the mesh: each one told by the corner it takes its flat values from
        uvec3 corner = floatBitsToUint (gl_TessCoord);
        outDebug.z = (corner.x * 1597334673u ^ corner.y * 3812015801u ^ uint (gl_PrimitiveID) * 2798796415u) & 0x7fffffffu;
    }
#endif
#endif
}
