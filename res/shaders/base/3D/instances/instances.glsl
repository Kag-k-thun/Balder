// The instances of a field of a mesh drawn without a node for each (see InstancedMesh3D), shared by the pass finding those seen
// (scatter.comp) and by the shaders drawing them (instances.vert, shadow.vert)
// @assume: INSTANCES_SET is the descriptor set of the bindings below, VISIBLE_ACCESS how the shader reads the instances seen

// Where an instance is, in the space of the node of the field (see InstancePlace)
struct Place {
    vec3 position;
    float scale;

    // A unit quaternion
    vec4 turn;

    // When it comes to its place and when it leaves it, in seconds of the clock of the field, 0 for one which never leaves. Read
    // by the fields whose instances fall alone
    vec2 span;
    vec2 pad;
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

    // The errors of the levels of detail after the first one, in the space of the mesh, and in w how far from the mesh its relief goes, in
    // world units
    vec4 errors;

    // The pixels a metre covers a metre away from the eye, the error drawn at most in pixels, how far the wind moves the top of
    // the mesh, and the height of its top, in the space of the mesh
    vec4 detail;

    // The wind in metres a second and the seconds of the scene, for this frame then for the one before
    vec4 wind;
    vec4 windBefore;

    // How far the wind shakes the ends of the boughs and the leaves, as a part of the height of the mesh
    vec4 flutter;

    // How the instances come to their place (see InstanceFall): how far along they are thrown, and how high in w; then the seconds
    // of the flight, those of the tip over, its angle, and the share of them coming out of the ground; then the clock for this
    // frame and for the one before, the turns made in the air, and 1 for a field whose instances fall, 0 for one where they stay
    vec4 thrown;
    vec4 tip;
    vec4 clock;

    // The number of instances, of chunks of them, of parts of the mesh, and of levels of detail
    uvec4 counts;

    // The planes of the volume each view sees, their normals towards the inside
    vec4 planes [30];

    // The view of the camera, then the size of its image in pixels and the levels of the depth pyramid hiding the instances from
    // it, 0 when nothing hides them
    mat4 viewProj;
    vec4 screen;

    // What turns the normals with the node
    mat4 normals;
} field;

