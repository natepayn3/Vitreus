// minimal_crest.wgsl — the Minimal clock tab's edge as water, rung only when touched.
//
// The panel is glued to the bottom-right corner of the screen, so its free edge is the
// top and the left (the corner itself is buried in the screen's). The edge is still
// while the pointer rests on it: entering or leaving gives it a shove, and the ripples
// and the bulge ring out from that shove and settle (`s.a.x`, `s.a.y`), as water does
// when you dive in or come out. The scene's clock runs only while the shove is heard.
//
// s.a.x: the ripples' strength, in px (0 at rest, up to about 1.5)
// s.a.y: the signed jelly bulge (-1..1; positive pushes the free edges out, negative draws them in)
//
// The box of a group's shader is the shape plus a 4 px margin pleamar leaves around it.
// The weight is 1 at the free edges and falls to 0 before the edges glued to the screen,
// so the panel never lifts off the corner; the amplitudes stay under that margin.
fn shade(s: Shader) -> vec4<f32> {
    let p = s.pos;
    let wt = clamp(1.0 - p.y / (0.50 * s.size.y), 0.0, 1.0);    // 1 on the top edge
    let wl = clamp(1.0 - p.x / (0.42 * s.size.x), 0.0, 1.0);    // 1 on the left edge
    let wy = wt * wt * (3.0 - 2.0 * wt);
    let wx = wl * wl * (3.0 - 2.0 * wl);
    let amp = s.a.x;
    let kick = s.a.y;
    // The ripples: shorter waves travelling along the free edges while the shove rings.
    let sy = sin(p.x * 0.095 - s.time * 7.5) * 0.62 + sin(p.x * 0.041 + s.time * 4.6 + 1.4) * 0.38;
    let sx = sin(p.y * 0.110 + s.time * 6.8 + 2.2) * 0.62 + sin(p.y * 0.048 - s.time * 4.0 + 0.5) * 0.38;
    // The bulge: a slow swell of the whole free side, as if the water were pushed from inside.
    let gy = 0.45 + 0.55 * sin(p.x * 0.052 - s.time * 5.2 + 0.6);
    let gx = 0.45 + 0.55 * sin(p.y * 0.060 + s.time * 4.8 + 1.8);
    let dy = (amp * sy + kick * 2.0 * gy) * wy;
    let dx = (amp * sx * 0.8 + kick * 1.5 * gx) * wx;
    let q = vec2<f32>(p.x - dx, p.y - dy);
    return inside(s, q);
}
