// Where a vertex sinks, read by the vertex shaders of the surfaces tessellated in the w of its tangent, past the handedness which is its
// sign: 1 for a vertex sinking against its normal, 2 + a code for the others (see buildRelief, which writes it)

// The steps of each of the two numbers the direction is folded in, and the codes of the seams under them
const uint DIRECTION_STEPS = 1024u;
const uint SEAM_CODES = 4u;

// Set for a skinned vertex: its noise is read at its texture coordinates, which are not the same on both sides of a seam
const uint SEAM_NOISE = 4u;

/**
 * @returns: the code of a vertex, 0 for one which has none
 */
uint reliefCode (vec4 tangent) {
    float held = abs (tangent.w);
    return held < 1.5 ? 0u : uint (held + 0.5) - 2u;
}

/**
 * @returns: the direction a vertex sinks against, of length 1: its normal, but where several vertices share its place, one for
 * all of them, bit for bit: it is in the space of the mesh, or in the one of the tangent and the normal of a skinned vertex, which
 * turn with its pose
 */
vec3 reliefDirection (vec3 normal, vec4 tangent) {
    float len = length (normal);
    vec3 N = len > 0.0 ? normal / len : vec3 (0.0, 1.0, 0.0);
    if (abs (tangent.w) < 1.5) {
        return N;
    }

    uint folded = reliefCode (tangent) / SEAM_CODES;
    vec2 f = vec2 (folded % DIRECTION_STEPS, folded / DIRECTION_STEPS) / float (DIRECTION_STEPS - 1u) * 2.0 - 1.0;
    vec3 d = vec3 (f, 1.0 - abs (f.x) - abs (f.y));
    if (d.z < 0.0) {
        d.xy = (1.0 - abs (d.yx)) * vec2 (d.x >= 0.0 ? 1.0 : -1.0, d.y >= 0.0 ? 1.0 : -1.0);
    }

#ifdef BALDER_SKINNED
    vec3 T = tangent.xyz - N * dot (N, tangent.xyz);
    if (dot (T, T) < 1e-20) {
        return N;
    }

    T = normalize (T);
    d = T * d.x + cross (N, T) * d.y + N * d.z;
#endif

    return normalize (d);
}

/**
 * @returns: what the vertex tells of the seams of the texture coordinates (see seamPart in evaluation.glsl): 1 when it is on one, 2 more
 * when the side to the next vertex of its triangle is one
 */
uint reliefSeams (vec4 tangent) {
    uint seams = reliefCode (tangent) % SEAM_CODES;
#ifdef BALDER_SKINNED
    seams |= SEAM_NOISE;
#endif
    return seams;
}
