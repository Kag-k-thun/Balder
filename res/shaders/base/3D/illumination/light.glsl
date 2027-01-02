// Light the voxels: each of their faces that is not against another one, by the lights it sees and by the probes, which give it the
// light the other voxels reflected at the frames before. A frame lights one brick out of TURNS, the one waiting
// for it the most, and those of a cascade drawn again

layout (local_size_x = 64) in;

#define VOXEL_SET 0
#define VOXEL_BITS_ACCESS readonly
#define VOXEL_LIGHT_ACCESS writeonly
#define PROBE_ACCESS readonly
#define BRICK_MARKS_ACCESS
#include "voxels.glsl"
#include "probes.glsl"

#define LIGHTING_SET 0
#include "../lighting/lights.glsl"

// The bricks a group chooses one of
const uint TURNS = 16u;

// How many times faster the wait of a brick counts while what the camera sees reads its light, and the frames it does after that
const uint SEEN_SOONER = 8u;
const uint SEEN_LATELY = 32u;

// The wait of the brick chosen, its place among those of the group in the low bits, 0 when they are all empty
shared uint chosen;

// The most a surface reflects, so that the light going back and forth always fades
const float MOST_REFLECTED = 0.9;

// The voxels around a lamp which do not hide it: those of its own mesh
const float LAMP_VOXELS = 2.5;

/**
 * @returns: the light of the lights reaching a point, for a white surface to reflect
 * @params:
 *    - p: the point, off its surface
 *    - n: the normal of the surface
 *    - size: the side of its voxel
 */
vec3 direct (vec3 p, vec3 n, float size) {
    vec3 sum = vec3 (0.0);
    for (uint i = 0u; i < directionLights.nbLights; i++) {
        DirectionLight l = directionLights.lights [i];
        float facing = -dot (n, l.direction);
        if (facing > 0.0 && isFree (p, -l.direction, 1e6)) sum += l.color * l.intensity * facing;
    }

    for (uint i = 0u; i < pointLights.nbLights; i++) {
        PointLight l = pointLights.lights [i];
        vec3 away = l.position - p;
        float d = length (away);
        if (d >= l.range) continue;

        vec3 L = away / max (d, 1e-4);
        float facing = dot (n, L);
        if (facing > 0.0 && isFree (p, L, d - LAMP_VOXELS * size)) sum += l.color * l.intensity * facing * attenuation (d, l.range);
    }

    for (uint i = 0u; i < spotLights.nbLights; i++) {
        SpotLight l = spotLights.lights [i];
        vec3 away = l.position - p;
        float d = length (away);
        if (d >= l.range) continue;

        vec3 L = away / max (d, 1e-4);
        float share = dot (n, L) * cone (l, L);
        if (share > 0.0 && isFree (p, L, d - LAMP_VOXELS * size)) sum += l.color * l.intensity * share * attenuation (d, l.range);
    }

    return sum;
}

void main () {
    // the first groups choose a brick each, the others light those of the cascade drawn again, one at most
    uint group = gl_WorkGroupID.x, own = gl_LocalInvocationIndex;
    uint turned = CASCADES * BRICK_COUNT / TURNS;
    if (own == 0u) chosen = 0u;
    memoryBarrierShared ();
    barrier ();

    if (group < turned && own < TURNS) {
        uint b = group * TURNS + own;
        if ((voxelBits [b * 2u] | voxelBits [b * 2u + 1u]) != 0u) {
            uint wait = min (gi.frame - marks [b].lit, 1u << 20);
            if (gi.frame - marks [b].seen < SEEN_LATELY) wait *= SEEN_SOONER;
            atomicMax (chosen, ((wait + 1u) << 4) | own);
        }
    }

    memoryBarrierShared ();
    barrier ();

    uint brick = group * TURNS + (chosen & (TURNS - 1u));
    if (group < turned && chosen == 0u) return;
    if (group >= turned) {
        uint drawn = CASCADES;
        for (uint c = 0u; c < CASCADES; c++) if (gi.origins [c].w != 0) drawn = c;
        if (drawn == CASCADES) return;
        brick = drawn * BRICK_COUNT + group - turned;
    }

    uint cascade = brick / BRICK_COUNT;
    if (own == 0u) marks [brick].lit = gi.frame;
    if ((voxelBits [brick * 2u + (own >> 5)] & (1u << (own & 31u))) == 0u) return;

    // the voxel the cascade has at this place
    uint b = brick % BRICK_COUNT;
    ivec3 place = ivec3 (b % uint (BRICKS), (b / uint (BRICKS)) % uint (BRICKS), b / uint (BRICKS * BRICKS)) * BRICK
                + ivec3 (own & 3u, (own >> 2) & 3u, own >> 4);
    ivec3 origin = gi.origins [cascade].xyz;
    ivec3 v = origin + ((place - origin) & (GRID - 1));

    uint index = voxelIndex (cascade, v);
    uvec2 surface = voxelSurfaces [index];
    vec3 albedo = min (unpackUnorm4x8 (surface.x).rgb, vec3 (MOST_REFLECTED));
    vec3 emitted = unpackLight (surface.y);
    float size = voxelSize (cascade);

    for (uint f = 0u; f < 6u; f++) {
        ivec3 next = v + ivec3 (FACES [f]);
        vec3 light = vec3 (0.0);
        bool isSeen = ((surface.x >> (24u + f)) & 1u) != 0u;
        if (isSeen && (!holds (cascade, next) || !isSolid (cascade, next))) {
            vec3 p = (vec3 (next) + 0.5) * size;
            float found;
            Light around = gatherProbes ((vec3 (v) + 0.5 + 0.5 * FACES [f]) * size, FACES [f], found);
            light = emitted + albedo * (direct (p, FACES [f], size) + diffuseOf (around, FACES [f]));
        }

        voxelLights [index * 6u + f] = packLight (light);
    }
}
