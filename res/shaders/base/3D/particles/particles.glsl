// The particles of a system and what they are born, move and are drawn by, shared by the pass moving them (simulate.comp) and by
// the shaders drawing them (sprite.vert, mesh.vert)
// @assume: PARTICLES_SET is the descriptor set of the bindings below, PARTICLES_ACCESS how the shader reads the particles

// A particle of the ring of its system
struct Particle {
    // Where it is, in the world, or in the space of the node for a system following it
    vec3 position;

    // Since it is born, in seconds, and how long it lives: 0 for a place without a particle
    float age;
    vec3 velocity;
    float life;

    // Where the step before left it
    vec3 previous;

    // Its side as it is born, in metres
    float size;

    // In radians, and in radians a second
    float rotation;
    float spin;

    // What its random values are drawn from
    uint seed;
    float padd;
};

layout (std430, set = PARTICLES_SET, binding = 0) PARTICLES_ACCESS buffer Particles {
    Particle particles [];
};

// The bits of the flags of a system (see ParticleFlags)
const uint FOLLOWS = 1u;
const uint ON_SURFACE = 2u;
const uint COLLIDES = 4u;
const uint DIES_ON_HIT = 8u;
const uint ANY_IMAGE = 16u;
const uint LIT = 32u;
const uint HAS_IMAGE = 64u;

// Set for a system whose particles are not there yet, its places holding anything
const uint FRESH = 128u;

// Set for a system not moved since the frame before
const uint STILL = 256u;

// What a system is, and its step for the frame (see ParticleParams)
layout (std430, set = PARTICLES_SET, binding = 1) readonly buffer Params {
    // The node, where it was at the step before, and from the world back to it
    mat4 world;
    mat4 worldBefore;
    mat4 worldInverse;

    // What pushes the particles, in metres a second each second, and the drag in w
    vec4 push;

    // The speed they are born with besides their own, and the length of the step in w, in seconds
    vec4 carried;

    // The sides of the box, and the radius of the sphere and of the disc in w
    vec4 box;

    // From the least to the most in each pair: the speeds and the lives, the sizes and the rotations, the spins
    vec4 speedLife;
    vec4 sizeRotation;

    // The spins, then the angle of the cone and what the speed stretches a particle by
    vec4 spinAngleStretch;

    // The strength of the eddies, one over their size, how far they went, and the most seconds of a step
    vec4 eddies;

    // What is kept by a hit, back and along the surface, then the softness and the strength of the light
    vec4 hitsLook;

    // The columns and the rows of the sheet, the images each second, and the scale of the node
    vec4 sheet;

    // The births of the step: when the first one of the rate is, the time between two, when those of the bursts are
    vec4 births;

    // The number of places, the first one born into, the number of births of the rate, then of the bursts
    uvec4 ring;

    // The shape (see EmitterShape), the flags, the facing (see ParticleFacing), the blend (see ParticleBlend)
    uvec4 kinds;

    // What the random values are drawn from, how many particles were born before the step, and the points of the surface of
    // the mesh, then how many places may hold a particle, those of the last ones born
    uvec4 seeds;

    // The colours over the life and in w the opacities, then the sizes, four in each vector
    vec4 colors [32];
    vec4 sizes [8];
} system;

/**
 * @returns: a value mixing the bits of another (lowbias32)
 */
uint mixed (uint x) {
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return x;
}

/**
 * @returns: a random value of a particle in [0, 1[, the same each time for the same use
 * @params:
 *    - seed: the seed of the particle
 *    - use: what the value is for
 */
float randomOf (uint seed, uint use) {
    return float (mixed (seed + use * 0x9e3779b9u) >> 8) / 16777216.0;
}

/**
 * @returns: the colour and the opacity at a part of the life of a particle
 */
vec4 colorAt (float part) {
    float at = clamp (part, 0.0, 1.0) * 31.0;
    uint i = min (uint (at), 30u);
    return mix (system.colors [i], system.colors [i + 1u], at - float (i));
}

/**
 * @returns: what multiplies the size of a particle at a part of its life
 */
float sizeAt (float part) {
    float at = clamp (part, 0.0, 1.0) * 31.0;
    uint i = min (uint (at), 30u);
    float a = system.sizes [i >> 2] [i & 3u];
    float b = system.sizes [(i + 1u) >> 2] [(i + 1u) & 3u];
    return mix (a, b, at - float (i));
}

/**
 * @returns: true iif a particle is there
 */
bool isThere (Particle p) {
    return p.life > 0.0 && p.age < p.life;
}

/**
 * @returns: the place in the ring of the n-th place which may hold a particle, from the oldest to the newest
 */
uint placeOf (uint n) {
    return (system.ring.y + system.ring.z + system.ring.w + system.ring.x - system.seeds.w + n) % system.ring.x;
}
