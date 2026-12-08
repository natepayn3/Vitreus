// The wallpaper transitions (Settings > Wallpaper > Transition): the picture the group holds comes in over what is under it, one of six ways.
//
// s.a.x progress (0..1) · s.a.y the honeycomb's hexagon radius, in pixels · s.a.z, s.a.w where it starts, in pixels from the group's corner (the honeycomb
// takes only the side: it sweeps in from the edge nearer there)
// s.b.x the honeycomb: how much of its order is the sweep (1) and how much chance (0) · s.b.y how long each hexagon takes to open (0..1 of the whole;
// the rest is the front's crossing, so a smaller one is a slower sweep)
// s.b.z unused · s.b.w which: 0 fade, 1 honeycomb, 2 ripple, 3 pixel, 4 wipe, 5 ink

// What `inside` gives back is the picture as the screen shows it, and what a shader returns is shown as it is, on Hyprland too: no decoding.
// (It used to be decoded to light on Hyprland, whose surface was once a float one read as light; since pleamar's surfaces are eight bits a channel
// everywhere, 2026-10-09, that decoding only darkened the picture for as long as the transition played.)
fn pic(s: Shader, p: vec2<f32>) -> vec4<f32> {
    return inside(s, clamp(p, vec2<f32>(0.0), s.size - vec2<f32>(1.0)));
}

