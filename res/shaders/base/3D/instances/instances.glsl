// The instances of a field of a mesh drawn without a node for each (see InstancedMesh3D), shared by the pass finding those seen
// (scatter.comp) and by the shaders drawing them (instances.vert, shadow.vert)
// @assume: INSTANCES_SET is the descriptor set of the bindings below, VISIBLE_ACCESS how the shader reads the instances seen

// Where an instance is, in the space of the node of the field (see InstancePlace)
struct Place {
    vec3 position;
    float scale;

    // A unit quaternion
    vec4 turn;
};

layout (std430, set = INSTANCES_SET, binding = 0) readonly buffer Places {
    Place places [];
};

// The levels of detail of a mesh drawn at most, then the views drawing a field: the camera, and the cascades of the shadow map
const uint LEVELS = 4u;
const uint VIEWS = 5u;

// What a field is for a frame (see FieldParams)
layout (std430, set = INSTANCES_SET, binding = 1) readonly buffer Field {
    // The node, and where the frame before drew it
    mat4 world;
    mat4 worldBefore;

    // The eye, and in w the largest scale of the node
    vec4 eye;

    // The centre and the radius of the sphere around the mesh, in its space
    vec4 sphere;

    // How far from the eye they begin, how far they end (0 for no end), the share of them gone before the end, and how far
    // they cast shadows
    vec4 reach;

    // The errors of the levels of detail after the first one, in the space of the mesh
    vec4 errors;

    // The pixels a metre covers a metre away from the eye, the error drawn at most in pixels, how far the wind moves the top of
    // the mesh, and the height of its top, in the space of the mesh
    vec4 detail;

    // The wind in metres a second and the seconds of the scene, for this frame then for the one before
    vec4 wind;
    vec4 windBefore;

    // The number of instances, of chunks of them, of parts of the mesh, and of levels of detail
    uvec4 counts;

    // The planes of the volume each view sees, their normals towards the inside
    vec4 planes [30];
} field;

// The instances seen, those of each level for the camera, then those of each cascade: the index of the place in the low bits,
// then the fade
layout (std430, set = INSTANCES_SET, binding = 2) VISIBLE_ACCESS buffer Visible {
    uint visible [];
};

const uint FADE_SHIFT = 26u;
const uint PLACE_MASK = (1u << FADE_SHIFT) - 1u;

// The steps of a fade, and the bit of the fade of an instance taking the place of another field ending there
const uint FADE_STEPS = 32u;
const uint COMPLEMENT = 32u;

/**
 * @returns: a value in [0, 1[ of an instance, the same at each frame
 */
float valueOf (uint x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return float (x >> 8) / 16777216.0;
}

/**
 * @returns: a vector turned by a unit quaternion
 */
vec3 turned (vec4 q, vec3 v) {
    return v + 2.0 * cross (q.xyz, cross (q.xyz, v) + q.w * v);
}

/**
 * @returns: how far the wind moves a point of an instance, in the world: its foot stays, its top goes the farthest, by gusts
 * crossing the field, each instance trembling by itself
 * @params:
 *    - foot: where the instance stands, in the world
 *    - height: the height of the point over the foot, and the one of the top, in metres
 *    - wind: the wind and the time
 */
vec3 swayOf (uint index, vec3 foot, float height, float top, vec4 wind) {
    float speed = length (wind.xyz);
    if (field.detail.z <= 0.0 || speed < 1e-3 || top <= 0.0 || height <= 0.0) {
        return vec3 (0.0);
    }

    vec3 along = wind.xyz / speed;
    float own = valueOf (index) * 6.2831853;
    float gust = dot (foot, along) * 0.35 - wind.w * (0.8 + 0.12 * speed);
    float strength = 0.6 + 0.3 * sin (gust) + 0.15 * sin (gust * 2.7 + own * 0.3) + 0.08 * sin (wind.w * 6.0 + own);

    // the field is told how its top goes in a wind of 10 metres a second
    float part = clamp (height / top, 0.0, 1.0);
    float bend = min (field.detail.z * speed * 0.1 * strength, 0.9) * top * part * part;
    return along * bend - vec3 (0.0, bend * bend / (2.0 * top), 0.0);
}

/**
 * @returns: where a point of the mesh is in the world for an instance
 * @params:
 *    - before: true for where the frame before drew it
 */
vec3 pointOf (uint index, vec3 point, bool before) {
    Place p = places [index];
    mat4 world = before ? field.worldBefore : field.world;
    float scale = p.scale * field.eye.w;
    vec3 foot = (world * vec4 (p.position, 1.0)).xyz;
    vec3 at = (world * vec4 (p.position + turned (p.turn, point) * p.scale, 1.0)).xyz;
    return at + swayOf (index, foot, point.y * scale, field.detail.w * scale, before ? field.windBefore : field.wind);
}
