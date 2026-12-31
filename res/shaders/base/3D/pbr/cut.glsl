// The materials cut out by the alpha of their base colour (BALDER_CUT)

// What a draw is told of the part of the mesh drawn
layout (push_constant) uniform Part {
    uint material;

    // The least alpha of the texels drawn
    float cut;
} part;

/**
 * @returns: true iff a texel is a hole
 * @info: the levels of the images are averages, thin leaves being lost in them far away: the alpha grows with the level, for as
 * much of them to be drawn
 * @params:
 *    - level: the level read, 0 for the image itself
 */
bool isHole (float alpha, float level) {
    return alpha * (1.0 + max (level, 0.0) * 0.25) < part.cut;
}
