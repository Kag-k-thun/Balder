// The lights of a scene and the light a surface reflects, shared by the composition of the g-buffer (compose.comp) and by the
// forward pass drawing the blended surfaces (pbr.glsl under BALDER_FORWARD): what is lit by one is lit the same by the other
// @assume: LIGHTING_SET is the descriptor set of the bindings below, the same ones whatever the shader

/*!
 * ====================================================================================================
 * ====================================================================================================
 * ====================================          STRUCTS          ====================================
 * ====================================================================================================
 * ====================================================================================================
 */

// A surface lit at a point, its material combined with the texels of its maps
struct LitSurface {
    // The unit normal of the surface, and the unit direction from the point to the eye
    vec3 N;
    vec3 V;

    // The colour of the diffuse reflection, black for a metal
    vec3 diffuse;

    // The reflectance facing the eye, the colour of the reflections of a metal
    vec3 F0;

    float roughness;

    // The share of the light reaching the other side of a thin surface that goes through it, by colour and packed (see packColor), 0
    // for the others; the diffuse colour is what it leaves
    uint through;

    // The diffuse colour and F0 packed, what the lights read of them (see hold)
    uint heldDiffuse;
    uint heldF0;
};

// A direction light, shining along its direction from infinitely far (DirectionLightContent)
struct DirectionLight {
    // The unit direction the light shines along, in world space
    vec3 direction;

    // The illuminance of a surface facing the light, scaling its colour
    float intensity;

    vec3 color;
    float padd;
};

// The shadow index of a point or a spot light casting no shadow
const uint NO_SHADOW = 0xFFFFFFFFu;

// A point light, shining all around its position up to its range (PointLightContent)
struct PointLight {
    vec3 position;

    // The distance from the light at which its light fades out
    float range;

    vec3 color;

    // The intensity of the light, scaling its colour, the illuminance of a surface facing it at a distance d being
    // divided by d²
    float intensity;

    // The index of the shadow of the light in the local shadows, NO_SHADOW when it casts none
    uint shadow;

    float padd1;
    float padd2;
    float padd3;
};

// A spot light, shining from its position along its direction up to its range, in a cone (SpotLightContent)
struct SpotLight {
    vec3 position;
    float range;

    vec3 direction;
    float intensity;

    vec3 color;

    // The cosines of the angles between the axis of the cone and the edges of its full light and of its light
    float cosInner;
    float cosOuter;

    // The index of the shadow of the light in the local shadows, NO_SHADOW when it casts none
    uint shadow;

    float padd1;
    float padd2;
};

/*!
 * ====================================================================================================
 * ====================================================================================================
 * ====================================          BINDINGS          ====================================
 * ====================================================================================================
 * ====================================================================================================
 */

// The irradiance of the environment divided by PI, the light a white diffuse surface facing each direction reflects
layout (set = LIGHTING_SET, binding = 17) uniform samplerCube irradianceMap;

// The prefiltered environment, the light a surface reflects in each direction, its levels for the roughness growing from
// 0 to 1 (ambient.levels being the last one)
layout (set = LIGHTING_SET, binding = 18) uniform samplerCube prefilteredMap;

// The split-sum table of the BRDF: the scale (.r) and the bias (.g) of the reflectance facing the eye, by the cosine
// between the normal and the eye (x) and the roughness (y)
layout (set = LIGHTING_SET, binding = 19) uniform sampler2D brdfLut;

// The cascades of the shadow map of the direction light casting shadows, side by side in a 2x2 atlas, the first one at
// the top left: a lookup gives the fraction of the four texels around a point whose depth is not closer to the light
// than the depth it is compared to
layout (set = LIGHTING_SET, binding = 5) uniform sampler2DShadow shadowMap;

// The number of cascades of the shadow map, the size of the array below
const uint CASCADES = 4;

