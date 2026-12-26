// A stack of rounded lobes. Compare each scale to a sample towards the
// light so that big banks cast shadows and small wisps catch edge light.
float dg_clouds(vec2 p, vec2 period, vec2 salt, float cellPx) {
    vec2 mass = vec2(0.0);
    vec2 light = vec2(-0.085, -0.135);
    float amp = 0.62;
    for (int i = 0; i < 7; ++i) {
        if (cellPx <= 1.5) break;
        vec2 q = p + fract(salt);
        vec2 n = vec2(dg_noise(q, period, salt), dg_noise(q + light, period, salt));
        if (i > 0) n = 0.207 - abs(n);
        mass += n * (amp * smoothstep(1.5, 4.0, cellPx));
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