fn hash(p: vec2<f32>) -> f32 {
    return fract(sin(dot(p, vec2<f32>(12.9898, 78.233))) * 43758.5453);
}
fn vnoise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let u = f * f * (3.0 - 2.0 * f);
    let a = hash(i);
    let b = hash(i + vec2<f32>(1.0, 0.0));
    let c = hash(i + vec2<f32>(0.0, 1.0));
    let d = hash(i + vec2<f32>(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
fn fbm(p: vec2<f32>) -> f32 {
    var v = 0.0;
    var a = 0.5;
    var q = p;
    for (var k = 0; k < 5; k = k + 1) {
        v = v + a * vnoise(q);
        q = q * 2.03 + vec2<f32>(17.0, 9.0);
        a = a * 0.5;
    }
    return v / 0.97;
}
// How far the farthest corner is from the start: a ring from there has covered the picture when it has come that far.
fn far_corner(s: Shader, o: vec2<f32>) -> f32 {
    return max(max(length(o), length(o - vec2<f32>(s.size.x, 0.0))), max(length(o - vec2<f32>(0.0, s.size.y)), length(o - s.size)));
}

// The honeycomb: each hexagon opens from its own middle until it fills its cell, swept in from the side (the edge nearer the start; the left from the
// middle) behind a front slanted like the picker's cards, with a little chance in the order.
fn honeycomb(s: Shader, p: vec2<f32>) -> vec4<f32> {
    let r = s.a.y;
    let sq3 = 1.7320508;
    let qf = (sq3 / 3.0 * p.x - p.y / 3.0) / r;
    let rf = (2.0 / 3.0 * p.y) / r;
    let yf = -qf - rf;
    var rx = round(qf);
    var ry = round(yf);
    var rz = round(rf);
    let dx = abs(rx - qf);
    let dy = abs(ry - yf);
    let dz = abs(rz - rf);
    if (dx > dy && dx > dz) {
        rx = -ry - rz;
    } else if (dy > dz) {
        ry = -rx - rz;
    } else {
        rz = -rx - ry;
    }
    let centre = vec2<f32>(r * sq3 * (rx + rz * 0.5), r * 1.5 * rz);
    let from_right = s.a.z > s.size.x * 0.5 + 1.0;
    let sp = vec2<f32>(select(centre.x, s.size.x - centre.x, from_right), centre.y);
    let n = normalize(vec2<f32>(1.0, -0.32));
    let u0 = min(0.0, dot(vec2<f32>(0.0, s.size.y), n));
    let u1 = max(dot(vec2<f32>(s.size.x, 0.0), n), dot(s.size, n));
    let wave = clamp((dot(sp, n) - u0) / (u1 - u0), 0.0, 1.0);
    let chance = hash(vec2<f32>(rx, rz));
    let lead = 1.0 - s.b.y;
    let delay = mix(chance, wave, s.b.x) * lead;
    let t = clamp((s.a.x - delay) / s.b.y, 0.0, 1.0);
    let ease = t * t * (3.0 - 2.0 * t);
    let q = p - centre;
    let a = r * sq3 * 0.5;
    let d = max(abs(q.x), max(abs(dot(q, vec2<f32>(0.5, 0.8660254))), abs(dot(q, vec2<f32>(-0.5, 0.8660254)))));
    let grown = a * ease * 1.05;
    if (grown < 1.0) {
        return vec4<f32>(0.0);
    }
    let sd = d - grown;
    let soft = 0.9 / s.scale;
    let cover = 1.0 - smoothstep(-soft, soft, sd);
    let c = pic(s, p);
    let rim = (1.0 - smoothstep(0.0, 5.0, -sd)) * (1.0 - ease);
    return vec4<f32>(mix(c.rgb, vec3<f32>(1.0), 0.28 * rim), c.a * cover);
}

// The ripple: a ring of water runs out from the start, the new picture inside it; the ring's crest bends the picture and catches a little light.
fn ripple(s: Shader, p: vec2<f32>, t: f32) -> vec4<f32> {
    let o = vec2<f32>(s.a.z, s.a.w);
    let band = 110.0;
    let r = t * (far_corner(s, o) + band);
    let v = p - o;
    let d = length(v);
    let dir = select(vec2<f32>(0.0), v / d, d > 0.001);
    let crest = exp(-pow((d - r + band * 0.35) / 34.0, 2.0));
    let c = pic(s, p - dir * crest * 28.0 * (1.0 - t));
    let cover = 1.0 - smoothstep(r - band, r, d);
    return vec4<f32>(c.rgb + vec3<f32>(0.10 * crest * (1.0 - t)), c.a * cover);
}

// The pixel one: the new picture arrives as coarse blocks that pop in one by one, then sharpen to the picture itself.
fn pixel(s: Shader, p: vec2<f32>, t: f32) -> vec4<f32> {
    let big = 48.0;
    let cell = floor(p / big);
    let h = hash(cell + vec2<f32>(3.0, 11.0));
    let pop = smoothstep(h * 0.45, h * 0.45 + 0.12, t);
    let b = max(1.0, big * (1.0 - smoothstep(0.5, 0.97, t)));
    var at = p;
    if (b > 1.5) {
        at = (floor(p / b) + vec2<f32>(0.5)) * b;
    }
    let c = pic(s, at);
    return vec4<f32>(c.rgb, c.a * pop);
}

// The wipe: a soft edge sweeps across, slanted like the picker's cards (the top ahead of the foot), from the left.
fn wipe(s: Shader, p: vec2<f32>, t: f32) -> vec4<f32> {
    let n = normalize(vec2<f32>(1.0, -0.32));
    let soft = 160.0;
    let u0 = min(0.0, dot(vec2<f32>(0.0, s.size.y), n));
    let u1 = max(dot(vec2<f32>(s.size.x, 0.0), n), dot(s.size, n));
    let e = mix(u0 - soft, u1 + soft, t * t * (3.0 - 2.0 * t));
    let u = dot(p, n);
    let c = pic(s, p);
    return vec4<f32>(c.rgb, c.a * (1.0 - smoothstep(e - soft * 0.5, e + soft * 0.5, u)));
}

// The ink: the new picture soaks in from the start through a cloudy edge, which is darker where it is still wet.
fn ink(s: Shader, p: vec2<f32>, t: f32) -> vec4<f32> {
    let o = vec2<f32>(s.a.z, s.a.w);
    let w = length(p - o) / far_corner(s, o);
    let v = 0.55 * w + 0.45 * fbm(p / 260.0);
    let th = t * 1.2 - 0.1;
    let cover = 1.0 - smoothstep(th - 0.05, th + 0.05, v);
    let wet = exp(-pow((v - th) / 0.04, 2.0)) * (1.0 - t);
    let c = pic(s, p);
    return vec4<f32>(c.rgb * (1.0 - 0.45 * wet), c.a * cover);
}

fn shade(s: Shader) -> vec4<f32> {
    let p = s.pos;
    let t = clamp(s.a.x, 0.0, 1.0);
    // Once it is over, the picture itself: no seams, whichever it was.
    if (t >= 0.999) {
        return pic(s, p);
    }
    let kind = i32(round(s.b.w));
    if (kind == 1) {
        return honeycomb(s, p);
    }
    if (kind == 2) {
        return ripple(s, p, t);
    }
    if (kind == 3) {
        return pixel(s, p, t);
    }
    if (kind == 4) {
        return wipe(s, p, t);
    }
    if (kind == 5) {
        return ink(s, p, t);
    }
    let c = pic(s, p);
    return vec4<f32>(c.rgb, c.a * t * t * (3.0 - 2.0 * t));
}