// A cascade of the shadow map, seeing a slice of the view of the camera from the light, its block (256 bytes) being the
// camera the shadow pipelines read
struct Cascade {
    // From world space to the clip space of the cascade, its depth in [0, 1] growing away from the light
    mat4 proj;
    mat4 view;
    mat4 viewProj;

    // .x: the size of a texel of the cascade, in world units
    vec4 info;

    vec4 padding [3];
};

// The cascades of the shadow map, written at once with the cameras the shadow pipelines drew them with
layout (set = LIGHTING_SET, binding = 6) uniform Shadow {
    Cascade cascades [CASCADES];

    // The number of cascades, 0 when no light casts shadows
    uint count;

    // The index of the direction light casting the shadows
    uint light;

    // The offset of the point looked up along its normal, in texels of its cascade, so a surface does not shadow itself
    float normalOffset;

    // The bias of the depth compared to the shadow map, in the depth of the cascades
    float bias;
} shadow;

// The views of the point and spot lights casting shadows, each in a square tile of an atlas: a lookup gives the fraction
// of the four texels around a point whose depth is not closer to the light than the depth it is compared to
layout (set = LIGHTING_SET, binding = 20) uniform sampler2DShadow localShadowMap;

// The number of views of the atlas, and of shadows of the point and spot lights, the sizes of the arrays below
const uint MAX_LOCAL_VIEWS = 96;
const uint MAX_LOCAL_SHADOWS = 64;

// A view of the shadow of a point or a spot light, a face of the cube around a point light or the cone of a spot light
struct LocalView {
    // From world space to the clip space of the view, its depth in [0, 1] growing away from the light, w the depth of
    // the point in front of the light
    mat4 viewProj;

    // .xy: the top left corner of the tile of the view in the atlas, .zw: its size, in coordinates of the atlas
    vec4 tile;

    // .x: the size of a texel of the view at a depth of one unit in front of the light, in world units
    vec4 info;
};

// The shadow of a point or a spot light: its views, six faces of a cube for a point light (+x, -x, +y, -y, +z, -z), one
// cone for a spot light
struct LocalShadow {
    // The index of the first view, and the number of views, 0 when the light is not shadowed by the frame
    uint first;
    uint count;

    // The offsets of the point looked up along its normal and toward the light, in texels of the view at its depth
    float normalOffset;
    float bias;
};

// The views drawn in the atlas, and the shadows of the lights, by the index of their shadow (PointLight::shadow,
// SpotLight::shadow), written at once with the cameras the shadow pipelines drew them with
layout (set = LIGHTING_SET, binding = 21) uniform LocalShadows {
    LocalView views [MAX_LOCAL_VIEWS];
    LocalShadow shadows [MAX_LOCAL_SHADOWS];
} localShadows;

layout (std430, set = LIGHTING_SET, binding = 9) readonly buffer Directions {
    uint nbLights;
    DirectionLight lights[];
} directionLights;

layout (std430, set = LIGHTING_SET, binding = 10) readonly buffer Points {
    uint nbLights;
    PointLight lights[];
} pointLights;

layout (std430, set = LIGHTING_SET, binding = 11) readonly buffer Spots {
    uint nbLights;
    SpotLight lights[];
} spotLights;

// The light reaching every point of the scene from all around, whatever its lights, added once to each pixel: the colour
// of the scene, or the light of its environment when one lights it (the indirect light)
layout (set = LIGHTING_SET, binding = 12) uniform Ambient {
    vec3 color;

    // 1 when the screen-space ambient occlusion shades the ambient light, 0 when it is disabled
    uint occluded;

    // The scale of the light of the environment
    float intensity;

    // 1 when the environment lights the scene in place of the colour, 0 when it does not
    uint lit;

    // 1 when the environment is the background where nothing is drawn, black otherwise
    uint skybox;

    // The last level of the prefiltered environment, read for a roughness of 1
    float levels;

    // The light seen where nothing is drawn, while the environment is not the background
    vec3 background;

    // 1 when the forward pass drew blended surfaces, the composition laying them over the others
    uint blended;
} ambient;

