// Chooses in how many pieces each side of a triangle is cut, from their length in the view: the same for the two triangles a side is
// shared by, which reads nothing but its ends, so that no crack opens between them (compiled by surface.tesc, and by
// shadow.tesc for the shadow maps, BALDER_SHADOW)

layout (vertices = 3) out;

#include "view.glsl"

#ifdef BALDER_SHADOW
layout (location = 0) in vec3 inAt [];
layout (location = 1) in vec2 inUV [];
layout (location = 2) in float inDensity [];
layout (location = 3) in vec3 inDirection [];
layout (location = 4) in vec3 inRest [];
layout (location = 5) flat in uint inMaterial [];
layout (location = 6) flat in uint inSeams [];

layout (location = 0) out vec3 outAt [];
layout (location = 1) out vec2 outUV [];
layout (location = 2) out float outDensity [];
layout (location = 3) out vec3 outDirection [];
layout (location = 4) out vec3 outRest [];
layout (location = 5) flat out uint outMaterial [];
layout (location = 6) flat out uint outSeams [];

#define AT(i) inAt [i]
#define WORLD(i) inAt [i]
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

layout (location = 0) out vec3 outNormals [];
layout (location = 1) out vec2 outUV [];
layout (location = 2) flat out vec2 outFade [];
layout (location = 3) flat out uint outMaterial [];
layout (location = 4) out vec4 outTangents [];
layout (location = 5) out vec4 outCurrent [];
layout (location = 6) out vec4 outPrevious [];
layout (location = 8) out vec3 outFromEye [];
layout (location = 9) out vec3 outRest [];
layout (location = 10) out vec3 outDirection [];
layout (location = 11) out vec3 outDirectionBefore [];
layout (location = 12) flat out uint outSeams [];

#ifdef BALDER_DEBUG
layout (location = 7) flat in uvec4 inDebug [];
layout (location = 7) flat out uvec4 outDebug [];
#endif

// The cosine between the normals and the eye under which the three corners of a triangle are turned away from it: well under 0,
// the relief of a surface seen from the side still showing
const float TURNED_AWAY = -0.5;

#define AT(i) inFromEye [i]
#define WORLD(i) (inFromEye [i] + camera.eyePos)
#endif

/**
 * @returns: in how many pieces a side is cut, 1 for the side as it is
 */
float piecesOf (vec3 a, vec3 b, float finest) {
    // the order of the ends changes nothing
    float pixel = min (min (pixelAt (a), pixelAt (b)), pixelAt ((a + b) * 0.5));
    return clamp (length (b - a) / (pixel * SEGMENT), 1.0, finest);
}

/**
 * @returns: true iff the triangle is out of the view whatever its relief, or turned away from the eye
 */
bool isUnseen (float depth, bool bothSides) {
    mat4 rows = transpose (camera.viewProj);
    vec4 planes [4] = vec4 [4] (rows [3] + rows [0], rows [3] - rows [0], rows [3] + rows [1], rows [3] - rows [1]);
    for (int i = 0; i < 4; i++) {
        float margin = depth * length (planes [i].xyz);
        vec3 d = vec3 (dot (planes [i], vec4 (WORLD (0), 1.0)), dot (planes [i], vec4 (WORLD (1), 1.0)),
                       dot (planes [i], vec4 (WORLD (2), 1.0)));
        if (all (lessThan (d, vec3 (-margin)))) {
            return true;
        }
    }

#ifndef BALDER_SHADOW
    if (!bothSides && abs (camera.proj [2][3]) > 0.5) {
        for (int i = 0; i < 3; i++) {
            if (dot (normalize (inNormals [i]), normalize (-inFromEye [i])) > TURNED_AWAY) {
                return false;
            }
        }

        return true;
    }
#endif

    return false;
}

void main () {
    outUV [gl_InvocationID] = inUV [gl_InvocationID];
    outMaterial [gl_InvocationID] = inMaterial [gl_InvocationID];
    outRest [gl_InvocationID] = inRest [gl_InvocationID];
    outDirection [gl_InvocationID] = inDirection [gl_InvocationID];
    outSeams [gl_InvocationID] = inSeams [gl_InvocationID];

#ifdef BALDER_SHADOW
    outAt [gl_InvocationID] = inAt [gl_InvocationID];
    outDensity [gl_InvocationID] = inDensity [gl_InvocationID];
#else
    outNormals [gl_InvocationID] = inNormals [gl_InvocationID];
    outFade [gl_InvocationID] = inFade [gl_InvocationID];
    outTangents [gl_InvocationID] = inTangents [gl_InvocationID];
    outCurrent [gl_InvocationID] = inCurrent [gl_InvocationID];
    outPrevious [gl_InvocationID] = inPrevious [gl_InvocationID];
    outFromEye [gl_InvocationID] = inFromEye [gl_InvocationID];
    outDirectionBefore [gl_InvocationID] = inDirectionBefore [gl_InvocationID];
#ifdef BALDER_DEBUG
    outDebug [gl_InvocationID] = inDebug [gl_InvocationID];
#endif
#endif

    if (gl_InvocationID != 0) {
        return;
    }

    Material mat = materials [inMaterial [0] & ~OBJECT_FLAGS];
    if (isUnseen (max (mat.heightDepth, 0.0) + max (mat.noiseDepth, 0.0), mat.translucency > 0.0)) {
        gl_TessLevelOuter [0] = gl_TessLevelOuter [1] = gl_TessLevelOuter [2] = 0.0;
        gl_TessLevelInner [0] = 0.0;
        return;
    }

    float finest = clamp (mat.tessellation, 1.0, float (gl_MaxTessGenLevel));
    vec3 pieces = vec3 (piecesOf (AT (1), AT (2), finest), piecesOf (AT (2), AT (0), finest), piecesOf (AT (0), AT (1), finest));
    gl_TessLevelOuter [0] = pieces.x;
    gl_TessLevelOuter [1] = pieces.y;
    gl_TessLevelOuter [2] = pieces.z;
    gl_TessLevelInner [0] = max (pieces.x, max (pieces.y, pieces.z));
}
