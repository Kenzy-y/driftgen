// Inputs are lattice coordinates. Wrap corners independently for a periodic field.
vec2 dg_hash(vec2 cell, vec2 period, vec2 salt) {
    // Re-quantize after wrapping. Tiny fractional cell errors change the hash.
    if (period.x > 0.0) cell = floor(mod(cell + 0.5, period));
    vec3 a = fract((cell.xyx + salt.xyx) * vec3(0.10317, 0.11369, 0.13787));
    a += dot(a, a.yzx + 31.32);
    return fract((a.xx + a.yz) * a.zy);
}

vec2 dg_grad(vec2 cell, vec2 period, vec2 salt) {
    vec2 g = dg_hash(cell, period, salt) - 0.5;
    return g * inversesqrt(max(dot(g,g), 0.00001));
}

float dg_noise(vec2 p, vec2 period, vec2 salt) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f*f*f*(f*(f*6.0-15.0)+10.0);
    vec2 x = vec2(1.0,0.0), y = x.yx;
    float a = dot(dg_grad(i,period,salt),f);
    float b = dot(dg_grad(i+x,period,salt),f-x);
    float c = dot(dg_grad(i+y,period,salt),f-y);
    float d = dot(dg_grad(i+x+y,period,salt),f-x-y);
    return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}

float dg_fbm(vec2 p, vec2 period, vec2 salt, int octaves, float cellPx) {
    float sum = 0.0;
    float amp = 0.53;
    for (int i=0; i<8; i++) {
        // Remove unresolved octaves gradually, without moving the lower ones.
        if (i >= octaves || cellPx <= 1.5) break;
        sum += amp * smoothstep(1.5, 4.0, cellPx) * dg_noise(p+fract(salt), period, salt);
        cellPx *= 0.5;
        p *= 2.0;
        if (period.x == 0.0) p = mat2(0.80,0.60,-0.60,0.80) * p;
        period *= 2.0;
        salt += vec2(3.47, 7.83);
        amp *= 0.52;
    }
    return clamp(0.5 + sum, 0.0, 1.0);
}

float dg_dots(vec2 p, vec2 period, vec2 salt, float radius, float density, float cellPx, vec2 axis, float stretch) {
    if (cellPx * radius < 0.4) return 0.0;
    vec2 center = 0.25 + 0.5 * dg_hash(floor(p),period,salt);
    vec2 r = dg_hash(floor(p),period,salt+8.41);
    float width = radius * (0.32+0.68*r.y);
    vec2 delta = fract(p) - center;
    float aspect = clamp(width * cellPx / 1.15, 1.0, stretch);
    float d = length(vec2(dot(delta,axis), dot(delta,vec2(-axis.y,axis.x))*aspect)) / width;
    float visibility = smoothstep(0.4,1.35,cellPx*width) * aspect / stretch;
    return visibility * (1.0-step(density,r.x)) * (1.0-smoothstep(0.0,1.0,d)) * (0.3+0.7*r.y);
}

float dg_contours(float field, float count, float width) {
    float d = abs(fract(field*count + 0.5) - 0.5);
#ifdef DG_DERIVATIVES
    // Broaden sub-pixel contours and blend unresolved lines into their mean.
    float footprint = fwidth(field * count);
    float w = min(0.5, max(width, 0.84 * footprint));
    float line = (1.0 - smoothstep(w * 0.18, w, d)) * width / w;
    return mix(line, 1.18 * width, smoothstep(0.32, 0.9, footprint));
#else
    return 1.0 - smoothstep(width*0.18, width, d);
#endif
}

// Integrate a smoothstep over the pixel, so thin palette bands (surf)
// retain their area as the camera moves across them.
float dg_band(float low, float high, float value, float span) {
    vec2 ends = value + vec2(-0.5,0.5) * span;
    vec2 u = clamp((ends-low) / (high-low), 0.0, 1.0);
    vec2 integral = (high-low) * u*u*u * (1.0-0.5*u);
    float solid = clamp(ends.y - high, 0.0, span);
    return clamp((integral.y - integral.x + solid) / span, 0.0, 1.0);
}

// Signed distance to a rounded frame. Positive outside the frame.
float dg_frame(vec2 p, vec2 center, vec2 halfSize) {
    float r = min(24.0, min(halfSize.x,halfSize.y));
    vec2 q = abs(p-center)-halfSize+r;
    return length(max(q,0.0)) + min(max(q.x,q.y),0.0) - r;
}