#ifdef BALDER_DEBUG
// The debug views of the channels of the materials, after the base colour (see DebugView)
const uint ROUGHNESS_VIEW = 6u;
const uint METALLIC_VIEW = 7u;
const uint NORMALS_VIEW = 8u;
const uint OCCLUSION_VIEW = 9u;

/**
 * @returns: the colour of a channel of a material in its debug view, linear: the base colour, the roughness, the metalness or
 * the occlusion in grey, the normal in world space mapped from [-1, 1] to [0, 1], the light emitted
 */
vec3 channel (uint view, vec3 baseColor, float roughness, float metallic, vec3 normal, float occlusion, vec3 emitted) {
    if (view == ROUGHNESS_VIEW) return vec3 (roughness);
    if (view == METALLIC_VIEW) return vec3 (metallic);
    if (view == NORMALS_VIEW) return normal * 0.5 + 0.5;
    if (view == OCCLUSION_VIEW) return vec3 (occlusion);
    if (view > OCCLUSION_VIEW) return emitted;
    return baseColor;
}

// The part of its colour left to a dimmed object, over a grey, drawn around what is edited
const float DIMMED_COLOR = 0.25;
const float DIMMED_LIGHT = 0.6;

/**
 * @returns: the light of a dimmed object, greyed
 */
vec3 dimmed (vec3 color) {
    float grey = dot (color, vec3 (0.2126, 0.7152, 0.0722));
    return mix (vec3 (grey), color, DIMMED_COLOR) * DIMMED_LIGHT;
}
#endif

/*!
 * ====================================================================================================
 * ====================================================================================================
 * ======================================          BRDF          ======================================
 * ====================================================================================================
 * ====================================================================================================
 */

const float PI = 3.14159265359;

/**
 * @returns: true iif some light goes through a surface, the others paying nothing for it
 */
bool isThin (LitSurface s) {
    return s.through != 0u;
}

/**
 * @returns: a colour from 0 to 1 in one register: the square root of its parts, 11 bits for the red and the green and 10 for the blue,
 * finer than the images of the g-buffer
 */
uint packColor (vec3 color) {
    uvec3 steps = uvec3 (sqrt (clamp (color, 0.0, 1.0)) * vec3 (2047.0, 2047.0, 1023.0) + 0.5);
    return steps.x | (steps.y << 11) | (steps.z << 22);
}

/**
 * @returns: the colour packColor packed
 */
vec3 unpackColor (uint held) {
    vec3 root = vec3 (held & 2047u, (held >> 11) & 2047u, held >> 22) / vec3 (2047.0, 2047.0, 1023.0);
    return root * root;
}

/**
 * Pack the colours of a surface for the lights, called once it is described and lit by its surroundings, before the lights
 * @info: the loops over the lights keep a whole surface beside what they compute, and the GPUs of Intel only run the composition 32
 * pixels at a time, the fastest, when it all fits in their registers: INTEL_DEBUG=cs tells the width (SIMD32) of each shader
 */
void hold (inout LitSurface s) {
    s.heldDiffuse = packColor (s.diffuse);
    s.heldF0 = packColor (s.F0);
}

/**
 * @returns: the light a point reflects toward the eye, lit from a direction, the same BRDF for every type of light: a
 * GGX distribution of the microfacets, the height-correlated Smith visibility, the Fresnel of Schlick and a Lambert
 * diffuse
 * @info: the BRDF is scaled by PI, so a white diffuse surface facing a light reflects its radiance: the intensity of a
 * light is the colour such a surface takes
 * @params:
 *    - s: the surface at the point
 *    - L: the unit direction from the point to the light
 *    - radiance: the light reaching the point, the colour of the light times its intensity and its attenuation
 */
