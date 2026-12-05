//  Peek Run's ground: what a stretch of land (and a ledge in the air) is made of, in the look's own colours.
//
//  A meadow is earth in layers, darker the deeper, with stones in it and roots hanging from the turf, which hangs over it in tufts and stands up in
//  blades that sway. Ice is pale and glassy, with cracks, a sheen across it and bubbles frozen in, under a blanket of snow that sags in drifts and
//  glints. A desert is sandstone in bands under rippled sand. A lava cave is dark rock with veins of lava glowing in it, under a scorched crust.
//  A neon city is plating in bolted panels with lit traces running through it, under a steel deck with a strip of light. A wasteland is dead
//  cracked earth with bones and skulls in it, under pale dust with a few dry stalks. Everything is placed by where it is in the world (tiles), so it stays put as the view
//  goes by and two stretches side by side agree on their layers.
//
//  values: where its left edge is in the world (tiles), a tile's size (pixels), the land (0 meadow, 1 ice, 2 desert, 3 the lava cave, 4 the neon city, 5 the wasteland), twice the look (0 Glass, 1 Retro, 2 UwU, 3 Cyber, 4 Milk,
//          5 Paper, 6 Doodle) plus what it is (0 ground, 1 a ledge); then, of ground: the height of the ground to its left plus 16 times the height to
//          its right (0: a pit), its own height, and where a pool of lava let into it starts (tiles from its left edge) and how wide it is (0: none;
//          negative: two that wide, the second 3.1 further on), over which nothing stands up; of a ledge: its number, and nothing more.
//  colors: what it is made of, and what lies on it.
//  The box starts PAD tiles above the top of the ground, for what stands up from it; a ledge's goes on HANG tiles under it, for what hangs.

const PAD: f32 = 0.4;

//  (whole numbers in, so neighbours agree: as vetris/well.wgsl)
fn gr_hash(p: vec2<f32>) -> f32 {
    var n = u32(i32(floor(p.x)) + 1048576) * 374761393u + u32(i32(floor(p.y)) + 1048576) * 668265263u;
    n = (n ^ (n >> 13u)) * 1274126177u;
    n = n ^ (n >> 16u);
    return f32(n & 16777215u) / 16777216.0;
}

fn gr_noise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    return mix(mix(gr_hash(i), gr_hash(i + vec2<f32>(1.0, 0.0)), u.x), mix(gr_hash(i + vec2<f32>(0.0, 1.0)), gr_hash(i + vec2<f32>(1.0, 1.0)), u.x), u.y);
}

fn gr_fbm(p: vec2<f32>) -> f32 {
    return 0.5 * gr_noise(p) + 0.3 * gr_noise(p * 2.03 + vec2<f32>(17.0, 5.0)) + 0.2 * gr_noise(p * 4.1 + vec2<f32>(31.0, 47.0));
}

//  The outline's colour and width (in 48ths of a tile), by look: as the scene's `dk` and `olw`.
fn gr_dk(look: i32) -> vec3<f32> {
    switch look {
        case 1 { return vec3<f32>(0.165, 0.102, 0.071); }
        case 2 { return vec3<f32>(0.42, 0.247, 0.431); }
        case 3 { return vec3<f32>(0.224, 1.0, 0.533); }
        case 4 { return vec3<f32>(0.353, 0.42, 0.541); }
        case 5 { return vec3<f32>(0.29, 0.231, 0.165); }
        case 6 { return vec3<f32>(0.11, 0.11, 0.11); }
        default { return vec3<f32>(0.078, 0.11, 0.173); }
    }
}
fn gr_olw(look: i32) -> f32 {
    switch look {
        case 1 { return 2.0; }
        case 2 { return 3.0; }
        case 3 { return 1.3; }
        case 5 { return 1.6; }
        case 6 { return 2.4; }
        default { return 0.0; }
    }
}

//  The lava's colour, as the scene's `lavc` (Cyber's is pink).
fn gr_lava(look: i32) -> vec3<f32> {
    if (look == 3) { return vec3<f32>(1.0, 0.17, 0.84); }
    return vec3<f32>(1.0, 0.43, 0.15);
}

