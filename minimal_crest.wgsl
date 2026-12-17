// crest.wgsl — the Minimal panel as water.
//
// The panel is glued to the bottom-right corner of the screen, so its free edge
// is the top and the left (the corner itself is buried in the screen's). The top
// edge and the left edge undulate slowly all the time (s.a.x, in px), and wake
// into crests with the pointer or a press (s.a.y, in px).
//
// The box of a group's shader is the shape plus a 4 px margin pleamar leaves
// around it. The weight is 1 at the free edges and falls to 0 before the edges
// glued to the screen, so the panel never lifts off the corner.
fn shade(s: Shader) -> vec4<f32> {
    let p = s.pos;
    let wt = clamp(1.0 - p.y / (0.50 * s.size.y), 0.0, 1.0);    // 1 on the top edge
    let wl = clamp(1.0 - p.x / (0.42 * s.size.x), 0.0, 1.0);    // 1 on the left edge
    let wy = wt * wt * (3.0 - 2.0 * wt);
    let wx = wl * wl * (3.0 - 2.0 * wl);
    let idle = s.a.x;
    let crest = s.a.y;
    // The slow swell: two waves of different length, travelling.
    let sy = sin(p.x * 0.062 - s.time * 1.8) * 0.62 + sin(p.x * 0.027 + s.time * 1.1 + 1.4) * 0.38;
    let sx = sin(p.y * 0.075 + s.time * 1.6 + 2.2) * 0.62 + sin(p.y * 0.034 - s.time * 0.95 + 0.5) * 0.38;
    // The crests: shorter and faster, only strong while something wakes them.
    let fy = sin(p.x * 0.105 - s.time * 8.5) * 0.55 + sin(p.x * 0.150 + s.time * 6.4 + 0.7) * 0.45;
    let fx = sin(p.y * 0.115 + s.time * 7.8 + 1.1) * 0.55 + sin(p.y * 0.155 - s.time * 6.0 + 2.0) * 0.45;
    let dy = (idle * sy + crest * fy) * wy;
    let dx = (idle * sx + crest * fx) * wx * 0.75;
    let q = vec2<f32>(p.x - dx, p.y - dy);
    return inside(s, q);
}