vec3 shade (LitSurface s, vec3 L, vec3 radiance) {
    float NdotL = dot (s.N, L);
    if (NdotL <= 0.0) {
        return vec3 (0.0);
    }

    vec3 H = normalize (s.V + L);
    float NdotV = max (dot (s.N, s.V), 1e-4);
    float NdotH = max (dot (s.N, H), 0.0);
    float VdotH = max (dot (s.V, H), 0.0);

    // the perceptual roughness squared, kept above 0 so the highlight of a mirror does not vanish into a point
    float a = max (s.roughness * s.roughness, 2e-3);
    float a2 = a * a;

    float d = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / (PI * d * d);

    // the masking of the eye and the shadowing of the light, divided by 4 NdotL NdotV
    float smithV = NdotL * sqrt (NdotV * NdotV * (1.0 - a2) + a2);
    float smithL = NdotV * sqrt (NdotL * NdotL * (1.0 - a2) + a2);
    float visibility = 0.5 / (smithV + smithL);

    // a sheet does not shine as the eye faces the light: it is its other side which is seen, whatever its normal tells
    vec3 F0 = unpackColor (s.heldF0);
    vec3 F = F0 + (isThin (s) ? vec3 (0.0) : 1.0 - F0) * pow (1.0 - VdotH, 5.0);

    vec3 diffuse = (1.0 - F) * unpackColor (s.heldDiffuse) / PI;
    vec3 specular = D * visibility * F;

    return PI * (diffuse + specular) * radiance * NdotL;
}

/**
 * Let a share of the light a surface scatters go through it rather than back
 * @params:
 *    - share: the share, 0 for a surface no light goes through
 *    - color: the colour this light takes, multiplying the one of the surface
 */
void letThrough (inout LitSurface s, float share, vec3 color) {
    share = clamp (share, 0.0, 1.0);
    s.through = packColor (s.diffuse * color * share);
    s.diffuse *= 1.0 - share;
}

// How far around the edge of a thin surface the light behind it lights the side seen, as a cosine: the light spreads in it
const float WRAP = 0.5;

// What makes a thin surface brighter as the eye faces the light: the share of the light going through it that keeps its
// direction, and the least of it that lights the side seen then
const float STRAIGHT = 0.5;
const float LEAST_FACED = 0.5;

/**
 * @returns: how much of a light goes through a thin surface toward the eye, 0 for none: a wrapped diffuse of its other side, stronger
 * as the eye faces the light (as the two-sided foliage of Unreal Engine 4)
 * @info: a sheet between the eye and the light shows the side the light does not reach, whatever its normal tells: the grass has
 * the one of its ground
 * @info: the wrap sums over the directions of the light to what the diffuse of a lit side does, and the lobe to 1 over those of the
 * eye, weighed by their cosine
 */
float goneThrough (LitSurface s, vec3 L) {
    float faced = max (-dot (s.V, L), 0.0);
    faced *= faced;
    faced *= faced;

    float wrapped = max (max (WRAP - dot (s.N, L), 0.0) / ((1.0 + WRAP) * (1.0 + WRAP)), LEAST_FACED * faced);
    return wrapped * (1.0 - STRAIGHT + STRAIGHT * 3.0 * faced);
}

// Under it what goes through is not seen, and its shadow not read
const float LEAST_THROUGH = 0.01;

/**
 * @returns: the direction the point looked up in a shadow map is moved in, for the light going through a thin surface: off the side
 * the light reaches, toward the light, or the surface would shade what goes through it
 */
vec3 offReached (LitSurface s, vec3 L) {
    return normalize ((dot (s.N, L) < 0.0 ? -s.N : s.N) + L);
}

/**
 * @returns: the light a point reflects toward the eye under the ambient light, reaching it from all around: its diffuse
 * colour, and its reflectance integrated over the hemisphere (the analytic fit of Physically Based Shading on Mobile,
 * Karis)
 * @params:
 *    - s: the surface at the point
 */