//  How thick what lies on the ground is at x: turf in tufts with points, snow in sagging drifts, sand in a low wave.
fn gr_cap(x: f32, land: i32) -> f32 {
    if (land == 1) {
        return 0.25 + 0.11 * (0.5 + 0.5 * sin(x * 2.6 + 3.0 * gr_noise(vec2<f32>(x * 0.5, 3.0)))) + 0.05 * gr_noise(vec2<f32>(x * 3.1, 9.0));
    }
    if (land == 4) { return 0.13; }
    if (land == 5) { return 0.1 + 0.07 * gr_noise(vec2<f32>(x * 2.3, 6.0)) + 0.03 * gr_noise(vec2<f32>(x * 9.0, 7.0)); }
    if (land == 3) {
        return 0.1 + 0.1 * gr_noise(vec2<f32>(x * 4.7, 6.0)) + 0.05 * gr_noise(vec2<f32>(x * 11.0, 7.0));
    }
    if (land == 2) {
        return 0.15 + 0.045 * sin(x * 3.1 + 2.0 * gr_noise(vec2<f32>(x * 0.7, 5.0)));
    }
    let tri = abs(fract(x * 3.7 + 0.5 * gr_noise(vec2<f32>(x * 2.1, 1.0))) - 0.5) * 2.0;
    return 0.17 + 0.05 * gr_noise(vec2<f32>(x * 1.3, 2.0)) + 0.13 * pow(tri, 1.6);
}

//  How far what lies on it stands above the ground at x (snow heaped, sand rippled; turf has blades instead).
fn gr_heap(x: f32, land: i32) -> f32 {
    if (land == 1) { return 0.025 + 0.1 * gr_noise(vec2<f32>(x * 1.4, 21.0)); }
    if (land == 4) { return 0.0; }
    if (land == 5) { return 0.035 * gr_noise(vec2<f32>(x * 6.0, 25.0)); }
    if (land == 3) { return 0.07 * pow(gr_noise(vec2<f32>(x * 3.3, 25.0)), 2.0) + 0.02 * gr_noise(vec2<f32>(x * 13.0, 26.0)); }
    if (land == 2) { return 0.015 + 0.035 * (0.5 + 0.5 * sin(x * 5.0 + 3.0 * gr_noise(vec2<f32>(x * 0.6, 23.0)))); }
    return 0.0;
}

//  A blade of grass at (x, up) (up: tiles above the ground): how much of the point it covers, and how light it is.
fn gr_blades(x: f32, up: f32, time: f32, px: f32, tall: f32, dens: f32) -> vec2<f32> {
    var cov = 0.0;
    var lit = 0.0;
    for (var j = -1; j <= 1; j++) {
        let cell = floor(x * 8.0) + f32(j);
        let h1 = gr_hash(vec2<f32>(cell, 11.0));
        let h2 = gr_hash(vec2<f32>(cell, 12.0));
        let h3 = gr_hash(vec2<f32>(cell, 13.0));
        let hgt = (0.07 + 0.26 * h2 * h2) * tall;
        let t = up / hgt;
        if (t >= 0.0 && t < 1.0 && gr_hash(vec2<f32>(cell, 14.0)) < dens) {
            let c = (cell + 0.5 + (h1 - 0.5) * 0.8) / 8.0;
            let lean = (h3 - 0.5) * 0.16 + 0.035 * sin(time * 1.6 + c * 2.3);
            let w = 0.034 * (1.0 - t * t) + px * 0.3;
            let k = smoothstep(0.0, px, w - abs(x - c - lean * t * t));
            if (k > cov) { cov = k; lit = 0.8 + 0.34 * h3; }
        }
    }
    return vec2<f32>(cov, lit);
}

