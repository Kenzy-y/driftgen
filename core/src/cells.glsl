// Nearest point, gap to the second point and colour of the nearest facet.
// Only wrap the hash coordinates, keeping distances continuous at a tile seam.
vec3 dg_cells(vec2 p, vec2 period, vec2 salt, float cellPx) {
    vec2 base = floor(p);
    vec2 f = fract(p);
    float first = 8.0, second = 8.0, facet = 0.0, adjacent = 0.0;
    // Corners go last: the closer cells usually rule them out before the hash.
    for (int corners = 0; corners < 2; ++corners) {
        for (int y = -1; y <= 1; ++y) {
            for (int x = -1; x <= 1; ++x) {
                if ((x * y != 0) != (corners == 1)) continue;
                vec2 offset = vec2(float(x), float(y));
                vec2 near = max(abs(offset + 0.5 - f) - 0.3451, 0.0);
                if (corners == 1 && dot(near, near) >= second) continue;
                vec2 h = dg_hash(base + offset, period, salt);
                vec2 v = offset + 0.5 + 0.69 * (h - 0.5) - f;
                float d = dot(v, v);
                float value = 0.17 + 0.66 * fract(7.31*h.x+1.79*h.y) + dot(v, vec2(0.19,0.31));
                if (d < first) {
                    second = first;
                    adjacent = facet;
                    first = d;
                    facet = value;
                } else if (d < second) {
                    second = d;
                    adjacent = value;
                }
            }
        }
    }
    float gap = sqrt(second) - sqrt(first);
    // Let adjacent pieces of glass share a pixel as the camera moves.
    facet = mix(adjacent, facet, 0.5 + 0.5 * smoothstep(0.0, 1.5, gap * cellPx));
    return clamp(vec3(sqrt(first), gap, facet), 0.0, 1.0);
}