vec3 shadeAmbient (LitSurface s) {
    const vec4 c0 = vec4 (-1.0, -0.0275, -0.572, 0.022);
    const vec4 c1 = vec4 (1.0, 0.0425, 1.04, -0.04);

    float NdotV = max (dot (s.N, s.V), 1e-4);
    vec4 r = s.roughness * c0 + c1;
    float a004 = min (r.x * r.x, exp2 (-9.28 * NdotV)) * r.x + r.y;
    vec2 scaleBias = vec2 (-1.04, 1.04) * a004 + r.zw;

    return (s.diffuse + unpackColor (s.through) + s.F0 * scaleBias.x + scaleBias.y) * ambient.color;
}

/**
 * @returns: the light a point reflects toward the eye under the light of the environment (the split sum of Karis): its
 * diffuse colour lit by the irradiance around its normal, and the prefiltered environment along the reflection of the
 * eye at its roughness, scaled by the integral of the BRDF the table holds; the diffuse light is what the specular
 * reflection leaves
 * @params:
 *    - s: the surface at the point
 *    - occlusion: the share of the ambient light reaching the point, shading the diffuse light, and the specular light
 *      through the specular occlusion of Lagarde (the cone of the reflection of a rough surface sees more of the
 *      occluders)
 */
vec3 shadeEnvironment (LitSurface s, float occlusion) {
    float NdotV = max (dot (s.N, s.V), 1e-4);
    vec3 R = reflect (-s.V, s.N);

    vec2 scaleBias = textureLod (brdfLut, vec2 (NdotV, s.roughness), 0.0).rg;
    vec3 reflectance = s.F0 * scaleBias.x + scaleBias.y;

    vec3 diffuse = textureLod (irradianceMap, s.N, 0.0).rgb * s.diffuse;
    if (isThin (s)) diffuse += textureLod (irradianceMap, -s.N, 0.0).rgb * unpackColor (s.through);
    diffuse *= 1.0 - reflectance;
    vec3 specular = textureLod (prefilteredMap, R, s.roughness * ambient.levels).rgb * reflectance;

    float a = s.roughness * s.roughness;
    float specularOcclusion = clamp (pow (NdotV + occlusion, exp2 (-16.0 * a - 1.0)) - 1.0 + occlusion, 0.0, 1.0);

    return (diffuse * occlusion + specular * specularOcclusion) * ambient.intensity;
}

/*!
 * ====================================================================================================
 * ====================================================================================================
 * =====================================          LIGHTS          =====================================
 * ====================================================================================================
 * ====================================================================================================
 */

/**
 * @returns: the share of the intensity of a point or a spot light reaching a point at a distance, its inverse square
 * windowed to fade out smoothly to 0 at the range of the light
 * @info: the inverse square is 1 / (d² + 1), bounded close to the light (the falloff of Real Shading in Unreal Engine 4)
 * @params:
 *    - d: the distance from the light to the point
 *    - range: the range of the light
 */
float attenuation (float d, float range) {
    float r = d / range;
    float window = clamp (1.0 - r * r * r * r, 0.0, 1.0);

    return window * window / (d * d + 1.0);
}

/**
 * @returns: the share of the light of a spot light reaching a point in the direction of its cone, 1 inside its full
 * light, 0 outside its light, fading out smoothly between them
 * @params:
 *    - light: the spot light
 *    - L: the unit direction from the point to the light
 */
float cone (SpotLight light, vec3 L) {
    return smoothstep (light.cosOuter, light.cosInner, dot (-L, light.direction));
}

/*!
 * ====================================================================================================
 * ====================================================================================================
 * =====================================          SHADOW          =====================================
 * ====================================================================================================
 * ====================================================================================================
 */

