// The g-buffer of the metallic/roughness materials, compiled by pbr.frag, reading their maps in one array of textures, and
// by pbr_bound.frag (BALDER_BOUND_MAPS), the maps bound one by one: on a device which cannot index such an array, and for the
// materials made as graphs (BALDER_GRAPH, see SurfaceShader); and of the forward pass drawing the blended ones (BALDER_FORWARD,
// compiled by pbr_forward.frag and pbr_bound_forward.frag), the same surface being lit there rather than written in the g-buffer;
// the surfaces tessellated (BALDER_RELIEF, compiled by the *_relief.frag), whose heights moved the geometry already (see
// tessel/evaluation.glsl); the materials cut out by the alpha of their base colour (BALDER_CUT, compiled by pbr_cut.frag) are those of the instances of
// the fields only (see InstancedMesh3D), the others drawing no hole

layout (location = 0) in vec3 inNormals;
layout (location = 1) in vec2 inUV;

// The cross-fade of the draw, see the vertex shader
layout (location = 2) flat in vec2 inFade;

// The material of the object
layout (location = 3) flat in uint inMaterial;

// The tangent in world space, its handedness in w
layout (location = 4) in vec4 inTangents;

// The position in the clip space of the camera, unjittered, at this frame and at the frame before
layout (location = 5) in vec4 inCurrent;
layout (location = 6) in vec4 inPrevious;

#ifdef BALDER_DEBUG
// The debug view of the camera, the word of the instance, the cluster drawn and the level of detail, see the vertex shader
layout (location = 7) flat in uvec4 inDebug;
#endif

// The position in world space, from the eye
layout (location = 8) in vec3 inFromEye;

#ifdef BALDER_RELIEF
// Where the noise of the relief is read
layout (location = 9) in vec3 inRest;
#endif

#ifdef BALDER_FORWARD
// The light of the surface, times what it hides of what is behind it, which alpha holds: the surfaces drawn from the farthest to
// the closest are laid over each other, then over the scene by the composition
layout (location = 0) out vec4 radiance;

#include "../lighting/lighting.glsl"

// The depth of the g-buffer, hiding the surfaces behind it: the pass has no depth of its own
layout (set = LIGHTING_SET, binding = 3) uniform sampler2D sceneDepth;
#else
// The normal, folded by octEncode
layout (location = 0) out vec2 normals;

// The base colour, and the occlusion in alpha
layout (location = 1) out vec4 albedo;
layout (location = 2) out uint materialID;

// The metalness and the roughness, multiplying the factors of the material
layout (location = 3) out vec2 surface;

// The emissive colour, multiplying the emissive colour of the material, and the translucency in alpha, multiplying its own
layout (location = 4) out vec4 emissive;

// The motion of the fragment since the frame before, in texture coordinates, the jitter of the projection left out
layout (location = 5) out vec2 velocity;
#endif

#ifdef BALDER_BOUND_MAPS
// The maps of the materials drawn together, those a material has not being white (the normal map flat)
layout (set = 0, binding = 2) uniform sampler2D baseColorMap;

// The roughness in green, the metalness in blue, as glTF packs them
layout (set = 0, binding = 3) uniform sampler2D metallicRoughnessMap;
layout (set = 0, binding = 4) uniform sampler2D normalMap;
layout (set = 0, binding = 5) uniform sampler2D occlusionMap;
layout (set = 0, binding = 6) uniform sampler2D emissiveMap;
layout (set = 0, binding = 8) uniform sampler2D heightMap;

// How much light goes through, in red
layout (set = 0, binding = 9) uniform sampler2D translucencyMap;
#else
// The images of the materials of the scene (see ImageTable), the index 0 being no image
layout (set = 2, binding = 0) uniform sampler2D images [4096];
#endif

#include "material.glsl"

#ifdef BALDER_CUT
#include "cut.glsl"
#endif

#ifdef BALDER_RELIEF
#include "../tessel/relief.glsl"
#endif

// The bits of the material word set when the object is outlined, and dimmed, the other bits holding its material
const uint OBJECT_FLAGS = 0xC0000000u;

