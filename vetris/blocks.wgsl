//  Vetris's blocks. A group holds flat squares on a grid (one colour each); this draws each square as a block of the look's material instead:
//  0 Glass (a cut gem that lets the window show through), 1 Retro (moulded plastic, bevelled), 2 UwU (a cat's face, ears and all),
//  3 Cyber (a neon wireframe), 4 Milk (frosted candy glass), 5 Paper (a cut-out with its shadow), 6 Doodle (inked by hand, hatched in pencil).
//
//  values: the cell's size, the look, ghost (1: only where the piece would land), how many rows from the bottom have gone grey (the game is over),
//  the width and height of the group's own rectangle (its first square, which nothing may cut or reach past: what is left of the group's box around
//  it is margin), and how far the grid is moved inside that rectangle (a piece between two cells).

//  (whole numbers in, so two neighbours agree on the corner they share: a hash of sines differs by how each sum was rounded)
fn gf_hash(p: vec2<f32>) -> f32 {
    var n = u32(i32(round(p.x)) + 65536) * 374761393u + u32(i32(round(p.y)) + 65536) * 668265263u;
    n = (n ^ (n >> 13u)) * 1274126177u;
    n = n ^ (n >> 16u);
    return f32(n & 16777215u) / 16777216.0;
}

fn gf_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(gf_hash(i), gf_hash(i + vec2<f32>(1.0, 0.0)), u.x), mix(gf_hash(i + vec2<f32>(0.0, 1.0)), gf_hash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

fn gf_box(p: vec2<f32>, b: vec2<f32>, r: f32) -> f32 {
    let q = abs(p) - b + vec2<f32>(r);
    return length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

fn gf_seg(p: vec2<f32>, a: vec2<f32>, b: vec2<f32>) -> f32 {
    let pa = p - a;
    let ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

fn gf_tri(p: vec2<f32>, a: vec2<f32>, b: vec2<f32>, c: vec2<f32>) -> f32 {
    let e0 = b - a; let e1 = c - b; let e2 = a - c;
    let v0 = p - a; let v1 = p - b; let v2 = p - c;
    let q0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    let q1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    let q2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    let sg = sign(e0.x * e2.y - e0.y * e2.x);
    let d = min(min(vec2<f32>(dot(q0, q0), sg * (v0.x * e0.y - v0.y * e0.x)), vec2<f32>(dot(q1, q1), sg * (v1.x * e1.y - v1.y * e1.x))), vec2<f32>(dot(q2, q2), sg * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

fn gf_over(under: vec4<f32>, c: vec3<f32>, a: f32) -> vec4<f32> {
    let oa = a + under.a * (1.0 - a);
    return vec4<f32>((c * a + under.rgb * under.a * (1.0 - a)) / max(oa, 0.0001), oa);
}

fn shade(s: Shader) -> vec4<f32> {
    let cs = max(s.a.x, 4.0);
    let look = i32(round(s.a.y));
    let org = (s.size - vec2<f32>(s.b.x, s.b.y)) * 0.5 + vec2<f32>(s.b.z, s.b.w);
    let g = (s.pos - org) / cs;
    let cell = floor(g);
    let u = fract(g) - vec2<f32>(0.5);
    let p = u * cs;
    let src = inside(s, org + (cell + vec2<f32>(0.5)) * cs);
    let on = step(0.5, src.a);
    let h = cs * 0.5;
    let inset = max(cs * 0.03, 0.75);
    let seed = gf_hash(cell + vec2<f32>(3.0, 9.0));
    let white = vec3<f32>(1.0);
    var base = src.rgb;
    //  the game is over: the rows turn to ash from the bottom up
    let dead = step(s.b.y / cs - s.a.w, cell.y + 0.5) * step(0.5, s.a.w);
    let lum = dot(base, vec3<f32>(0.3, 0.59, 0.11));
    base = mix(base, vec3<f32>(lum * 0.55 + 0.12), 0.9 * dead);

    var out = vec4<f32>(0.0);

    if (s.a.z > 0.5) {
        //  where it would land: an outline that breathes
        var r = cs * 0.2;
        if (look == 1 || look == 3) { r = cs * 0.07; }
        let d = gf_box(p, vec2<f32>(h - inset - 1.0), r);
        let aa = clamp(0.5 - d, 0.0, 1.0);
        var line = smoothstep(1.7, 0.5, abs(-d - 1.1));
        if (look >= 5) { line *= step(0.42, fract((p.x - p.y) / (cs * 0.24) + 0.25)); }
        let pulse = 0.44 + 0.16 * sin(s.time * 4.0);
        var gc = mix(base, white, 0.25);
        if (look == 2 || look >= 5) { gc = base * 0.62; }
        out = vec4<f32>(gc, clamp(line * pulse + aa * 0.06, 0.0, 1.0));
    } else if (look == 1) {
        //  Retro: a moulded brick, lit from the top left, with its dark outline
        let d = gf_box(p, vec2<f32>(h - inset * 0.4), cs * 0.05);
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let dep = -d;
        let ol = max(cs * 0.06, 1.4);
        let bv = cs * 0.15;
        let top = step(abs(p.x), -p.y);
        let lef = step(abs(p.y), -p.x);
        let bot = step(abs(p.x), p.y);
        let side = base * (1.0 + 0.42 * top + 0.2 * lef - 0.42 * bot - 0.24 * (1.0 - top - lef - bot)) + white * (0.22 * top + 0.08 * lef);
        var c = mix(side, base, smoothstep(ol + bv - 0.6, ol + bv + 0.6, dep));
        c = mix(base * 0.16, c, smoothstep(ol - 0.6, ol + 0.6, dep));
        //  a stud in the middle, and the faint lines of an old screen
        let stud = gf_box(p, vec2<f32>(cs * 0.13), cs * 0.03);
        c = mix(c, base * 1.16 + white * 0.05, smoothstep(0.8, -0.8, stud) * 0.8);
        c = mix(c, base * 0.7, smoothstep(1.0, 0.0, abs(stud - 0.2)) * 0.5);
        c *= 0.95 + 0.05 * step(0.5, fract(s.pos.y / 3.0));
        out = vec4<f32>(c, aa);
    } else if (look == 2) {
        //  UwU: a cat. A round head, two ears with their pink inside, eyes that blink, a nose, a «w» for a mouth, blush and whiskers.
        let grape = vec3<f32>(0.2, 0.14, 0.44);
        let pink = vec3<f32>(1.0, 0.5, 0.72);
        let ax = vec2<f32>(abs(p.x), p.y);
        let head = gf_box(p - vec2<f32>(0.0, cs * 0.08), vec2<f32>(h - inset - cs * 0.02, h - inset - cs * 0.1), cs * 0.3);
        let ear = gf_tri(ax, vec2<f32>(cs * 0.08, -cs * 0.26), vec2<f32>(cs * 0.33, -cs * 0.45), vec2<f32>(cs * 0.44, -cs * 0.1)) - cs * 0.035;
        let d = min(head, ear);
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let ol = max(cs * 0.055, 1.3);
        var c = mix(base, white, clamp(0.3 - 0.55 * u.y, 0.0, 0.6));
        let ein = gf_tri(ax, vec2<f32>(cs * 0.19, -cs * 0.25), vec2<f32>(cs * 0.32, -cs * 0.37), vec2<f32>(cs * 0.38, -cs * 0.2));
        c = mix(c, pink, smoothstep(0.7, -0.7, ein) * 0.85 * step(-ol, head));
        //  a soft gloss over the forehead
        c = mix(c, white, 0.4 * smoothstep(cs * 0.2, cs * 0.05, length((p - vec2<f32>(-cs * 0.14, -cs * 0.1)) * vec2<f32>(0.7, 1.5))));
        //  blush
        c = mix(c, pink, 0.5 * smoothstep(cs * 0.1, cs * 0.03, length((ax - vec2<f32>(cs * 0.27, cs * 0.17)) * vec2<f32>(0.8, 1.25))));
        //  eyes: open, or a little line while it blinks; asleep (crosses' kin: flat lines) once the game is over
        let blink = max(step(0.955, fract(s.time * 0.31 + seed * 9.0)), dead);
        let ep = ax - vec2<f32>(cs * 0.17, cs * 0.06);
        let eye = mix(length(ep) - cs * 0.062, gf_seg(ep, vec2<f32>(-cs * 0.06, 0.0), vec2<f32>(cs * 0.06, 0.0)) - cs * 0.018, blink);
        c = mix(c, grape, smoothstep(0.7, -0.7, eye));
        c = mix(c, white, (1.0 - blink) * smoothstep(0.6, -0.6, length(p - vec2<f32>(sign(p.x) * cs * 0.17 - cs * 0.022, cs * 0.038)) - cs * 0.02));
        //  nose and mouth
        let nose = gf_tri(p, vec2<f32>(-cs * 0.035, cs * 0.13), vec2<f32>(cs * 0.035, cs * 0.13), vec2<f32>(0.0, cs * 0.17)) - cs * 0.008;
        c = mix(c, pink * 0.85, smoothstep(0.6, -0.6, nose));
        let mc = ax - vec2<f32>(cs * 0.045, cs * 0.185);
        let mouth = max(abs(length(mc) - cs * 0.045) - cs * 0.012, -mc.y);
        c = mix(c, grape, smoothstep(0.6, -0.6, mouth));
        //  whiskers
        let wk = min(gf_seg(ax, vec2<f32>(cs * 0.33, cs * 0.115), vec2<f32>(cs * 0.445, cs * 0.085)), gf_seg(ax, vec2<f32>(cs * 0.33, cs * 0.16), vec2<f32>(cs * 0.445, cs * 0.175))) - cs * 0.008;
        c = mix(c, grape, 0.7 * smoothstep(0.6, -0.6, wk) * step(head, -ol));
        //  the outline, round all of it
        c = mix(grape, c, smoothstep(ol - 0.6, ol + 0.6, -d));
        out = vec4<f32>(c, aa);
    } else if (look == 3) {
        //  Cyber: black glass in a neon wire, with a scan running down it
        let d = gf_box(p, vec2<f32>(h - inset - cs * 0.04), cs * 0.07);
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let dep = -d;
        let line = smoothstep(1.5, 0.3, abs(dep - 1.3));
        let glow = exp(-abs(dep - 1.3) / (cs * 0.11));
        let inner = smoothstep(1.2, 0.2, abs(gf_box(p, vec2<f32>(cs * 0.15), cs * 0.02)));
        let tick = smoothstep(1.2, 0.2, abs(abs(p.x) - abs(p.y))) * step(cs * 0.3, max(abs(p.x), abs(p.y))) * step(1.5, dep);
        let scan = exp(-pow((fract(s.pos.y / (cs * 7.0) - s.time * 0.35) - 0.5) * 7.0, 2.0));
        let fl = 0.9 + 0.1 * sin(s.time * 31.0 + seed * 40.0);
        var c = vec3<f32>(0.01, 0.015, 0.035) + base * (0.08 + 0.1 * scan);
        c += base * (line * 1.1 + glow * 0.55 + inner * 0.55 + tick * 0.4) * fl + white * line * 0.18;
        out = vec4<f32>(c, max(aa * 0.84, clamp(glow * 0.75, 0.0, 1.0) * step(d, cs * 0.06)));
    } else if (look == 5) {
        //  Paper: a square cut by hand, lying on its own shadow
        let wob = (gf_noise(s.pos * 0.3 + vec2<f32>(seed * 40.0)) - 0.5) * 1.5;
        let b = vec2<f32>(h - inset - cs * 0.045);
        let d = gf_box(p + vec2<f32>(cs * 0.02), b, cs * 0.06) + wob;
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let sh = smoothstep(cs * 0.07, -cs * 0.05, gf_box(p - vec2<f32>(cs * 0.035, cs * 0.055), b, cs * 0.08)) * 0.34;
        let grain = gf_hash(floor(s.pos * 1.3)) - 0.5;
        let fibre = gf_noise(s.pos * vec2<f32>(0.9, 0.12) + vec2<f32>(seed * 70.0)) - 0.5;
        var c = base * (1.0 + 0.09 * grain + 0.1 * fibre - 0.1 * u.y);
        c = mix(c, white, 0.3 * smoothstep(2.2, 0.2, -d) * step(p.x + p.y, 0.0));
        c = mix(c, base * 0.72, 0.5 * smoothstep(2.2, 0.2, -d) * step(0.0, p.x + p.y));
        out = gf_over(vec4<f32>(vec3<f32>(0.16, 0.12, 0.08), sh), c, aa);
    } else if (look == 6) {
        //  Doodle: a wobbly ink square that boils, shaded with a pencil
        let ink = vec3<f32>(0.13, 0.12, 0.18);
        let t = floor(s.time * 5.0);
        let wob = (gf_noise(s.pos * 0.2 + vec2<f32>(t * 7.3, seed * 31.0)) - 0.5) * cs * 0.1;
        let wob2 = (gf_noise(s.pos * 0.17 + vec2<f32>(seed * 13.0, t * 3.1 + 40.0)) - 0.5) * cs * 0.12;
        let b = vec2<f32>(h - inset - cs * 0.06);
        let d = gf_box(p, b, cs * 0.13) + wob;
        let d2 = gf_box(p + vec2<f32>(cs * 0.02, -cs * 0.015), b, cs * 0.1) + wob2;
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let lw = max(cs * 0.04, 1.1);
        var c = vec3<f32>(0.99, 0.975, 0.92);
        let hv = fract((s.pos.x + s.pos.y + wob * 0.7) / (cs * 0.15));
        let hatch = smoothstep(0.34, 0.18, abs(hv - 0.5)) * (0.5 + 0.5 * gf_noise(s.pos * 0.5 + vec2<f32>(t)));
        c = mix(c, base, clamp(0.3 + 0.62 * hatch, 0.0, 1.0) * smoothstep(-0.55, 0.2, u.x + u.y + 0.25) + 0.22);
        c = mix(c, ink, smoothstep(lw + 0.6, lw - 0.6, abs(d + lw)));
        c = mix(c, ink, 0.45 * smoothstep(lw * 0.7 + 0.6, lw * 0.7 - 0.6, abs(d2 + lw)));
        out = vec4<f32>(c, max(aa, 0.45 * smoothstep(lw * 0.7 + 0.6, lw * 0.7 - 0.6, abs(d2 + lw))));
    } else {
        //  Glass (and Milk, its frosted kin): a cut gem. The flat lets the window show through; the bevel catches the light on the side that faces
        //  it, splits it into a little colour, and turns dark on the side away; a glint lies across the top and a light wanders over the whole pile.
        let milk = step(3.5, f32(look));
        let rr = cs * 0.23;
        let b = vec2<f32>(h - inset);
        let d = gf_box(p, b, rr);
        let aa = clamp(0.5 - d, 0.0, 1.0);
        let bw = cs * 0.2;
        let t = clamp(-d / bw, 0.0, 1.0);
        let e = vec2<f32>(0.7, 0.0);
        let n = normalize(vec2<f32>(gf_box(p + e.xy, b, rr) - gf_box(p - e.xy, b, rr), gf_box(p + e.yx, b, rr) - gf_box(p - e.yx, b, rr)) + vec2<f32>(0.00001));
        let bev = (1.0 - t) * (1.0 - t);
        let lit = dot(n, vec2<f32>(-0.62, -0.78));
        let lp = max(lit, 0.0);
        let ln = max(-lit, 0.0);
        base = mix(base, white, 0.45 * milk);
        //  the flat: its colour, deeper towards the bottom
        var c = base * (0.95 - 0.3 * u.y);
        var al = mix(0.4, 0.84, milk);
        //  the bevel: white where it faces the light, and on the far side the light that went through comes out, in the gem's own colour
        c = mix(c, mix(base, white, 0.55), bev * lp);
        c += (base * 0.75 + white * 0.12) * bev * ln;
        c += vec3<f32>(n.x, -0.35 * abs(n.x), -n.x) * 0.14 * bev * (1.0 - milk);
        al = mix(al, 0.9, bev * (0.45 + 0.55 * max(lp, ln)));
        //  a gloss over its top half, ending in a curve
        let yc = 0.0 - 1.1 * u.x * u.x;
        let gloss = smoothstep(yc + 0.015, yc - 0.015, u.y) * clamp(0.3 - 0.42 * (u.y + 0.5), 0.0, 1.0) * smoothstep(0.25, 0.8, t);
        c = mix(c, white, gloss);
        al += gloss * 0.6;
        //  a spark of light near the corner, which now and then flares into a star
        let sp = p - vec2<f32>(-cs * 0.23, -cs * 0.25);
        let tw = pow(max(sin(s.time * 1.7 + seed * 60.0), 0.0), 24.0);
        let star = exp(-abs(sp.x) * (9.0 / cs)) * exp(-abs(sp.y) * (60.0 / cs)) + exp(-abs(sp.y) * (9.0 / cs)) * exp(-abs(sp.x) * (60.0 / cs));
        let spark = smoothstep(cs * 0.075, cs * 0.02, length(sp)) * 0.85 + star * tw * 0.9;
        c = mix(c, white, clamp(spark, 0.0, 1.0));
        al += spark * 0.7;
        //  its edge: a hairline of light all round, brightest towards the light
        let rim = smoothstep(1.5, 0.2, -d);
        c = mix(c, mix(base, white, 0.35 + 0.6 * lp), rim);
        al = mix(al, 0.95, rim);
        //  and a light that wanders over the whole pile
        let sw = s.pos.x + s.pos.y * 0.7 - (fract(s.time * 0.09 + 0.3) * 3.4 - 1.2) * 900.0;
        let band = exp(-pow(sw / 60.0, 2.0));
        c += (base * 0.35 + white * 0.16) * band;
        al += 0.2 * band;
        out = vec4<f32>(c, aa * clamp(al, 0.0, 1.0));
    }
    return vec4<f32>(clamp(out.rgb, vec3<f32>(0.0), vec3<f32>(1.0)), out.a * on);
}