/**
 * The four lookups softening the edges of a shadow as 3x3 lookups a texel apart, each filtering four texels, would: along
 * an axis those weigh four texels by 1 - f, 1, 1 and f (f the place of the point between two centers of texels), the
 * weights two filtered lookups give when they are placed between the texels they share out
 * @params:
 *    - uv: the point in the shadow map, from 0 to 1
 *    - size: the size of the shadow map, in texels
 *    - at: the lookups: x and z along the first axis, y and w along the second one
 * @returns: the weights of the lookups at.xy, at.zy, at.xw and at.zw, summing to 1
 */
vec4 softTaps (vec2 uv, vec2 size, out vec4 at) {
    vec2 p = uv * size - 0.5;
    vec2 first = floor (p);
    vec2 f = p - first;

    vec2 w0 = 2.0 - f;
    vec2 w1 = 1.0 + f;
    at = vec4 (first - 0.5 + 1.0 / w0, first + 1.5 + f / w1) / size.xyxy;
    return vec4 (w0.x * w0.y, w1.x * w0.y, w0.x * w1.y, w1.x * w1.y) / 9.0;
}

/**
 * @returns: the fraction of the light of the direction light casting shadows reaching a point, 1 out of the cascades
 * @info: the point is looked up in the first cascade holding it, the finest; the cascades are fitted at the ticks of
 * the scene, so they may hold the view of the camera of an earlier tick, a point out of the finest being found in a
 * larger one
 * @info: the point is moved along its normal by a few texels of its cascade, and its depth biased, so the surface it
 * lies on does not shadow itself (acne); the 4x4 texels around it, looked up by softTaps, soften the edges of the
 * shadows (percentage closer filtering)
 * @params:
 *    - world: the point, in world space
 *    - normal: the unit normal of the surface at the point, or the direction offReached gives
 */
float shadowFactor (vec3 world, vec3 normal) {
    // a cascade covers a quarter of the atlas, the lookups of a point reading the texels around it, inside its tile
    float texel = 2.0 / float (textureSize (shadowMap, 0).x);
    float margin = texel * 1.5;

    for (uint c = 0 ; c < shadow.count ; c++) {
        vec3 p = world + normal * shadow.cascades [c].info.x * shadow.normalOffset;
        vec4 clip = shadow.cascades [c].viewProj * vec4 (p, 1.0);
        vec2 uv = clip.xy * 0.5 + 0.5;
        if (any (lessThan (uv, vec2 (margin))) || any (greaterThan (uv, vec2 (1.0 - margin))) || clip.z > 1.0) {
            continue;
        }

        vec2 tile = vec2 (float (c & 1u), float (c >> 1u));
        float depth = clip.z - shadow.bias;

        vec4 at;
        vec4 weights = softTaps ((tile + uv) * 0.5, vec2 (textureSize (shadowMap, 0)), at);
        return dot (weights, vec4 (texture (shadowMap, vec3 (at.xy, depth)), texture (shadowMap, vec3 (at.zy, depth)),
                                   texture (shadowMap, vec3 (at.xw, depth)), texture (shadowMap, vec3 (at.zw, depth))));
    }

    return 1.0;
}

/**
 * @returns: the face of the shadow of a point light seeing a direction from the light, along the axis of its largest
 * coordinate: 0 to 5 for +x, -x, +y, -y, +z, -z
 */
uint cubeFace (vec3 d) {
    vec3 a = abs (d);
    if (a.x >= a.y && a.x >= a.z) {
        return d.x >= 0.0 ? 0u : 1u;
    }

    if (a.y >= a.z) {
        return d.y >= 0.0 ? 2u : 3u;
    }

    return d.z >= 0.0 ? 4u : 5u;
}

