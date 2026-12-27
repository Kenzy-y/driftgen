// Inputs are lattice coordinates. Wrap corners independently for a periodic field.
vec2 dg_hash(vec2 cell, vec2 period, vec2 salt) {
    // Re-quantize after wrapping. Tiny fractional cell errors change the hash.
    if (period.x > 0.0) cell = floor(mod(cell + 0.5, period));
    vec3 a = fract((cell.xyx + salt.xyx) * vec3(0.10317, 0.11369, 0.13787));
    a += dot(a, a.yzx + 31.32);
    return fract((a.xx + a.yz) * a.zy);
}

// Gradients dg_hash - 0.5 of the cell corners (00, 10, 01, 11) and the scale to
// unit length, with c holding the first and the last corner. Columns and rows
// share parts of the hash. Its low bits depend on the order of additions, and
// hills and clouds on them.
void dg_corners(vec4 c, vec2 period, vec4 salt, out vec4 gx, out vec4 gy, out vec4 unit) {
    if (period.x > 0.0) c = floor(mod(c + 0.5, period.xyxy));
    vec4 column = fract((c.xzxz + salt.xzxz) * vec4(0.10317, 0.10317, 0.13787, 0.13787));
    vec4 x = column.xyxy, z = column.zwzw;
    vec4 y = fract((c.yyww + salt.yyww) * 0.11369);
    vec4 s = z*(x+31.32) + y*(z+31.32) + x*(y+31.32);
    x += s;
    y += s;
    z += s;
    gx = fract((x+y) * z) - 0.5;
    gy = fract((x+z) * y) - 0.5;
    unit = inversesqrt(max(gy*gy + gx*gx, 0.00001));
}

float dg_lerp(vec2 f, vec4 gx, vec4 gy, vec4 unit) {
    vec2 u = f*f*f*(f*(f*6.0-15.0)+10.0);
    vec4 n = gy * (f.y - vec4(0.0,0.0,1.0,1.0)) + gx * (f.x - vec4(0.0,1.0,0.0,1.0));
    n *= unit;
    vec2 row = mix(n.xz, n.yw, u.x);
    return mix(row.x, row.y, u.y);
}

// Stays within +-0.7072. Early exits below rely on this bound.
float dg_noise(vec2 p, vec2 period, vec2 salt) {
    vec4 gx, gy, unit;
    dg_corners(vec4(floor(p), floor(p) + 1.0), period, salt.xyxy, gx, gy, unit);
    return dg_lerp(fract(p), gx, gy, unit);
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

// clamp(0.5 + (y - (level + amplitude * (dg_fbm(..) - 0.5))) / width, 0.0, 1.0),
// but stop once the remaining octaves cannot bring the edge to this pixel.
float dg_ridge(float y, float level, float amplitude, float width, vec2 p, vec2 period, vec2 salt, int octaves, float cellPx) {
    float sum = 0.0;
    float amp = 0.53;
    float last = 0.53 * pow(0.52, float(octaves));
    float rest = 0.5;
    float d = y - level;
    for (int i=0; i<8; i++) {
        // One exit: drivers do not unroll loops with several.
        if (i >= octaves || cellPx <= 1.5 || abs(d) > abs(amplitude) * rest + 0.5 * width) break;
        vec2 q = p + fract(salt);
        vec4 c = floor(q).xyxy, next = vec4(0.0,0.0,1.0,1.0), gx, gy, unit;
        if (period.x > 0.0) dg_corners(c + next, period, salt.xyxy, gx, gy, unit);
        else dg_corners(c, period, salt.xyxy + next, gx, gy, unit);
        sum += amp * smoothstep(1.5, 4.0, cellPx) * dg_lerp(fract(q), gx, gy, unit);
        d = y - (level + amplitude * (clamp(0.5 + sum, 0.0, 1.0) - 0.5));
        cellPx *= 0.5;
        p *= 2.0;
        if (period.x == 0.0) p = mat2(0.80,0.60,-0.60,0.80) * p;
        period *= 2.0;
        salt += vec2(3.47, 7.83);
        amp *= 0.52;
        rest = 0.7072 / 0.48 * (amp - last) + 0.00001;
    }
    return clamp(0.5 + d / width, 0.0, 1.0);
}

float dg_dots(vec2 p, vec2 period, vec2 salt, float radius, float density, float cellPx, vec2 axis, float stretch) {
    if (cellPx * radius < 0.4) return 0.0;
    vec2 r = dg_hash(floor(p),period,salt+8.41);
    if (r.x >= density) return 0.0;
    vec2 center = 0.25 + 0.5 * dg_hash(floor(p),period,salt);
    float width = radius * (0.32+0.68*r.y);
    vec2 delta = fract(p) - center;
    float aspect = clamp(width * cellPx / 1.15, 1.0, stretch);
    float d = length(vec2(dot(delta,axis), dot(delta,vec2(-axis.y,axis.x))*aspect)) / width;
    float visibility = smoothstep(0.4,1.35,cellPx*width) * aspect / stretch;
    return visibility * (1.0-smoothstep(0.0,1.0,d)) * (0.3+0.7*r.y);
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
