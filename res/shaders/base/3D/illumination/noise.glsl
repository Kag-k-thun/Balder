// The random numbers of the global illumination

/**
 * @returns: a word scrambled (the PCG hash of Jarzynski and Olano)
 */
uint scramble (uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28) + 4u)) ^ state) * 277803737u;
    return (word >> 22) ^ word;
}

/**
 * @returns: the next random number of a seed, in [0, 1)
 */
float random (inout uint seed) {
    seed = scramble (seed);
    return float (seed >> 8) / 16777216.0;
}

/**
 * @returns: two axes making a base with a unit vector (Duff and others)
 */
mat3 baseAround (vec3 n) {
    float s = n.z >= 0.0 ? 1.0 : -1.0;
    float a = -1.0 / (s + n.z);
    float b = n.x * n.y * a;
    return mat3 (vec3 (1.0 + s * n.x * n.x * a, s * b, -s * n.x), vec3 (b, s + n.y * n.y * a, -n.y), n);
}