#ifdef BALDER_DEBUG
// The first debug view of a channel of the materials (see DebugView), shaded by the composition from the materials
const uint FIRST_CHANNEL_VIEW = 5u;

// The debug view of the edges of the triangles, the g-buffer holding the colour of each triangle as for TRIANGLES, the
// composition drawing the edges where it changes
const uint WIREFRAME_VIEW = 4u;
#endif

#if defined (BALDER_GRAPH) || defined (BALDER_FORWARD)
// The camera, laid out as the vertex shader reads it
layout (set = 1, binding = 0) uniform Camera {
    mat4 proj;
    mat4 view;
    mat4 viewProj;
    vec3 eyePos;
    float exposure;
    mat4 prevViewProj;
    uint debugView;

#ifdef BALDER_GRAPH
    // The seconds the scene was ticked for
    float time;
#endif
} camera;
#endif

/**
 * The threshold of a pixel in a 4x4 ordered dithering matrix, in (0, 1)
 */
float ditherThreshold (vec2 pixel) {
    const float bayer [16] = float [16] (0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
    ivec2 p = ivec2 (pixel) & 3;
    return (bayer [p.y * 4 + p.x] + 0.5) / 16.0;
}

/**
 * Discard the pixels a cross-fade gives to the other level: the incoming level takes the pixels whose threshold is
 * under the progress, the outgoing level keeps the others, so the two levels never overlap nor leave a hole
 */
void crossFade () {
    if (inFade.y > 0.5) {
        bool incoming = inFade.y > 1.5;
        if ((ditherThreshold (gl_FragCoord.xy) < inFade.x) != incoming) {
            discard;
        }
    }
}

/**
 * @returns: a direction folded onto the octahedron |x| + |y| + |z| = 1, its lower half unfolded over the corners of the
 * square [-1, 1]², so it fits in two channels (the composition unfolds it back)
 */
vec2 octEncode (vec3 n) {
    n /= max (abs (n.x) + abs (n.y) + abs (n.z), 1e-8);
    if (n.z < 0.0) {
        return (1.0 - abs (n.yx)) * vec2 (n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
    }

    return n.xy;
}

/**
 * @returns: the normal of the surface at the fragment, its interpolated normal bent by a texel of a normal map, its slopes
 * scaled by a strength
 * @info: the tangent space is the tangent, along the growing u, the bitangent, along the growing v, which runs down the
 * images (the texture coordinates of the meshes start at the top left), and the normal; the normal maps point their y up
 * the images (as glTF and OpenGL read them), against the bitangent; the handedness flips the bitangent where the
 * texture is mirrored
 */
vec3 bentNormal (vec3 texel, float strength) {
    vec3 N = normalize (inNormals);

    // the tangent made perpendicular to the interpolated normal; none where the texture coordinates are degenerate
    vec3 T = inTangents.xyz - N * dot (N, inTangents.xyz);
    if (dot (T, T) < 1e-12 || any (isnan (T))) {
        return N;
    }

    T = normalize (T);
    vec3 B = cross (N, T) * (inTangents.w < 0.0 ? -1.0 : 1.0);

    vec3 m = texel * 2.0 - 1.0;
    m.xy *= strength;
    return normalize (T * m.x - B * m.y + N * m.z);
}

/**
 * @returns: the motion of the fragment since the frame before, in texture coordinates (half the motion in normalized
 * device coordinates); a point behind the camera in the frame before moves out of the image
 */
vec2 motion () {
    vec2 current = inCurrent.xy / inCurrent.w;
    vec2 previous = inPrevious.xy / max (inPrevious.w, 1e-6);
    return (current - previous) * 0.5;
}

// What a material writes in the g-buffer, the factors of the material multiplying it in the composition but its normal
struct Surface {
    vec3 baseColor;

    // How much the surface hides what is behind it, read by the forward pass only
    float opacity;
    float occlusion;
    float metallic;
    float roughness;
    vec3 emissive;

    // How much of the light behind the surface goes through it, multiplying the factor of the material
    float translucency;

    // In world space
    vec3 normal;
};

// The changes of the texture coordinates to the next pixel across and down before the heights move them, which breaks them
// where a height hides another, and whether the material has heights
vec2 uvAcross, uvDown;
bool raised;

#ifdef BALDER_BOUND_MAPS
/**
 * @returns: the texel of a map of the material
 */
vec4 texel (sampler2D map, vec2 uv) {
    return raised ? textureGrad (map, uv, uvAcross, uvDown) : texture (map, uv);
}

/**
 * @returns: true iff the material has a height map, the one standing for none being a single texel
 */
bool hasHeights (Material mat) {
    return mat.heightDepth > 0.0 && textureSize (heightMap, 0).x > 1;
}

/**
 * @returns: the height of the surface, 1 at its top and 0 at its bottom, read in a level of the height map
 */
float heightAt (Material mat, vec2 uv, float level) {
    return textureLod (heightMap, uv, level).r;
}

/**
 * @returns: the level of the height map the pixel reads, in x, then the size of this level in texels
 */
vec3 heightLevel (Material mat, vec2 uv) {
    float level = textureQueryLod (heightMap, uv).x;
    return vec3 (level, vec2 (textureSize (heightMap, int (level))));
}

/**
 * @returns: the surface the maps of the material give
 */
Surface mappedSurface (Material mat, vec2 uv) {
    vec4 metallicRoughness = texel (metallicRoughnessMap, uv);

    Surface s;
    vec4 base = texel (baseColorMap, uv);
    s.baseColor = base.rgb;
    s.opacity = base.a;
    s.occlusion = texel (occlusionMap, uv).r;
    s.metallic = metallicRoughness.b;
    s.roughness = metallicRoughness.g;
    s.emissive = texel (emissiveMap, uv).rgb;
    s.translucency = mat.translucency > 0.0 ? texel (translucencyMap, uv).r : 1.0;
    s.normal = bentNormal (texel (normalMap, uv).xyz, mat.normalStrength);
    return s;
}
#else
/**
 * @returns: the texel of an image of the scene, or a value for the index 0
 * @info: the index is the same for a whole triangle, so the derivatives picking the level of the image hold in the branch
 */
vec4 texel (uint image, vec2 uv, vec4 none) {
    if (image == 0u) {
        return none;
    }

    return raised ? textureGrad (images [nonuniformEXT (image)], uv, uvAcross, uvDown)
                  : texture (images [nonuniformEXT (image)], uv);
}

/**
 * @returns: true iff the material has a height map
 */
bool hasHeights (Material mat) {
    return mat.heightDepth > 0.0 && mat.heightImage != 0u;
}

/**
 * @returns: the height of the surface, 1 at its top and 0 at its bottom, read in a level of the height map
 */
float heightAt (Material mat, vec2 uv, float level) {
    return textureLod (images [nonuniformEXT (mat.heightImage)], uv, level).r;
}

/**
 * @returns: the level of the height map the pixel reads, in x, then the size of this level in texels
 */
vec3 heightLevel (Material mat, vec2 uv) {
    float level = textureQueryLod (images [nonuniformEXT (mat.heightImage)], uv).x;
    return vec3 (level, vec2 (textureSize (images [nonuniformEXT (mat.heightImage)], int (level))));
}

/**
 * @returns: the surface the maps of the material give
 */
Surface mappedSurface (Material mat, vec2 uv) {
    vec4 metallicRoughness = texel (mat.metallicRoughnessImage, uv, vec4 (1.0));

    Surface s;
    vec4 base = texel (mat.baseColorImage, uv, vec4 (1.0));
    s.baseColor = base.rgb;
    s.opacity = base.a;
    s.occlusion = texel (mat.occlusionImage, uv, vec4 (1.0)).r;
    s.metallic = metallicRoughness.b;
    s.roughness = metallicRoughness.g;
    s.emissive = texel (mat.emissiveImage, uv, vec4 (1.0)).rgb;
    s.translucency = mat.translucency > 0.0 ? texel (mat.translucencyImage, uv, vec4 (1.0)).r : 1.0;
    s.normal = bentNormal (texel (mat.normalImage, uv, vec4 (0.5, 0.5, 1.0, 1.0)).xyz, mat.normalStrength);
    return s;
}
#endif

// The fewest and the most heights read along the way of the eye under the surface
const float FEWEST_HEIGHTS = 4.0;
const float MOST_HEIGHTS = 24.0;

// The least cosine between the eye and the normal the way under the surface is computed with: the more it is grazing, the
// longer the way, the heights read being then too far from each other
const float LEAST_FACING = 0.15;

/**
 * @returns: the texture coordinates where the eye meets the surface the heights of the material make under its geometry
 * (parallax occlusion mapping): the heights are read along the way of the eye until it is under one, the crossing being
 * found between the last two
 * @info: the way is turned in texture coordinates by their derivatives in world space, the depth being in world units
 * whatever the tiling and the scale of the object. It fades out where it is no more than a few pixels, far away
 */
vec2 seenThrough (Material mat, vec2 uv) {
    vec3 across = dFdx (inFromEye), down = dFdy (inFromEye);
    float pixel = max (min (length (across), length (down)), 1e-9);
    float depth = mat.heightDepth * smoothstep (1.0, 4.0, mat.heightDepth / pixel);

    // read here, the derivatives being undefined past a branch
    vec3 level = heightLevel (mat, uv);

    vec3 N = normalize (inNormals);
    vec3 alongAcross = cross (down, N), alongDown = cross (N, across);
    float area = dot (across, alongAcross);
    if (depth <= 0.0 || abs (area) < 1e-20) {
        return uv;
    }

    // the way of the eye along the surface as it goes down to the bottom, then in texture coordinates
    vec3 toEye = normalize (-inFromEye);
    float facing = dot (N, toEye);
    vec3 way = (N * facing - toEye) * depth / max (facing, LEAST_FACING);
    vec2 shift = (uvAcross * dot (way, alongAcross) + uvDown * dot (way, alongDown)) / area;

    float count = ceil (clamp (length (shift * level.yz), FEWEST_HEIGHTS, MOST_HEIGHTS));
    float before = 1.0 - heightAt (mat, uv, level.x), at = 0.0;
    for (float i = 1.0; i <= count; i += 1.0) {
        float next = i / count;
        float gap = 1.0 - heightAt (mat, uv + shift * next, level.x) - next;
        if (gap <= 0.0) {
            return uv + shift * mix (at, next, before / max (before - gap, 1e-6));
        }

        before = gap;
        at = next;
    }

    return uv + shift;
}

#ifdef BALDER_RELIEF
/**
 * @returns: a normal of the surface bent along the slopes of the noise of its relief, down to those smaller than the triangles
 * @info: the slopes are turned in world space by the derivatives of the place the noise is read at, as seenThrough does
 */
vec3 reliefNormal (Material mat, vec3 normal) {
    vec3 across = dFdx (inFromEye), down = dFdy (inFromEye);
    vec3 restAcross = dFdx (inRest), restDown = dFdy (inRest);
    float pixel = max (min (length (across), length (down)), 1e-9);
    float drawn = drawnPart (mat.noiseDepth, pixel);

    vec3 N = normalize (inNormals);
    vec3 alongAcross = cross (down, N), alongDown = cross (N, across);
    float area = dot (across, alongAcross);
    if (drawn <= 0.0 || mat.tessellation <= 1.0 || abs (area) < 1e-20) {
        return normal;
    }

    float apart = max (mat.noiseSize, 1e-4);
    float footprint = max (length (restAcross), length (restDown)) / apart;
    vec3 slope = drawn * mat.noiseDepth / apart * cracks (inRest / apart, footprint, 0.0).yzw;
    return normalize (normal + (alongAcross * dot (slope, restAcross) + alongDown * dot (slope, restDown)) / area);
}
#endif

#ifdef BALDER_GRAPH
// The position in world space, for the graph of the material (see SurfaceShader)
vec3 inPosition = inFromEye + camera.eyePos;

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
#endif

#ifdef BALDER_DEBUG
// The cluster of a command drawing a whole level
const uint NO_CLUSTER = 0xffffffffu;

// The number of triangles of a cluster, the clusters of a level following each other from its first triangle
const uint CLUSTER_TRIANGLES = 64u;

/**
 * @returns: a value mixing the bits of another (lowbias32)
 */
uint hash (uint x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

/**
 * @returns: a bright colour picked by a hash
 */
vec3 hashColor (uint h) {
    return vec3 (h & 0xffu, (h >> 8) & 0xffu, (h >> 16) & 0xffu) / 255.0 * 0.75 + 0.25;
}

/**
 * @returns: the colour of the fragment in the debug view of the camera: its triangle, its cluster (a run of
 * CLUSTER_TRIANGLES triangles of the level when the level is drawn whole), or its level of detail, from green to magenta
 */
vec3 debugColor () {
    uint word = inDebug.y, cluster = inDebug.z, primitive = uint (gl_PrimitiveID);
    if (inDebug.x == 1u || inDebug.x == WIREFRAME_VIEW) {
        uint id = cluster == NO_CLUSTER ? primitive : hash (cluster) + primitive;
        return hashColor (hash (word * 0x9e3779b9u + id));
    }

    if (inDebug.x == 2u) {
        uint id = cluster == NO_CLUSTER ? primitive / CLUSTER_TRIANGLES : cluster;
        return hashColor (hash (word * 0x9e3779b9u + id));
    }

    const vec3 levels [6] = vec3 [6] (vec3 (0.1, 0.8, 0.1), vec3 (0.6, 0.85, 0.1), vec3 (0.95, 0.85, 0.1),
                                      vec3 (1.0, 0.5, 0.05), vec3 (0.9, 0.1, 0.1), vec3 (0.8, 0.1, 0.8));
    return levels [min (inDebug.w, 5u)];
}
#endif

#ifdef BALDER_FORWARD
// The way a surface is blended as glass (see BlendMode): its reflections stay as strong however little it hides
const uint BLEND_GLASS = 2u;

// The bit of the material word set when the object is dimmed
const uint DIMMED = 0x40000000u;

/**
 * @returns: the depth in the view of the camera of a point, from its depth
 */
float viewDepth (float d) {
    mat4 p = camera.proj;
    return (p [3][2] - d * p [3][3]) / (d * p [2][3] - p [2][2]);
}

/**
 * @returns: the light of a blended surface times what it hides, and in alpha what it hides: nothing behind the g-buffer, and less
 * and less as it comes close to it
 */
vec4 blended (Material mat, Surface s) {
    float behind = texelFetch (sceneDepth, ivec2 (gl_FragCoord.xy), 0).x;
    if (gl_FragCoord.z >= behind) {
        discard;
    }

    float fade = 1.0;
    Surface s = mappedSurface (mat, uv);

    if (mat.softness > 0.0) {
        fade = clamp (abs (viewDepth (behind) - viewDepth (gl_FragCoord.z)) / mat.softness, 0.0, 1.0);
    }

    vec3 V = normalize (-inFromEye);
    vec3 baseColor = s.baseColor * mat.baseColor;
    vec3 emitted = s.emissive * mat.emissive * mat.emissiveStrength;
    float metallic = s.metallic * mat.metallic, roughness = s.roughness * mat.roughness;
    float occlusion = mix (1.0, s.occlusion, mat.occlusion);
    float opacity = clamp (s.opacity * mat.opacity, 0.0, 1.0);

#ifdef BALDER_DEBUG
    // the debug views show the surface alone, hiding all that is behind it
    if (camera.debugView >= FIRST_CHANNEL_VIEW) {
        return vec4 (channel (camera.debugView, baseColor, roughness, metallic, s.normal, occlusion, emitted), 1.0);
    }

    if (camera.debugView != 0u) {
        return vec4 (debugColor () * (0.3 + 0.7 * max (dot (s.normal, V), 0.0)), 1.0);
    }
#endif

    LitSurface lit;
    lit.N = normalize (s.normal);
    lit.V = V;
    lit.roughness = roughness;
    lit.diffuse = baseColor * (1.0 - metallic);
    lit.F0 = mix (vec3 (0.08 * mat.specular), baseColor, metallic);
    letThrough (lit, s.translucency * mat.translucency, mat.translucencyColor);

    // the light glass does not reflect goes through it but for what its colour stops: only what it scatters follows its opacity,
    // and what it reflects is hidden from behind it
    bool isGlass = mat.blend == BLEND_GLASS;
    float hidden = opacity;
    if (isGlass) {
        lit.diffuse *= opacity;
        lit.through = packColor (unpackColor (lit.through) * opacity);
        vec3 F = lit.F0 + (1.0 - lit.F0) * pow (1.0 - max (dot (lit.N, V), 0.0), 5.0) * (1.0 - roughness);
        hidden = mix (opacity, 1.0, max (max (F.r, F.g), F.b));
    }

    // the depth of the screen is not the one of the surface: no screen-space occlusion shades it
    vec3 position = inFromEye + camera.eyePos;
    vec3 color = shadeIndirect (lit, occlusion) + emitted;

    hold (lit);
    color = shadeDirections (lit, position, color);
    for (uint i = 0u ; i < pointLights.nbLights ; i++) color += shadePoint (lit, position, i);
    for (uint i = 0u ; i < spotLights.nbLights ; i++) color += shadeSpot (lit, position, i);

    if (isThin (lit)) {
        color += throughDirections (lit, position);
        for (uint i = 0u ; i < pointLights.nbLights ; i++) color += throughPoint (lit, position, i);
        for (uint i = 0u ; i < spotLights.nbLights ; i++) color += throughSpot (lit, position, i);
    }

#ifdef BALDER_DEBUG
    if ((inMaterial & DIMMED) != 0u) color = dimmed (color);
#endif

    return vec4 (isGlass ? color : color * opacity, hidden) * fade;
}
#endif

void main() {
    crossFade ();

    Material mat = materials [inMaterial & ~OBJECT_FLAGS];
    vec2 uv = inUV * mat.tiling + mat.offset;

    uvAcross = dFdx (uv);
    uvDown = dFdy (uv);
    raised = gl_FrontFacing && hasHeights (mat);
#ifdef BALDER_RELIEF
    raised = raised && mat.tessellation <= 1.0;
#endif
    if (raised) {
        uv = seenThrough (mat, uv);
    }

#ifdef BALDER_CUT
    if (mat.baseColorImage != 0u
        && isHole (texel (mat.baseColorImage, uv, vec4 (1.0)).a, textureQueryLod (images [nonuniformEXT (mat.baseColorImage)], uv).x)) {
        discard;
    }
#endif

#ifdef BALDER_GRAPH
    applyGraph (mat, uv, s);
#endif

#ifdef BALDER_RELIEF
    s.normal = reliefNormal (mat, s.normal);
#endif

    // the other side of a sheet, drawn for the materials cut out and those light goes through only: it is lit on its own side, but
    // for the normals that are not those of the face, a blade of grass lit as the ground it stands on being the same from both
    if (!gl_FrontFacing) {
        vec3 face = normalize (cross (dFdx (inFromEye), dFdy (inFromEye)));
        if (abs (dot (face, s.normal)) > 0.6) {
            s.normal = -s.normal;
        }
    }

#ifdef BALDER_FORWARD
    radiance = blended (mat, s);
#else
    normals = octEncode (s.normal);
    albedo = vec4 (s.baseColor, s.occlusion);
    surface = vec2 (s.metallic, s.roughness);
    emissive = vec4 (s.emissive, s.translucency);

#ifdef BALDER_DEBUG
    // the debug views of the geometry show a flat colour, the composition lighting it from the eye
    if (inDebug.x != 0u && inDebug.x < FIRST_CHANNEL_VIEW) {
        albedo = vec4 (debugColor (), 1.0);
        surface = vec2 (0.0, 1.0);
        emissive = vec4 (0.0);
    }
#endif

    materialID = inMaterial;
    velocity = motion ();
#endif
}