//  What the ground is inside, at (x, wy) in the world and d tiles under its top. `ln`: the look draws in lines (Cyber, Doodle), `lc` their colour.
fn gr_soil(x: f32, wy: f32, d: f32, land: i32, soil: vec3<f32>, top: vec3<f32>, amt: f32, ln: bool, lc: vec3<f32>, px: f32, time: f32, lava: vec3<f32>) -> vec3<f32> {
    let p = vec2<f32>(x, wy);
    var c = soil;
    var line = 0.0;                    // how much of the point a drawn line covers
    //  ice is blue whatever the look's earth is, and bluer the deeper
    if (land == 1 && !ln) { c = mix(mix(c, vec3<f32>(0.66, 0.85, 1.0), 0.5), vec3<f32>(0.36, 0.6, 0.92), 0.4 * smoothstep(0.2, 4.0, d)); }

    //  layers: each a little lighter or darker, a dark seam between them; the desert's stronger, and warmer and paler by turns
    let sy = wy * select(1.7, 2.3, land == 2) + 0.55 * gr_noise(vec2<f32>(x * 0.4, 3.0)) + 0.16 * gr_noise(vec2<f32>(x * 1.7, 8.0));
    let band = floor(sy);
    let bh = gr_hash(vec2<f32>(band, 77.0));
    let seam = 1.0 - smoothstep(0.0, 0.05 + 2.0 * px, fract(sy));
    if (land == 4) {
        //  the city: panels bolted in courses, a rivet in each corner, and lit traces along some courses with a pulse running down them
        let row = floor(wy * 2.0);
        let cell = vec2<f32>(x + 0.5 * step(0.5, fract(row * 0.5)), wy * 2.0);
        let f = fract(cell);
        let ex = min(f.x, 1.0 - f.x);
        let ey = min(f.y, 1.0 - f.y) * 0.5;
        let gap = 1.0 - smoothstep(0.012, 0.028 + px, min(ex, ey));
        c *= 0.86 + 0.26 * gr_hash(floor(cell) + vec2<f32>(0.0, 300.0));
        c *= 1.0 - 0.22 * smoothstep(0.3, 4.2, d);
        c += 0.05 * (1.0 - smoothstep(0.02, 0.06, (1.0 - f.y) * 0.5)) * (1.0 - gap);
        c *= 1.0 - 0.5 * gap;
        let rv = length(vec2<f32>(ex - 0.09, ey - 0.09));
        c = mix(c, c * 1.7 + 0.06, 1.0 - smoothstep(0.018, 0.026 + px, rv));
        let hr = gr_hash(vec2<f32>(row, 91.0));
        if (hr < 0.45 && d > 0.3) {
            let neon = select(vec3<f32>(0.24, 0.94, 1.0), vec3<f32>(1.0, 0.17, 0.84), hr < 0.2);
            let dy = abs(f.y - 0.5) * 0.5;
            let pulse = smoothstep(0.86, 1.0, fract(x * 0.13 - time * (0.25 + hr) + hr * 9.0));
            let lit = 0.3 + 0.7 * pulse;
            c = mix(c, mix(neon, vec3<f32>(1.0), 0.5 * pulse), (1.0 - smoothstep(0.008, 0.016 + px, dy)) * lit);
            c += neon * 0.16 * lit * (1.0 - smoothstep(0.0, 0.09, dy));
            //  and a drop down from it here and there, to a node
            let cx = floor(x * 0.5);
            if (gr_hash(vec2<f32>(cx, row + 40.0)) < 0.5) {
                let nx = (cx + 0.3 + 0.4 * gr_hash(vec2<f32>(cx, row + 70.0))) * 2.0;
                let below = (0.5 - f.y) * 0.5;
                if (below > 0.0 && below < 0.2) { c = mix(c, neon, (1.0 - smoothstep(0.008, 0.016 + px, abs(x - nx))) * lit); }
                c = mix(c, mix(neon, vec3<f32>(1.0), 0.6), (1.0 - smoothstep(0.03, 0.04 + px, length(vec2<f32>(x - nx, below - 0.2)))) );
            }
        }
    } else if (ln) {
        //  drawn: a broken line along each seam
        line = max(line, 0.55 * seam * step(0.35, gr_noise(vec2<f32>(x * 1.3 + band * 7.0, 40.0))));
    } else {
        let k = select(select(0.1, 0.07, land == 1), 0.2, land == 2) * amt;
        c *= 1.0 + (bh - 0.5) * 2.0 * k;
        if (land == 2) { c = mix(c, c * vec3<f32>(1.1, 0.9, 0.76), bh * amt); }
        c *= 1.0 - 0.13 * seam * amt;
        //  darker the deeper, in soft blotches, and grainy
        c *= 1.0 - select(0.3, 0.08, land == 1) * amt * smoothstep(0.3, 4.2, d);
        c *= 0.93 + select(0.14, 0.07, land == 1) * amt * gr_fbm(p * 0.9);
        c *= 1.0 + (gr_hash(p * 24.0) - 0.5) * 0.07 * amt;
    }

    //  ice: cracks, and a sheen in slanted bands
    if (land == 1) {
        let cr = abs(gr_noise(p * 0.55 + vec2<f32>(60.0, 0.0)) + 0.25 * gr_noise(p * 1.9 + vec2<f32>(5.0, 80.0)) - 0.62);
        let crack = (1.0 - smoothstep(0.0015, 0.005 + 1.5 * px, cr)) * step(0.3, gr_noise(p * 0.7 + vec2<f32>(40.0, 9.0)));
        if (ln) { line = max(line, 0.6 * crack); } else {
            c = mix(c, vec3<f32>(1.0), 0.42 * crack * amt);
            let sh = fract((x + wy) * 0.42 + 0.2 * gr_noise(p * 0.3));
            c += 0.1 * amt * (smoothstep(0.0, 0.03, sh) * (1.0 - smoothstep(0.1, 0.13, sh)) + smoothstep(0.2, 0.22, sh) * (1.0 - smoothstep(0.24, 0.26, sh)));
        }
    }

    //  the wasteland: the earth cracked from the top down
    if (land == 5) {
        let cr = abs(gr_noise(p * vec2<f32>(2.3, 0.8) + vec2<f32>(20.0, 70.0)) - 0.5);
        let crack = (1.0 - smoothstep(0.006, 0.02 + 1.5 * px, cr)) * (1.0 - smoothstep(0.4, 2.6, d));
        if (ln) { line = max(line, 0.6 * crack); } else { c *= 1.0 - 0.5 * crack; }
    }

    //  the cave: veins of lava through the rock, glowing and breathing (they show whatever the look)
    var glow = vec3<f32>(0.0);
    if (land == 3) {
        let cr = abs(gr_fbm(p * 1.05 + vec2<f32>(90.0, 30.0)) - 0.5);
        let beat = 0.72 + 0.28 * sin(time * 1.9 + x * 0.8 + wy * 1.3);
        let vein = (1.0 - smoothstep(0.006, 0.02 + 1.5 * px, cr)) * smoothstep(0.25, 0.7, d);
        glow = lava * (0.2 * (1.0 - smoothstep(0.0, 0.09, cr)) * smoothstep(0.25, 0.9, d) * beat);
        c = mix(c, mix(lava, vec3<f32>(1.0, 0.95, 0.6), 0.45 * beat), vein * beat);
    }

    //  stones in the earth (bubbles frozen in the ice): lit from above, dark under
    let G = 0.62;
    var often = select(select(select(0.5, 0.3, land == 1), 0.26, land == 2), 0.42, land == 3);
    if (land == 4) { often = 0.0; }
    if (land == 5) { often = 0.42; }
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let cell = floor(p / G) + vec2<f32>(f32(i), f32(j));
            if (gr_hash(cell + vec2<f32>(0.0, 500.0)) < often) {
                let ctr = (cell + vec2<f32>(0.25 + 0.5 * gr_hash(cell + vec2<f32>(3.0, 600.0)), 0.25 + 0.5 * gr_hash(cell + vec2<f32>(7.0, 700.0)))) * G;
                let hr = gr_hash(cell + vec2<f32>(11.0, 800.0));
                let r = G * (0.09 + 0.2 * hr * hr);
                let q = vec2<f32>(x - ctr.x, (ctr.y - wy) * select(1.35, 1.0, land == 1)) / r;      // down is positive, as on the screen
                let l = length(q);
                if (land == 5) {
                    //  the wasteland: bones, each a shaft with a knuckle at both ends, and now and then a skull
                    let rb = G * (0.13 + 0.15 * hr);
                    let an = gr_hash(cell + vec2<f32>(5.0, 900.0)) * 6.283;
                    let v = vec2<f32>(x - ctr.x, ctr.y - wy) / rb;
                    let w = vec2<f32>(v.x * cos(an) + v.y * sin(an), v.y * cos(an) - v.x * sin(an));
                    if (length(w) < 1.6 && d - (wy - ctr.y) > 0.5 + 1.4 * rb) {
                        var sd = 9.0;
                        var hole = 0.0;
                        if (gr_hash(cell + vec2<f32>(9.0, 950.0)) < 0.22) {
                            let bq = abs(w - vec2<f32>(0.0, 0.62)) - vec2<f32>(0.4, 0.3);
                            sd = min(length(w) - 0.78, length(max(bq, vec2<f32>(0.0))) + min(max(bq.x, bq.y), 0.0));
                            hole = 1.0 - smoothstep(0.17, 0.22, min(length(w - vec2<f32>(-0.3, 0.08)), length(w - vec2<f32>(0.3, 0.08))));
                            hole = max(hole, (1.0 - smoothstep(0.03, 0.06, abs(fract(w.x * 3.5) - 0.5) * 0.3)) * step(0.62, w.y));
                        } else {
                            sd = length(w - vec2<f32>(clamp(w.x, -1.0, 1.0), 0.0)) - 0.19;
                            sd = min(sd, length(vec2<f32>(abs(w.x) - 1.05, abs(w.y) - 0.2)) - 0.26);
                        }
                        let ink = smoothstep(2.0 * px / rb, 0.0, sd);
                        if (ln) { line = max(line, 0.8 * ink * smoothstep(-0.12 - 2.0 * px / rb, -0.12, sd)); } else {
                            var bc = vec3<f32>(0.9, 0.86, 0.74) * (1.0 - 0.2 * v.y) * (1.0 - 0.35 * smoothstep(-0.2, 0.0, sd));
                            bc = mix(bc, soil * 0.5, hole);
                            c = mix(c, mix(c, bc, 0.6 + 0.4 * amt), ink);
                        }
                    }
                    continue;
                }
                //  only where it is whole under what lies on the ground
                if (l < 1.0 + 3.0 * px / r && d - (wy - ctr.y) > 0.5 + r) {
                    let edge = smoothstep(1.0, 1.0 - 2.0 * px / r, l);
                    if (land == 1) {
                        let ring = edge * smoothstep(0.62, 0.8, l);
                        if (ln) { line = max(line, 0.7 * ring); } else {
                            c = mix(c, vec3<f32>(1.0), 0.5 * ring * amt + 0.1 * edge * amt);
                            c = mix(c, vec3<f32>(1.0), 0.8 * amt * (1.0 - smoothstep(0.1, 0.25, length(q - vec2<f32>(-0.3, -0.35)))));
                        }
                    } else if (ln) {
                        line = max(line, 0.8 * edge * smoothstep(1.0 - (0.03 + 2.0 * px) / r, 1.0 - 0.03 / r, l));
                    } else {
                        let grey = select(select(vec3<f32>(0.62, 0.63, 0.68), vec3<f32>(0.85, 0.63, 0.42), land == 2), vec3<f32>(0.42, 0.36, 0.4), land == 3);
                        var sc = mix(soil, grey, 0.5 + 0.2 * hr) * (1.0 - 0.26 * (0.45 * q.x + 0.9 * q.y));
                        sc *= 1.0 - 0.3 * smoothstep(0.72, 1.0, l);
                        sc = mix(sc, vec3<f32>(1.0), 0.3 * (1.0 - smoothstep(0.0, 0.3, length(q - vec2<f32>(-0.3, -0.4)))));
                        c = mix(c, mix(c, sc, 0.55 + 0.45 * amt), edge);
                    }
                }
            }
        }
    }

    //  roots hanging from the turf, each a thread that thins as it goes down
    if (land == 0) {
        for (var j = -1; j <= 1; j++) {
            let cell = floor(x / 0.8) + f32(j);
            let h1 = gr_hash(vec2<f32>(cell, 31.0));
            if (h1 < 0.62) {
                let h2 = gr_hash(vec2<f32>(cell, 32.0));
                let len = 0.45 + 0.75 * h2;
                if (d < len) {
                    let rx = (cell + 0.2 + 0.6 * gr_hash(vec2<f32>(cell, 33.0))) * 0.8 + 0.05 * sin(d * 10.0 + h1 * 40.0) + 0.1 * (h2 - 0.5) * d;
                    let w = 0.026 * (1.0 - d / len) + px * 0.4;
                    let k = smoothstep(0.0, px, w - abs(x - rx));
                    if (ln) { line = max(line, 0.7 * k); } else { c = mix(c, soil * 0.52, 0.8 * k * (0.5 + 0.5 * amt)); }
                }
            }
        }
    }
    return mix(c, lc, line) + glow;
}