/**
 * @returns: the fraction of the light of a point or a spot light reaching a point, 1 when the light is not shadowed by
 * the frame or the point is out of its views
 * @info: the point is looked up in the view seeing it, the face of the cube along the direction from the light for a
 * point light; it is moved along its normal and toward the light by a few texels of the view at its depth, the texels
 * growing with the distance to the light, so the surface it lies on does not shadow itself (acne); the 3x3 lookups
 * around it, each filtering four texels, soften the edges of the shadows as for the cascades, inside the tile of the
 * view (its margin holds the texels they read)
 * @params:
 *    - index: the index of the shadow of the light
 *    - world: the point, in world space
 *    - normal: as shadowFactor
 *    - lightPosition: the position of the light, in world space
 */
float localShadowFactor (uint index, vec3 world, vec3 normal, vec3 lightPosition) {
    LocalShadow shadow = localShadows.shadows [index];
    if (shadow.count == 0u) {
        return 1.0;
    }

    vec3 fromLight = world - lightPosition;
    uint v = shadow.first + (shadow.count > 1u ? cubeFace (fromLight) : 0u);
    LocalView view = localShadows.views [v];

    float depth = (view.viewProj * vec4 (world, 1.0)).w;
    if (depth <= 0.0) {
        return 1.0;
    }

    float texel = view.info.x * depth;
    vec3 p = world + normal * (texel * shadow.normalOffset) - normalize (fromLight) * (texel * shadow.bias);

    vec4 clip = view.viewProj * vec4 (p, 1.0);
    vec3 ndc = clip.xyz / clip.w;
    vec2 uv = ndc.xy * 0.5 + 0.5;
    if (any (lessThan (uv, vec2 (0.0))) || any (greaterThan (uv, vec2 (1.0))) || ndc.z > 1.0) {
        return 1.0;
    }

    vec2 texelStep = 1.0 / vec2 (textureSize (localShadowMap, 0));
    vec2 center = view.tile.xy + uv * view.tile.zw;
    vec2 low = view.tile.xy + texelStep * 0.5;
    vec2 high = view.tile.xy + view.tile.zw - texelStep * 0.5;

    vec4 at;
    vec4 weights = softTaps (center, vec2 (textureSize (localShadowMap, 0)), at);
    at = clamp (at, low.xyxy, high.xyxy);
    return dot (weights, vec4 (texture (localShadowMap, vec3 (at.xy, ndc.z)), texture (localShadowMap, vec3 (at.zy, ndc.z)),
                               texture (localShadowMap, vec3 (at.xw, ndc.z)), texture (localShadowMap, vec3 (at.zw, ndc.z))));
}

/*!
 * ====================================================================================================
 * ====================================================================================================
 * ====================================          LIT BY          ====================================
 * ====================================================================================================
 * ====================================================================================================
 */

/**
 * @returns: the light a point reflects toward the eye under the light reaching it from all around, the one of the environment
 * when it lights the scene, the ambient colour otherwise
 * @params:
 *    - s: the surface at the point
 *    - occlusion: the share of this light reaching the point
 */
vec3 shadeIndirect (LitSurface s, float occlusion) {
    return ambient.lit != 0u ? shadeEnvironment (s, occlusion) : shadeAmbient (s) * occlusion;
}

/**
 * @returns: a colour and the light a point reflects toward the eye, lit by the direction lights: one sum, held in the registers once
 * @params:
 *    - s: the surface at the point, held (see hold)
 *    - position: the point, in world space
 *    - color: the colour the light is added to
 */
vec3 shadeDirections (LitSurface s, vec3 position, vec3 color) {
    for (uint i = 0 ; i < directionLights.nbLights ; i++) {
        DirectionLight light = directionLights.lights [i];

        vec3 L = -light.direction;
        if (dot (s.N, L) <= 0.0) {
            continue;
        }

        float lit = 1.0;
        if (shadow.count != 0 && i == shadow.light) {
            lit = shadowFactor (position, s.N);
        }

        color += shade (s, L, light.color * light.intensity * lit);
    }

    return color;
}

/**
 * @returns: the light a point reflects toward the eye, lit by a point light
 * @params:
 *    - s: the surface at the point
 *    - position: the point, in world space
 *    - i: the index of the light
 */