// The instances seen, those of each level for the camera, then those of each cascade: the index of the place in the low bits,
// then the fade; and in y the gusts at its foot, for this frame in the low half and for the one before in the other, found once
// for all the points of the instance
layout (std430, set = INSTANCES_SET, binding = 2) VISIBLE_ACCESS buffer Visible {
    uvec2 visible [];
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
 * @returns: a smooth noise in [0, 1] over a plane, its hills a unit wide
 */
float hillsOf (vec2 at) {
    ivec2 cell = ivec2 (floor (at));
    vec2 in_ = at - vec2 (cell);
    in_ = in_ * in_ * (3.0 - 2.0 * in_);
    uvec2 c = uvec2 (cell);
    uint down = c.y * 0x9e3779b1u, next = down + 0x9e3779b1u;
    return mix (mix (valueOf (c.x + down), valueOf (c.x + 1u + down), in_.x), mix (valueOf (c.x + next), valueOf (c.x + 1u + next), in_.x), in_.y);
}

// The most a gust and the spring of a plant add up to, as a part of the bend the field is told (see FieldDraws::MOST_BEND)
const float MOST_BEND = 1.55;

// How a point moves in the wind, in the world: how far it goes, and how the surface there leans, as the sideways part of its tilt
struct Sway {
    vec3 off;
    vec3 lean;
};

/**
 * @returns: true iff a wind moves the instances
 */
bool isWindy (vec4 wind) {
    return field.detail.z + field.flutter.x > 0.0 && dot (wind.xyz, wind.xyz) >= 1e-6;
}

/**
 * @returns: how strong the gust at the foot of an instance is, from 0 to 1: large gusts, and smaller ones in them, going with the
 * wind. Their pace does not follow its speed: the time it would multiply grows without an end, and a change of the speed would
 * make them jump
 */
float gustAt (vec3 foot, vec4 wind) {
    if (!isWindy (wind)) {
        return 0.0;
    }

    vec2 ground = foot.xz - normalize (wind.xyz).xz * wind.w * 3.5;
    return smoothstep (0.2, 0.8, 0.7 * hillsOf (ground * 0.11) + 0.3 * hillsOf (ground * 0.43 + 17.0));
}

/**
 * @returns: how the wind moves a point of an instance: its foot stays, its top goes the farthest. Gusts cross the field, each
 * instance springs back at the pace of its height, and its boughs and its leaves shake, the farther from its stem the more
 * @params:
 *    - gust: the gust at its foot (see gustAt)
 *    - point: the point, in the space of the mesh
 *    - scale: the size of the instance in the world
 *    - wind: the wind and the time
 */
Sway swayOf (uint index, float gust, vec3 point, float scale, vec4 wind) {
    Sway sway = Sway (vec3 (0.0), vec3 (0.0));
    float speed = length (wind.xyz), top = field.detail.w * scale;
    if (!isWindy (wind) || top <= 0.0 || point.y <= 0.0) {
        return sway;
    }

    vec3 along = wind.xyz / speed, across = vec3 (-along.z, 0.0, along.x);
    float own = valueOf (index) * 6.2831853, time = wind.w;

    // a small plant springs back faster than a tall one
    float pace = time * 3.6 / sqrt (max (top, 0.15)) + own;
    float push = 0.3 + 0.95 * gust + (0.08 + 0.17 * gust) * sin (pace);
    float aside = (0.06 + 0.2 * gust) * sin (pace * 0.73 + own * 2.0);

    // the field is told how its top goes in a wind of 10 metres a second
    float part = clamp (point.y / field.detail.w, 0.0, 1.0);
    vec3 tilt = (along * push + across * aside) * min (field.detail.z * speed * 0.1, 0.6);
    float bend = length (tilt) * part * part;
    sway.off = (tilt * part * part - vec3 (0.0, bend * bend * 0.5, 0.0)) * top;
    sway.lean = tilt * 2.0 * part;

    // the boughs slowly, their leaves faster: waves running through the mesh, for what touches to stay together
    float reach = min (length (point.xz) / (0.6 * field.sphere.w), 1.0) * smoothstep (0.0, 0.35, part);
    float shaken = min (field.flutter.x * speed * 0.1, 0.25) * (0.35 + 0.65 * gust) * reach;
    if (shaken > 0.0) {
        vec3 q = point / field.sphere.w;
        vec3 boughs = sin (time * vec3 (1.9, 2.6, 2.2) + vec3 (dot (q, vec3 (4.0, 2.0, 3.0)), dot (q, vec3 (-3.0, 3.0, 4.0)), dot (q, vec3 (3.0, -2.0, 5.0))) + own);
        vec3 leaves = sin (time * vec3 (8.3, 10.7, 9.4) + vec3 (dot (q, vec3 (19.0, 11.0, 23.0)), dot (q, vec3 (-21.0, 17.0, 13.0)), dot (q, vec3 (13.0, -23.0, 17.0))) + own * 3.0);
        vec3 shake = boughs * 0.65 + leaves * 0.35;
        sway.off += shake * shaken * top;
        sway.lean += (boughs * 0.5 + leaves).xzy * vec3 (1.0, 0.0, 1.0) * min (shaken * 6.0, 0.35);
    }

    return sway;
}

/**
 * @returns: a normal in the world, leaning as the wind makes its surface do: the light runs over a field with the gusts
 */
vec3 swayed (vec3 normal, Sway sway) {
    return normal + sway.lean * normal.y - vec3 (0.0, dot (normal, sway.lean), 0.0);
}

/**
 * @returns: the turn by an angle around a unit axis
 */
vec4 turnBy (vec3 axis, float angle) {
    return vec4 (axis * sin (angle * 0.5), cos (angle * 0.5));
}

/**
 * @returns: the turn by q then by p
 */
vec4 turnedBy (vec4 p, vec4 q) {
    return vec4 (p.w * q.xyz + q.w * p.xyz + cross (p.xyz, q.xyz), p.w * q.w - dot (p.xyz, q.xyz));
}

/**
 * @returns: an instance at a time of the clock of its field, its scale 0 when it is not there: it is thrown from behind, turning
 * over, or comes out of the ground, lands on an edge, tips over onto its face, knocks and stops dead. Nothing slides
 * @params:
 *    - clock: the seconds of the clock
 *    - before: true for where the frame before drew it, one which was not there being where it came from
 */
Place placeAt (uint index, float clock, bool before) {
    Place p = places [index];
    if (field.clock.w == 0.0) {
        return p;
    }

    float t = clock - p.span.x;
    if (!before && (t <= 0.0 || (p.span.y > 0.0 && clock >= p.span.y))) {
        p.scale = 0.0;
        return p;
    }

    // a big one is slower
    t = max (t, 0.0) / (0.7 + 0.3 * sqrt (p.scale));
    float knock = field.tip.y * 0.6;
    if (t >= field.tip.x + field.tip.y + knock) {
        return p;
    }

    float own = valueOf (index), other = valueOf (index + 7919u);
    vec3 along = field.thrown.xyz;
    float far = max (length (along), 1e-4);
    vec3 way = along / far;
    vec3 axis = normalize (cross (vec3 (0.0, 1.0, 0.0), way) + way * (other - 0.5) * 0.7);

    // the edge it lands on, behind it: it tips over forward onto its face
    float half_ = field.sphere.w * p.scale * 0.577;
    vec3 centre = p.position + turned (p.turn, field.sphere.xyz) * p.scale;
    vec3 edge = centre - (way + vec3 (0.0, 1.0, 0.0)) * half_;
    float most = field.tip.z * (0.6 + 0.8 * own);
    float angle, lift = 0.0;
    vec3 off = vec3 (0.0);
    float landed = t - field.tip.x;
    if (landed >= field.tip.y) {
        // the knock: it lifts a little, once, and stops
        float k = (landed - field.tip.y) / knock;
        angle = most * 0.28 * k * (1.0 - k);
    } else if (landed >= 0.0) {
        float k = landed / field.tip.y;
        angle = most * (1.0 - k * k);
    } else {
        float k = t / field.tip.x;
        angle = most;
        if (other < field.tip.w) {
            // out of the ground, pushed at once, a little too high
            float up = 1.0 - exp (-k * 6.0) * cos (k * 7.0) * (1.0 - k);
            off = vec3 (0.0, -2.4 * half_ * (1.0 - up), 0.0);
        } else {
            off = -along * (0.35 + 0.9 * own) * (1.0 - k);
            lift = field.thrown.w * (0.5 + 0.8 * own) * ((1.0 - k) * 0.6 + 3.2 * k * (1.0 - k));
            angle += field.clock.z * 6.2831853 * (0.4 + own) * (1.0 - k);
        }
    }

    vec4 back = turnBy (axis, -angle);
    vec3 at = edge + turned (back, centre - edge) + off + vec3 (0.0, lift, 0.0);
    p.turn = turnedBy (back, p.turn);
    p.position = at - turned (p.turn, field.sphere.xyz) * p.scale;
    return p;
}

/**
 * @returns: where a point of the mesh is in the world for an instance
 * @params:
 *    - p: where the instance is then (see placeAt)
 *    - gusts: those at its foot, as they are kept in visible
 *    - before: true for where the frame before drew it
 *    - sway: set to how the wind moves it there
 */
vec3 pointOf (uint index, Place p, uint gusts, vec3 point, bool before, out Sway sway) {
    mat4 world = before ? field.worldBefore : field.world;
    float scale = p.scale * field.eye.w;
    vec3 at = (world * vec4 (p.position + turned (p.turn, point) * p.scale, 1.0)).xyz;
    vec2 gust = unpackUnorm2x16 (gusts);
    sway = swayOf (index, before ? gust.y : gust.x, point, scale, before ? field.windBefore : field.wind);
    return at + sway.off;
}

#ifdef BALDER_TESSEL
#include "../tessel/direction.glsl"

/**
 * @returns: where the noise of the relief is read for a point of the mesh, in world units: each instance has its own part of it
 */
vec3 restOf (uint index, vec3 point, float scale) {
    return point * scale * field.eye.w + vec3 (valueOf (index), valueOf (index + 7919u), valueOf (index + 104729u)) * 64.0;
}
#endif
