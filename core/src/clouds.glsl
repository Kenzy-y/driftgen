// A stack of rounded lobes. Compare each scale to a sample towards the
// light so that big banks cast shadows and small wisps catch edge light.
float dg_clouds(vec2 p, vec2 period, vec2 salt, float cellPx) {
    vec2 mass = vec2(0.0);
    vec2 light = vec2(-0.085, -0.135);
    float amp = 0.62;
    // No exit for unresolved octaves, which fade to zero anyway: drivers do not
    // unroll loops with several exits.
    for (int i = 0; i < 7; ++i) {
        vec2 q = p + fract(salt);
        vec2 cell = floor(q), lit = q + light;
        vec4 gx, gy, unit;
        // With cell + 1.0 drivers move the 1.0 into the salt, which reshapes clouds.
        dg_corners(vec4(cell, ceil(q)), period, salt.xyxy, gx, gy, unit);
        vec2 n = vec2(dg_lerp(fract(q), gx, gy, unit), 0.0);
        // Both samples usually share a cell, and with it the gradients.
        if (floor(lit) != cell) {
            dg_corners(vec4(floor(lit), ceil(lit)), period, salt.xyxy, gx, gy, unit);
        }
        n.y = dg_lerp(fract(lit), gx, gy, unit);
        if (i > 0) n = 0.207 - abs(n);
        mass += n * (amp * smoothstep(1.5, 4.0, cellPx));
        // Later octaves add at most 0.207 * amp * (0.59 + 0.59^2 + ...).
        // Below this the cover is zero whatever they are.
        if (mass.x + 0.298 * amp < -0.09) return 0.0;
        cellPx *= 0.5;
        p *= 2.0;
        if (period.x == 0.0) {
            mat2 rot = mat2(0.8,0.6,-0.6,0.8);
            p = rot * p;
            light = rot * light;
        }
        period *= 2.0;
        salt += vec2(3.47, 7.83);
        amp *= 0.59;
    }
    float cover = smoothstep(-0.09, 0.085, mass.x);
    float sun = smoothstep(-0.19, 0.22, mass.x - mass.y);
    float silver = (1.0 - smoothstep(0.0,0.15,mass.x)) * sun;
    return cover * clamp(0.43 + 0.45*sun + 0.25*silver + 0.20*mass.x, 0.0, 1.0);
}
