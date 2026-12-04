//  Vetris's well: what lies behind the blocks, in the look's material (the same numbers as blocks.wgsl).
//  values: the look, the cell's size, danger (the pile is near the top: 0 to 1), a pulse (lines cleared, a new level),
//  and how much of the grid's lines show (0 to 1). colors: its ground, its accent.

//  (whole numbers in, so two neighbours agree on the corner they share: a hash of sines differs by how each sum was rounded)
fn gw_hash(p: vec2<f32>) -> f32 {
    var n = u32(i32(round(p.x)) + 65536) * 374761393u + u32(i32(round(p.y)) + 65536) * 668265263u;
    n = (n ^ (n >> 13u)) * 1274126177u;
    n = n ^ (n >> 16u);
    return f32(n & 16777215u) / 16777216.0;
}

fn gw_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(gw_hash(i), gw_hash(i + vec2<f32>(1.0, 0.0)), u.x), mix(gw_hash(i + vec2<f32>(0.0, 1.0)), gw_hash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

fn shade(s: Shader) -> vec4<f32> {
    let look = i32(round(s.a.x));
    let cs = max(s.a.y, 4.0);
    let c1 = s.color.rgb;
    let c2 = s.color2.rgb;
    let white = vec3<f32>(1.0);
    let f = fract(s.pos / cs);
    let edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)) * cs;
    let grid = smoothstep(1.1, 0.2, edge) * clamp(s.b.x, 0.0, 1.0);
    var c = c1;
    var a = 1.0;
    if (look == 0 || look == 4) {
        //  smoked (or milky) glass with light moving in it, like the bottom of a pool
        let q = s.pos * 0.011;
        let n1 = gw_noise(q + vec2<f32>(s.time * 0.06, -s.time * 0.04));
        let n2 = gw_noise(q * 1.9 + vec2<f32>(-s.time * 0.05, s.time * 0.07) + vec2<f32>(n1 * 1.5));
        let light = pow(clamp(1.0 - abs(n1 + n2 - 1.0) * 2.2, 0.0, 1.0), 4.0);
        c = c1 + c2 * light * 0.38 + white * grid * 0.07;
        a = 0.4 + 0.1 * light + 0.05 * grid + 0.1 * f32(look == 4);
    } else if (look == 1) {
        //  the screen of an old machine
        let v = length(s.uv - vec2<f32>(0.5)) * 1.1;
        c = c1 * (1.0 - 0.45 * v * v) + c2 * grid * 0.1;
        c *= 0.9 + 0.1 * step(0.5, fract(s.pos.y / 3.0));
        c += c2 * 0.05 * exp(-pow((fract(s.uv.y - s.time * 0.07) - 0.5) * 8.0, 2.0));
    } else if (look == 2) {
        //  paw prints, drifting up
        let k = cs * 2.6;
        var q = s.pos / k + vec2<f32>(0.0, s.time * 0.05);
        let row = floor(q.y);
        q.x += 0.5 * (row - 2.0 * floor(row / 2.0));
        let id = floor(q);
        let w = fract(q) - vec2<f32>(0.5);
        let ang = (gw_hash(id) - 0.5) * 1.2;
        let r = vec2<f32>(w.x * cos(ang) - w.y * sin(ang), w.x * sin(ang) + w.y * cos(ang));
        let ar = vec2<f32>(abs(r.x), r.y);
        let paw = min(min(length((r - vec2<f32>(0.0, 0.07)) * vec2<f32>(0.85, 1.0)) - 0.105, length(r - vec2<f32>(0.0, -0.105)) - 0.047), min(length(ar - vec2<f32>(0.105, -0.06)) - 0.045, length(ar - vec2<f32>(0.175, 0.02)) - 0.04));
        let m = smoothstep(0.012, -0.012, paw) * step(0.35, gw_hash(id + vec2<f32>(5.0, 2.0)));
        c = mix(c1, c2, 0.2 * m + 0.05 * grid);
        a = 0.95;
    } else if (look == 3) {
        //  a dark grid, a scan line and a little static
        let scan = exp(-pow((fract(s.uv.y - s.time * 0.13) - 0.5) * 10.0, 2.0));
        c = c1 * 0.6 + c2 * (grid * (0.16 + 0.3 * scan) + 0.035 * scan) + white * 0.02 * gw_hash(floor(s.pos * 0.5) + vec2<f32>(floor(s.time * 24.0)));
        a = 0.88;
    } else if (look == 5) {
        //  squared paper
        let grain = gw_hash(floor(s.pos * 1.3)) - 0.5;
        let fibre = gw_noise(s.pos * vec2<f32>(0.8, 0.1)) - 0.5;
        c = c1 * (1.0 + 0.05 * grain + 0.05 * fibre);
        c = mix(c, c2, 0.3 * grid);
    } else {
        //  a sketchbook: a dot at every corner
        let dq = (fract(s.pos / cs + vec2<f32>(0.5)) - vec2<f32>(0.5)) * cs;
        c = mix(c1, c2, 0.4 * smoothstep(1.9, 0.9, length(dq)) * clamp(s.b.x, 0.0, 1.0));
    }
    //  near the top it warns, and it lights up from below when lines go
    let dg = s.a.z * (1.0 - smoothstep(0.0, 0.5, s.uv.y)) * (0.55 + 0.45 * sin(s.time * 6.0));
    c = mix(c, vec3<f32>(1.0, 0.22, 0.3), dg * 0.55);
    a = max(a, dg * 0.5);
    let pu = clamp(s.a.w, 0.0, 1.5) * smoothstep(0.0, 1.0, s.uv.y);
    c += c2 * pu * 0.4;
    a = min(a + pu * 0.15, 1.0);
    return vec4<f32>(clamp(c, vec3<f32>(0.0), vec3<f32>(1.0)), a);
}