vec3 shadePoint (LitSurface s, vec3 position, uint i) {
    PointLight light = pointLights.lights [i];

    vec3 toLight = light.position - position;
    float d = length (toLight);
    if (d >= light.range) {
        return vec3 (0.0);
    }

    vec3 L = toLight / max (d, 1e-4);
    if (dot (s.N, L) <= 0.0) {
        return vec3 (0.0);
    }

    float lit = 1.0;
    if (light.shadow != NO_SHADOW) {
        lit = localShadowFactor (light.shadow, position, s.N, light.position);
    }

    return shade (s, L, light.color * light.intensity * attenuation (d, light.range) * lit);
}

/**
 * @returns: the light a point reflects toward the eye, lit by a spot light (see shadePoint)
 */
vec3 shadeSpot (LitSurface s, vec3 position, uint i) {
    SpotLight light = spotLights.lights [i];

    vec3 toLight = light.position - position;
    float d = length (toLight);
    if (d >= light.range) {
        return vec3 (0.0);
    }

    vec3 L = toLight / max (d, 1e-4);
    float share = attenuation (d, light.range) * cone (light, L);
    if (share <= 0.0 || dot (s.N, L) <= 0.0) {
        return vec3 (0.0);
    }

    if (light.shadow != NO_SHADOW) {
        share *= localShadowFactor (light.shadow, position, s.N, light.position);
    }

    return shade (s, L, light.color * light.intensity * share);
}

/*!
 * The light going through the thin surfaces, apart from what the lights make a point reflect: these loops follow the others, which
 * hold all a graphics card runs 32 pixels at a time with, and only the thin surfaces pay for them
 */

/**
 * @returns: the light of the directional lights going through a thin surface
 * @params: as shadeDirections
 */
vec3 throughDirections (LitSurface s, vec3 position) {
    vec3 color = vec3 (0.0);
    for (uint i = 0 ; i < directionLights.nbLights ; i++) {
        DirectionLight light = directionLights.lights [i];

        vec3 L = -light.direction;
        float share = goneThrough (s, L);
        if (share < LEAST_THROUGH) {
            continue;
        }

        if (shadow.count != 0 && i == shadow.light) {
            share *= shadowFactor (position, offReached (s, L));
        }

        color += light.color * (light.intensity * share);
    }

    return color * unpackColor (s.through);
}

/**
 * @returns: the light of a point light going through a thin surface
 * @params: as shadePoint
 */
vec3 throughPoint (LitSurface s, vec3 position, uint i) {
    PointLight light = pointLights.lights [i];

    vec3 toLight = light.position - position;
    float d = length (toLight);
    vec3 L = toLight / max (d, 1e-4);
    float share = d >= light.range ? 0.0 : goneThrough (s, L);
    if (share < LEAST_THROUGH) {
        return vec3 (0.0);
    }

    if (light.shadow != NO_SHADOW) {
        share *= localShadowFactor (light.shadow, position, offReached (s, L), light.position);
    }

    return unpackColor (s.through) * light.color * (light.intensity * attenuation (d, light.range) * share);
}

/**
 * @returns: the light of a spot light going through a thin surface
 * @params: as shadeSpot
 */
vec3 throughSpot (LitSurface s, vec3 position, uint i) {
    SpotLight light = spotLights.lights [i];

    vec3 toLight = light.position - position;
    float d = length (toLight);
    vec3 L = toLight / max (d, 1e-4);
    float share = d >= light.range ? 0.0 : goneThrough (s, L) * cone (light, L);
    if (share < LEAST_THROUGH) {
        return vec3 (0.0);
    }

    if (light.shadow != NO_SHADOW) {
        share *= localShadowFactor (light.shadow, position, offReached (s, L), light.position);
    }

    return unpackColor (s.through) * light.color * (light.intensity * attenuation (d, light.range) * share);
}
