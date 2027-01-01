// The instances of a field in the g-buffer, those the pass before found (scatter.comp), shaded as the other instances of the
// scene are (see pbr.vert, whose outputs these are): compiled by instances.vert, and by instances_tessel.vert before the
// tessellation stages (BALDER_TESSEL)

#define INSTANCES_SET 0
#define VISIBLE_ACCESS readonly
#include "instances.glsl"

layout (location = 0) in vec3 inPosition;
layout (location = 1) in vec3 inNormals;
layout (location = 2) in vec4 inTangents;
layout (location = 3) in vec2 inUV;

layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
    mat4 prevViewProj;
    uint debugView;
} camera;

layout (push_constant) uniform Part {
    // The material of the part of the mesh drawn
    uint material;
} part;

layout (location = 0) out vec3 outNormals;
layout (location = 1) out vec2 outUV;
layout (location = 2) flat out vec2 outFade;
layout (location = 3) flat out uint outMaterial;
layout (location = 4) out vec4 outTangents;
layout (location = 5) out vec4 outCurrent;
layout (location = 6) out vec4 outPrevious;
layout (location = 8) out vec3 outFromEye;

#ifdef BALDER_TESSEL
// Where the noise of the relief is read, and the direction the vertex sinks against (see pbr/vertex.glsl)
layout (location = 9) out vec3 outRest;
layout (location = 10) out vec3 outDirection;
layout (location = 11) out vec3 outDirectionBefore;
layout (location = 12) flat out uint outSeams;
#endif

#ifdef BALDER_DEBUG
layout (location = 7) flat out uvec4 outDebug;
#endif

// The roles of a draw fading: it goes, or takes the pixels of one going (see the fragment shader)
const float OUTGOING = 1.0;
const float INCOMING = 2.0;

void main () {
    uvec2 seen = visible [gl_InstanceIndex];
    uint word = seen.x;
    uint index = word & PLACE_MASK, fade = word >> FADE_SHIFT;
    Place p = placeAt (index, field.clock.x, false);

    // an instance which does not fall stays where it is
    Place b = p;
    if (field.clock.w != 0.0) {
        b = placeAt (index, field.clock.y, true);
    }

    Sway sway, swayBefore;
    vec3 position = pointOf (index, p, seen.y, inPosition, false, sway);
    vec3 previous = pointOf (index, b, seen.y, inPosition, true, swayBefore);

    float role = fade == 0u ? 0.0 : (fade & COMPLEMENT) != 0u ? OUTGOING : INCOMING;
    outFade = vec2 (float (fade & (FADE_STEPS - 1u)) / float (FADE_STEPS), role);
    outUV = inUV;
    outMaterial = part.material;
    outNormals = swayed (normalize (mat3 (field.normals) * turned (p.turn, inNormals)), sway);
    outTangents = vec4 (mat3 (field.world) * turned (p.turn, inTangents.xyz), inTangents.w);
    outCurrent = camera.viewProj * vec4 (position, 1.0);
    outPrevious = camera.prevViewProj * vec4 (previous, 1.0);
    outFromEye = position - camera.eyePos;
    gl_Position = camera.proj * camera.view * vec4 (position, 1.0);

#ifdef BALDER_TESSEL
    vec3 direction = reliefDirection (inNormals, inTangents);
    outTangents.xyz *= p.scale;
    outSeams = reliefSeams (inTangents);
    outRest = restOf (index, inPosition, p.scale);
    outDirection = normalize (transpose (inverse (mat3 (field.world))) * turned (p.turn, direction));
    outDirectionBefore = normalize (transpose (inverse (mat3 (field.worldBefore))) * turned (b.turn, direction));
#endif

#ifdef BALDER_DEBUG
    outDebug = uvec4 (camera.debugView, index, 0xffffffffu, 0u);
#endif
}
