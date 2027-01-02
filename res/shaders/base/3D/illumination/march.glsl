// The rays of the light gathered on the screen: first along what the camera sees, which holds the small things and those moving, then
// among the voxels
// @assume: voxels.glsl, sky.glsl and screen.glsl are included before

// The light the camera saw at the frame before, half the size of the image, and the motion of what it sees since then
layout (set = VOXEL_SET, binding = 14) uniform sampler2D seenTex;
layout (set = VOXEL_SET, binding = 15) uniform sampler2D velocityTex;

// The most light a ray brings, so that a tiny lamp does not sparkle
const float BRIGHTEST = 24.0;

/**
 * Follow a ray along what the camera sees
 * @params:
 *    - origin: where it starts, in world space
 *    - far: how far it goes, in world units
 *    - steps: how many places it is looked at
 *    - jitter: from 0 to 1, shifting them
 *    - reached: how far it went with nothing around it
 *    - light: the light of what it hits
 * @returns: true iif it hits something the camera saw at the frame before too
 */
bool march (vec3 origin, vec3 direction, float far, int steps, float jitter, out float reached, out vec3 light) {
    reached = 0.0;
    light = vec3 (0.0);
    if (gi.reset != 0u) return false;

    ivec2 size = textureSize (depthTex, 0);
    float before = 0.0;

    // the places of the ray are on a line in the clip space and in the view too
    vec4 clipStart = camera.viewProj * vec4 (origin, 1.0), clipAlong = camera.viewProj * vec4 (direction, 0.0);
    vec3 inward = vec3 (camera.view [0].z, camera.view [1].z, camera.view [2].z);
    float depthStart = dot (inward, origin) + camera.view [3].z, depthAlong = dot (inward, direction);
    for (int i = 0; i < steps; i++) {
        float share = (float (i) + 0.3 + 0.7 * jitter) / float (steps);
        float t = far * share * share;
        vec4 clip = clipStart + clipAlong * t;
        vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
        if (clip.w <= 0.0 || any (lessThan (uv, vec2 (0.0))) || any (greaterThanEqual (uv, vec2 (1.0)))) return false;

        ivec2 texel = ivec2 (uv * vec2 (size));
        float d = texelFetch (depthTex, texel, 0).x;
        float own = abs (depthStart + depthAlong * t);
        float there = d >= 1.0 ? 1e30 : abs (viewDepth (d));
        float behind = own - there;
        if (behind > 0.004 * own) {
            // the thickness of what is seen is not known: the ray is lost behind what is far in front of it
            if (behind > 1.5 * (t - before) + 0.02 * own) return false;

            vec2 previous = uv - texelFetch (velocityTex, texel, 0).xy;
            if (any (lessThan (previous, vec2 (0.0))) || any (greaterThan (previous, vec2 (1.0)))) return false;

            light = textureLod (seenTex, previous, 0.0).rgb;
            reached = t;
            return true;
        }

        before = t;
        reached = t;
    }

    return false;
}

/**
 * @returns: the light a ray leaving a surface brings
 * @params:
 *    - world: the point of the surface
 *    - n: its normal
 *    - far: how far it is followed along what the camera sees
 *    - level: the level of the environment it reads (see sky)
 */
vec3 lightAlong (vec3 world, vec3 n, vec3 direction, float far, int steps, float jitter, float level) {
    vec3 light;
    float reached;
    if (!march (world + n * 0.02 * gi.voxel, direction, far, steps, jitter, reached, light)) {
        uint cascade = min (cascadeOf (world, 1.0), CASCADES - 1u);
        vec3 from = world + n * voxelSize (cascade) * 1.25 + direction * reached;
        VoxelHit hit = trace (from, direction, 1e6);
        light = hit.cascade == CASCADES ? sky (direction, level) : lightOf (hit);
    }

    float top = max (light.r, max (light.g, light.b));
    return top > BRIGHTEST ? light * (BRIGHTEST / top) : light;
}