//  What lies on the ground, at x and d tiles under its top, where it is `t` thick: turf in strokes of two greens, snow going blue in its shade and
//  glinting, sand with ripples.
fn gr_top(x: f32, d: f32, t: f32, land: i32, top: vec3<f32>, amt: f32, ln: bool, time: f32) -> vec3<f32> {
    let f = clamp(d / max(t, 0.01), 0.0, 1.0);
    var c = top;
    if (land == 4) {
        //  a steel deck: tread across it, a strip of light along its top that breathes, dark under
        c *= 0.88 + 0.12 * gr_noise(vec2<f32>(x * 3.0, 4.0));
        c *= 1.0 - 0.16 * step(fract(x * 9.0 + d * 9.0), 0.22) * step(0.3, f);
        let glow = (1.0 - smoothstep(0.1, 0.3, f)) * (0.7 + 0.3 * sin(time * 2.4 + x * 0.7));
        c = mix(c, vec3<f32>(0.3, 0.95, 1.0), 0.85 * glow);
        return c * (1.0 - 0.35 * smoothstep(0.6, 1.0, f));
    }
    if (land == 5) {
        //  pale dust, cracked
        if (!ln) {
            c *= 0.88 + 0.16 * gr_noise(vec2<f32>(x * 5.0, 3.0));
            c *= 1.0 - 0.3 * amt * (1.0 - smoothstep(0.02, 0.07, abs(gr_noise(vec2<f32>(x * 6.0, d * 8.0 + 40.0)) - 0.5)));
        }
        c = mix(c, vec3<f32>(1.0), 0.16 * (1.0 - smoothstep(0.0, 0.2, f)));
        return c * (1.0 - 0.26 * smoothstep(0.5, 1.0, f));
    }
    if (land == 3) {
        //  scorched crust: cracked, a paler edge on top, and hot where it meets the rock
        let ck = 1.0 - smoothstep(0.02, 0.06, abs(gr_noise(vec2<f32>(x * 7.0, d * 9.0 + 70.0)) - 0.5));
        if (!ln) { c *= (0.86 + 0.2 * gr_noise(vec2<f32>(x * 9.0, 3.0))) * (1.0 - 0.3 * ck * amt); }
        c = mix(c, vec3<f32>(1.0), 0.14 * (1.0 - smoothstep(0.0, 0.2, f)));
        return c * (1.0 - 0.3 * smoothstep(0.5, 1.0, f));
    }
    if (ln) { return c; }
    if (land == 1) {
        c = mix(c, c * vec3<f32>(0.74, 0.84, 0.97), 0.75 * amt * smoothstep(0.3, 1.0, f));
        c = mix(c, vec3<f32>(1.0), 0.5 * (1.0 - smoothstep(0.0, 0.25, f)));
        let cell = floor(vec2<f32>(x, d) * 22.0);
        let hs = gr_hash(cell + vec2<f32>(0.0, 900.0));
        if (hs < 0.05) { c = mix(c, vec3<f32>(1.0), pow(max(sin(time * 2.2 + hs * 900.0), 0.0), 8.0)); }
        return c;
    }
    if (land == 2) {
        c *= 0.95 + 0.1 * gr_noise(vec2<f32>(x * 6.0, d * 9.0));
        c *= 1.0 - 0.1 * amt * smoothstep(0.55, 0.9, 0.5 + 0.5 * sin(d * 70.0 + 2.5 * sin(x * 2.7)));
        c = mix(c, vec3<f32>(1.0), 0.22 * (1.0 - smoothstep(0.0, 0.2, f)));
        return c * (1.0 - 0.14 * amt * smoothstep(0.6, 1.0, f));
    }
    c *= 0.84 + 0.3 * gr_hash(vec2<f32>(floor(x * 15.0 + 2.0 * d), 5.0)) * amt + 0.16 * (1.0 - amt);
    c = mix(c, vec3<f32>(1.0), 0.2 * (1.0 - smoothstep(0.0, 0.16, f)));
    return c * (1.0 - 0.24 * amt * smoothstep(0.5, 1.0, f));
}

fn shade(s: Shader) -> vec4<f32> {
    let cs = max(s.a.y, 4.0);
    let land = i32(round(s.a.z));
    let kind = i32(round(s.a.w));
    let ledge = (kind % 2) == 1;
    let look = kind / 2;
    let soil = s.color.rgb;
    let top = s.color2.rgb;
    let px = 1.0 / (cs * max(s.scale, 0.5));           // a real pixel, in tiles
    let lx = s.pos.x / cs;                             // from its left edge, in tiles
    let wide = s.size.x / cs;
    let x = s.a.x + lx;
    let d = s.pos.y / cs - PAD;                        // under its top, in tiles
    let ln = look == 3 || look == 6;
    let dk = gr_dk(look);
    let lava = gr_lava(look);
    let lc = select(mix(soil, top, 0.55), dk, look == 6);
    let ow = gr_olw(look) / 48.0;
    var amt = 1.0;
    if (look == 2 || look == 4) { amt = 0.72; }

    if (ledge) {
        //  a slab with round corners, what lies on it over its top, and things hanging under it: roots, icicles, crumbs of sandstone
        let hx = wide * 0.5;
        let q = abs(vec2<f32>(lx - hx, d - 0.25)) - vec2<f32>(hx, 0.25) + vec2<f32>(0.16);
        let sd = length(max(q, vec2<f32>(0.0))) + min(max(q.x, q.y), 0.0) - 0.16;
        var c = vec3<f32>(0.0);
        var a = 0.0;
        //  under it
        let under = d - 0.5;
        if (under > -0.06 && lx > 0.14 && lx < wide - 0.14) {
            var n = 3.2;                 // how many to a tile, how often there is one, how long and how wide
            var often = 0.55;
            var l0 = 0.1;
            var l1 = 0.26;
            var w0 = 0.02;
            if (land == 1) { n = 3.6; often = 0.8; l0 = 0.14; l1 = 0.3; w0 = 0.07; }
            if (land == 2) { n = 4.5; often = 0.5; l0 = 0.04; l1 = 0.1; w0 = 0.05; }
            if (land == 3) { n = 3.0; often = 0.7; l0 = 0.08; l1 = 0.3; w0 = 0.09; }
            if (land == 4) { n = 2.6; often = 0.6; l0 = 0.12; l1 = 0.3; w0 = 0.02; }       // cables, a light at the end of each
            if (land == 5) { n = 3.0; often = 0.55; l0 = 0.07; l1 = 0.24; w0 = 0.055; }    // spurs of bone
            for (var j = -1; j <= 1; j++) {
                let cell = floor(x * n) + f32(j);
                let h1 = gr_hash(vec2<f32>(cell, 51.0));
                let h2 = gr_hash(vec2<f32>(cell, 52.0));
                if (h1 < often) {
                    let len = l0 + l1 * h2 * h2;
                    let t = clamp((under + 0.06) / (len + 0.06), 0.0, 1.0);
                    var cx = (cell + 0.5 + (h1 - 0.5) * 0.5) / n;
                    if (land == 0) { cx += 0.03 * sin(under * 14.0 + h2 * 30.0 + s.time * 1.3) * t; }
                    let w = w0 * select(select(1.0 - t, 1.0 - t * t, land == 1), 1.0 + 1.6 * smoothstep(0.8, 1.0, t), land == 4) + px * 0.3;
                    let k = smoothstep(0.0, px, w - abs(x - cx)) * step(under, len);
                    if (k > a) {
                        a = k;
                        if (land == 1) {
                            c = mix(mix(soil, vec3<f32>(1.0), 0.45), vec3<f32>(1.0), 0.6 * smoothstep(0.0, -0.03, x - cx - 0.01) * smoothstep(-0.05, -0.02, x - cx));
                        } else if (land == 2) {
                            c = soil * 0.82;
                        } else if (land == 4) {
                            c = mix(soil * 0.6, vec3<f32>(1.0, 0.17, 0.84), smoothstep(0.78, 0.9, t));
                        } else if (land == 5) {
                            c = vec3<f32>(0.88, 0.84, 0.72) * (0.75 + 0.5 * smoothstep(0.02, -0.04, x - cx));
                        } else if (land == 3) {
                            c = mix(soil * (0.8 + 0.5 * smoothstep(0.02, -0.04, x - cx)), lava, 0.5 * smoothstep(0.6, 1.0, t));
                        } else {
                            c = mix(soil * 0.55, top * 0.7, 0.35);
                        }
                        if (ln && land < 3) { c = lc; }
                    }
                }
            }
        }
        //  the slab itself
        let ins = smoothstep(px, -px, sd);
        if (ins > 0.0) {
            let t = gr_cap(x, land) * 0.62;
            var sc = gr_soil(x, -d - 20.0 * s.b.x, d + 3.0, land, soil, top, amt, ln, lc, px, s.time, lava);
            sc *= select(1.0 - 0.2 * amt * smoothstep(0.3, 0.5, d), 1.0, ln);
            let capk = smoothstep(px, -px, d - t);
            if (!ln) { sc *= 1.0 - 0.22 * amt * (1.0 - smoothstep(0.0, 0.1, d - t)) * (1.0 - capk); }
            sc = mix(sc, gr_top(x, d, t, land, top, amt, ln, s.time), capk);
            if (ow > 0.0) {
                sc = mix(sc, dk, smoothstep(ow * 0.5 + px, ow * 0.5, abs(d - t)) * select(1.0, 0.7, look == 3));
                sc = mix(sc, dk, smoothstep(-ow - px, -ow, sd));
            }
            c = mix(c, sc, ins);
            a = max(a, ins);
        }
        //  and what stands on it
        let up = -d;
        if (up > 0.0 && lx > 0.12 && lx < wide - 0.12) {
            if (land == 0) {
                let b = gr_blades(x, up, s.time, px, 0.7, 1.0);
                c = mix(c, top * b.y, b.x);
                a = max(a, b.x);
            } else {
                let fade = smoothstep(0.12, 0.4, lx) * smoothstep(0.12, 0.4, wide - lx);
                let k = smoothstep(px, -px, up - gr_heap(x, land) * 0.7 * fade);
                c = mix(c, mix(top, vec3<f32>(1.0), select(0.4, 0.0, land >= 3)), k);
                a = max(a, k);
            }
        }
        return vec4<f32>(c, a);
    }

    //  ── a stretch of ground ──
    let sides = round(s.b.x);
    let wy = s.b.y - d;                                 // how high in the world
    let openl = wy > (sides % 16.0) + 0.001;            // its left side is in the air here, and its right
    let openr = wy > floor(sides / 16.0) + 0.001;
    let rx = wide - lx;
    if (d < 0.0) {
        //  over it: blades of grass, heaped snow, the sand's ripple
        //  but nothing where a pool of lava is let into it
        let lw = abs(s.b.w);
        if (lw > 0.0) {
            let rel = lx - s.b.z;
            if ((rel > -0.14 && rel < lw + 0.14) || (s.b.w < 0.0 && rel > 2.96 && rel < lw + 3.24)) { return vec4<f32>(0.0); }
        }
        let up = -d;
        if (land == 0) {
            let b = gr_blades(x, up, s.time, px, 1.0, 1.0);
            return vec4<f32>(top * b.y, b.x);
        }
        let k = smoothstep(px, -px, up - gr_heap(x, land));
        if (land == 5) {
            //  the wasteland: a few dry stalks over its dust
            let b = gr_blades(x, up, s.time, px, 0.6, 0.22);
            return vec4<f32>(mix(top * 0.62 * b.y, top, k), max(k, b.x));
        }
        return vec4<f32>(mix(top, vec3<f32>(1.0), select(0.4, 0.0, land >= 3)), k);
    }
    //  what lies on it: over the top, and a little way down a side that is in the air
    var t = gr_cap(x, land);
    let side = select(0.13, 0.07, land == 2) * (0.7 + 0.6 * gr_noise(vec2<f32>(wy * 3.0, 14.0 + floor(s.a.x)))) * (1.0 - smoothstep(0.25, 1.15, d));
    var capd = d - t;                                   // under the lower edge of it (negative: in it)
    if (openl) { capd = min(capd, lx - side); }
    if (openr) { capd = min(capd, rx - side); }
    var c = gr_soil(x, wy, d, land, soil, top, amt, ln, lc, px, s.time, lava);
    if (!ln) {
        //  its shade on the earth under it, and a side in the air a little darker
        c *= 1.0 - 0.26 * amt * (1.0 - smoothstep(0.0, 0.13, capd));
        if (openl) { c *= 1.0 - 0.16 * amt * (1.0 - smoothstep(0.0, 0.45, lx)); }
        if (openr) { c *= 1.0 - 0.16 * amt * (1.0 - smoothstep(0.0, 0.45, rx)); }
    } else if (look == 6) {
        //  drawn: hatching under it
        let hk = step(fract((x + d) * 13.0), 0.16) * (1.0 - smoothstep(0.1, 0.3, capd + 0.08 * gr_noise(vec2<f32>(x * 5.0, 60.0))));
        c = mix(c, dk, 0.6 * hk);
    }
    let capk = smoothstep(px, -px, capd);
    c = mix(c, gr_top(x, min(d, t * 0.8), t, land, top, amt, ln, s.time), capk);
    if (ow > 0.0) {
        let o = select(1.0, 0.7, look == 3);
        c = mix(c, dk, o * smoothstep(ow * 0.5 + px, ow * 0.5, abs(capd)));
        c = mix(c, dk, o * smoothstep(ow + px, ow, d));
        if (openl) { c = mix(c, dk, o * smoothstep(ow + px, ow, lx)); }
        if (openr) { c = mix(c, dk, o * smoothstep(ow + px, ow, rx)); }
    }
    return vec4<f32>(c, 1.0);
}
