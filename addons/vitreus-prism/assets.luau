-- The files the Vitreus Prism add-on installs, embedded so the add-on does not need to know
-- where its own folder is: the logic writes them to its data folder and copies them where they
-- belong. Palettes are adapted from Noctalia (https://github.com/noctalia-dev/noctalia, MIT);
-- each file says from = "Noctalia". Shaders and presets: XimoCP, MIT (as Vitreus).
return {
    presets = "prism-presets.toml",
    palettes = {
        "adw.toml",
        "cherry-blossom.toml",
        "cream-autumn.toml",
        "cream.toml",
        "cyberpunk.toml",
        "everdeer.toml",
        "gruber-darker.toml",
        "hexa34c.toml",
        "jokertheme.toml",
        "lilac-amoled.toml",
        "miasma.toml",
        "mine.toml",
        "monochrome.toml",
        "noctalia-legacy.toml",
        "oasis-abyss.toml",
        "occult-umbral.toml",
        "one.toml",
        "osaka-jade.toml",
        "oxide.toml",
        "oxocarbon.toml",
        "peche.toml",
        "vesper.toml",
    },
    themes = {
        { name = "uwu", files = { { src = "uwu-shader.glsl", dst = "shader.glsl" }, { src = "uwu-overlay.glsl", dst = "overlay.glsl" }, { src = "uwu-cursor.glsl", dst = "cursor.glsl" } } },
        { name = "proxy", files = { { src = "proxy-shader.glsl", dst = "shader.glsl" }, { src = "proxy-overlay.glsl", dst = "overlay.glsl" } } },
        { name = "retro", files = { { src = "retro-shader.glsl", dst = "shader.glsl" }, { src = "retro-overlay.glsl", dst = "overlay.glsl" } } },
        { name = "cyber", files = { { src = "cyber-shader.glsl", dst = "shader.glsl" }, { src = "cyber-overlay.glsl", dst = "overlay.glsl" } } },
        { name = "paper", files = { { src = "paper-shader.glsl", dst = "shader.glsl" }, { src = "paper-overlay.glsl", dst = "overlay.glsl" } } },
    },
    bodies = {
        ["adw.toml"] = [==[name    = "ADW"
from    = "Noctalia"

[palette]
ink = "#ffffff"
faint = "#ffffff"
mint = "#3584e4"
mintlo = "#1b6acb"
minthi = "#7db0ee"
onmint = "#ffffff"
tint = "#242424"
panel = "#1e1e1e"
deep    = "#141414"
off = "#3d3846"
alert = "#c01c28"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#ffffff"

[palette.terminal]
foreground = "#ffffff"
background = "#1e1e1e"
cursor = "#3584e4"
cursor_text = "#ffffff"
selection_bg = "#3584e4"
selection_fg = "#ffffff"

[palette.terminal.normal]
black = "#241f31"
red = "#c01c28"
green = "#2ec27e"
yellow = "#f5c211"
blue = "#1e78e4"
magenta = "#9841bb"
cyan = "#0ab9dc"
white = "#c0bfbc"
]==],
        ["cherry-blossom.toml"] = [==[name    = "Cherry Blossom"
from    = "Noctalia"

[palette]
ink = "#F3C7D7"
faint = "#EFDCE8"
mint = "#F2C1D4"
mintlo = "#e997b7"
minthi = "#ffffff"
onmint = "#2A1B21"
tint = "#2A1922"
panel = "#4D3745"
deep    = "#170e13"
off = "#5C1A28"
alert = "#EC8A92"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#2A1B21"

[palette.terminal]
foreground = "#F3C7D7"
background = "#2A1922"
cursor = "#EFDCE8"
cursor_text = "#2A1B21"
selection_bg = "#F2C1D4"
selection_fg = "#2A1B21"

[palette.terminal.normal]
black = "#0c0e14"
red = "#e64572"
green = "#89d36a"
yellow = "#d7a23a"
blue = "#4f8fff"
magenta = "#9d6dff"
cyan = "#43c9ff"
white = "#b7c4f2"
]==],
        ["cream-autumn.toml"] = [==[name    = "Cream Autumn"
from    = "Noctalia"

[palette]
ink = "#d4be98"
faint = "#a89984"
mint = "#e0a84a"
mintlo = "#d39224"
minthi = "#ecca90"
onmint = "#282828"
tint = "#282828"
panel = "#32302f"
deep    = "#161616"
off = "#504945"
alert = "#ea6962"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#282828"

[palette.terminal]
foreground = "#d4be98"
background = "#282828"
cursor = "#d4be98"
cursor_text = "#282828"
selection_bg = "#d4be98"
selection_fg = "#282828"

[palette.terminal.normal]
black = "#282828"
red = "#ea6962"
green = "#a9b665"
yellow = "#d8a657"
blue = "#7db2ba"
magenta = "#d3869b"
cyan = "#89b482"
white = "#d4be98"
]==],
        ["cream.toml"] = [==[name    = "Cream"
from    = "Noctalia"

[palette]
ink = "#d4be98"
faint = "#a89984"
mint = "#a9b665"
mintlo = "#909d4b"
minthi = "#c8d09d"
onmint = "#282828"
tint = "#282828"
panel = "#32302f"
deep    = "#161616"
off = "#504945"
alert = "#ea6962"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#282828"

[palette.terminal]
foreground = "#d4be98"
background = "#282828"
cursor = "#d4be98"
cursor_text = "#282828"
selection_bg = "#d4be98"
selection_fg = "#282828"

[palette.terminal.normal]
black = "#282828"
red = "#ea6962"
green = "#a9b665"
yellow = "#d8a657"
blue = "#7db2ba"
magenta = "#d3869b"
cyan = "#89b482"
white = "#d4be98"
]==],
        ["cyber-overlay.glsl"] = [==[// Vitreus Cyber window overlay: the theme's digital rain over the window -
// columns of tiny mirrored glyph clusters falling at different speeds with a
// brighter head and a fading tail (matrix.wgsl, compacted: 3x5 dot glyphs on a
// 12x16 cell instead of 5x7 on 17x24), kept at low alpha so the app content
// stays legible, plus very faint scanlines. Animated: follows the border clock.
// GLSL ES 1.00.

const vec3 MINT = vec3(0.0, 0.898, 1.0);    // #00e5ff trail fallback
const vec3 MINTHI = vec3(0.490, 0.953, 1.0); // #7df3ff head fallback

const float CW = 12.0;  // rain column width
const float CH = 16.0;  // rain row height

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Cyber colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Cheap deterministic hash in [0,1) (after matrix.wgsl).
float hash(vec2 q0) {
    vec2 q = fract(q0 * vec2(0.1031, 0.1030));
    q += dot(q, q.yx + vec2(33.33));
    return fract((q.x + q.y) * q.x);
}

vec4 window(vec2 uv) {
    vec4 s = umbriel_sample(uv); // premultiplied window pixels underneath
    vec2 p = uv * umbriel_size;  // logical px from the window's top-left
    float W = umbriel_size.x;
    float H = umbriel_size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    float t = umbriel_time;
    vec3 acc = umbriel_palette_count > 0 ? umbriel_palette_at(0.0).rgb : MINT;
    vec3 thi = theme_color(MINTHI, 0.0);

    // Faint scanlines: one dark line every 3 px, up to 5% darker.
    float lines = 0.5 + 0.5 * cos(p.y * 2.0943951);
    s.rgb *= 1.0 - 0.05 * lines;

    vec4 outc = s;

    // Digital rain, worked out per pixel from the column and row (no memory):
    // each column decides whether it rains, how fast, how long its trail and
    // where it started; the head is bright, the trail fades behind it.
    float col = floor(p.x / CW);
    float row = floor(p.y / CH);
    float rows = ceil(H / CH);
    float live = hash(vec2(col, 1.7));
    if (live >= 0.35) {
        float speed = 2.5 + 4.5 * hash(vec2(col, 4.1));   // rows a second
        float trail = 6.0 + 10.0 * hash(vec2(col, 9.3));
        float span = rows + trail + 6.0;
        float head = mod(t * speed + span * hash(vec2(col, 2.9)), span);
        float behind = head - row;
        if (behind >= 0.0 && behind <= trail) {
            // The glyph in this cell: a 3x5 dot grid, mirrored left to right so
            // it reads as a symbol; which symbol changes over time.
            float which = floor(t * (3.0 + 9.0 * step(behind, 1.0))
                          + hash(vec2(col, row)) * 40.0);
            vec2 local = fract(vec2(p.x / CW, p.y / CH));
            float gx = floor((local.x - 0.25) * 6.0);
            float gy = floor((local.y - 0.15) * 7.143);
            float inl = step(0.0, gx) * step(gx, 2.0)
                      * step(0.0, gy) * step(gy, 4.0);
            float fx = min(gx, 2.0 - gx);
            float on = inl
                     * step(0.5, hash(vec2(fx + col * 7.0 + which * 3.0,
                                           gy + row * 11.0)));
            float fade = pow(1.0 - behind / trail, 1.6);
            float tip = 1.0 - smoothstep(0.0, 1.2, behind);
            vec3 rgb = mix(acc, thi, tip);
            float a = on * mix(fade * 0.10, 0.18, tip);
            outc = over(outc, vec4(rgb * a, a));
        }
    }
    return outc;
}]==],
        ["cyber-shader.glsl"] = [==[// Vitreus Cyber border: a neon HUD frame around the window - a compact
// near-black slab in the window-background colour, a ~1 px neon hairline on its
// outer edge, four L-shaped corner brackets with a soft glow just outside the
// corners, a ruler of ticks under the bottom edge and a tiny terminal readout
// with a blinking block cursor at the bottom right (the Cyber HUD marks in
// bar_glass.plm and the CyHud component in vitreus.plm). Nothing is painted
// inside the client hole. Animated: the readout cycles and the cursor blinks.

const vec3 FILL_FB = vec3(4.0, 7.0, 13.0) / 255.0;   // #04070d frame fill fallback
const vec3 MINT = vec3(0.0, 0.898, 1.0);             // #00e5ff hairline fallback
const vec3 MINTHI = vec3(0.490, 0.953, 1.0);         // #7df3ff bracket core, readout
const vec3 CYBER_PINK = vec3(1.0, 43.0 / 255.0, 214.0 / 255.0); // Cyber deep #ff2bd6 halo

const float MT = 3.5;        // slab margin: hole edges + 3.5 land the hairline
                             // on pixel centres for full coverage
const float SR = 3.0;        // slab corner radius (Cyber corner_rounding 3)
const float OUTLINE = 0.5;   // hairline half-width: ~1 px visible with AA
const float BR_OFF = 6.5;    // bracket corner point, outward from the hole
                             // corner (+0.5 lands the stroke on pixel centres)
const float BR_ARM = 15.0;   // bracket arm length along each edge
const float BR_GLOW = 2.5;   // glow half-width (stroke 5 px)
const float BR_CORE = 0.85;  // core half-width (stroke 1.7 px)
const float TICK_START = 22.5; // first tick, from the left hole corner
const float TICK_GAP = 6.0;    // tick spacing
const float TICK_Y = 8.5;      // ticks start this far below the hole edge
const float TW = 0.55;         // tick half-width (1.1 px line)
const float GLOW_REACH = 14.0;   // exterior halo falloff, px from the slab edge
const float GLOW_STRENGTH = 0.6; // halo alpha at the slab edge

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Cyber colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Signed distance to an axis-aligned rounded rectangle centred on the origin.
float rrect_sd(vec2 p, vec2 half, float r) {
    vec2 q = abs(p) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Distance from p to the segment a-b (bracket arms).
float seg_sd(vec2 p, vec2 a, vec2 b) {
    vec2 v = b - a;
    float t = clamp(dot(p - a, v) / max(dot(v, v), 0.001), 0.0, 1.0);
    return length(p - a - t * v);
}

// Cheap deterministic hash in [0,1) for the readout glyph pattern.
float hash(vec2 q0) {
    vec2 q = fract(q0 * vec2(0.1031, 0.1030));
    q += dot(q, q.yx + vec2(33.33));
    return fract((q.x + q.y) * q.x);
}

vec4 border(vec2 uv) {
    float d = umbriel_border_distance(uv);
    if (d < 0.0) {
        return vec4(0.0); // never paint inside the client hole
    }
    vec2 size = umbriel_border_hole.zw * umbriel_size;
    vec2 p = (uv - umbriel_border_hole.xy) * umbriel_size;
    float W = size.x;
    float H = size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec3 acc = umbriel_palette_count > 0 ? umbriel_palette_at(0.0).rgb : MINT;
    vec3 bg = umbriel_palette_count > 0 ? umbriel_palette_at(0.25).rgb : FILL_FB;
    vec3 thi = theme_color(MINTHI, 0.0);

    // Compact frame fill: the window-background slot, rounded like the window.
    float sd = rrect_sd(p - vec2(W * 0.5, H * 0.5),
                        vec2(W * 0.5 + MT, H * 0.5 + MT), SR);

    // Soft exterior halo in Cyber's deep pink #ff2bd6 (the panel's magenta
    // bleed in the reference; the 4-slot palette does not expose `deep`, so it
    // is a fixed constant), drawn first so the slab and every mark cover their
    // inner part: quadratic falloff over GLOW_REACH px outside the rounded
    // slab edge, never inside the hole.
    float g = sd > 0.0 ? pow(max(0.0, 1.0 - sd / GLOW_REACH), 2.0) * GLOW_STRENGTH
                       : 0.0;
    vec4 outc = vec4(CYBER_PINK * g, g);

    float plate = 1.0 - smoothstep(-aa, aa, sd);
    outc = over(outc, vec4(bg * plate, plate));

    // Neon hairline (~1 px) after the fill, in the raw palette accent. A
    // sharper AA (half a pixel) keeps the centre pixel at full coverage, so the
    // edge matches the palette slot exactly instead of blending with the fill.
    float eaa = aa * 0.5;
    float band = smoothstep(-eaa, eaa, sd + OUTLINE)
               - smoothstep(-eaa, eaa, sd - OUTLINE);
    band = clamp(band, 0.0, 1.0);
    outc = over(outc, vec4(acc * band, band));

    // Four L-shaped corner brackets just outside the corners: a soft 5 px glow
    // in the accent at 16% under a crisp 1.7 px minthi core (CyHud brackets).
    for (int c = 0; c < 4; c++) {
        float sx = mod(float(c), 2.0) == 0.0 ? -1.0 : 1.0;
        float sy = float(c) < 2.0 ? -1.0 : 1.0;
        vec2 cp = vec2(sx < 0.0 ? -BR_OFF : W + BR_OFF,
                       sy < 0.0 ? -BR_OFF : H + BR_OFF);
        vec2 a0 = cp + vec2(0.0, -sy * BR_ARM);
        vec2 a1 = cp + vec2(-sx * BR_ARM, 0.0);
        float ds = min(seg_sd(p, a0, cp), seg_sd(p, cp, a1));
        float glow = 1.0 - smoothstep(-aa, aa, ds - BR_GLOW);
        outc = over(outc, vec4(acc * glow * 0.16, glow * 0.16));
        float core = 1.0 - smoothstep(-aa, aa, ds - BR_CORE);
        outc = over(outc, vec4(thi * core, core));
    }

    // Ruler of ticks under the bottom edge: 14 ticks from 22 px in, every 4th
    // long (6 px), the rest short (3 px), 1.1 px wide cyan at 70%. A sharper
    // AA (half a pixel) keeps the centre pixel at full coverage.
    float taa = aa * 0.5;
    for (int k = 0; k < 14; k++) {
        float xc = TICK_START + float(k) * TICK_GAP;
        float len = mod(float(k), 4.0) == 0.0 ? 6.0 : 3.0;
        // Centre each tick on a pixel row: long spans 8.5..14.5, short 9..12.
        float yc = H + TICK_Y + (len == 6.0 ? 3.0 : 2.5);
        float cov = (1.0 - smoothstep(-taa, taa, abs(p.x - xc) - TW))
                  * (1.0 - smoothstep(-taa, taa, abs(p.y - yc) - len * 0.5));
        outc = over(outc, vec4(acc * cov * 0.7, cov * 0.7));
    }

    // Terminal readout at the bottom right: eight 2x3 hex-like blocks cycling
    // through three patterns every 1/7 s, plus a block cursor blinking at
    // 1.7 Hz (the shell's SYS readouts, compacted to blocks).
    float cyc = mod(floor(umbriel_time * 7.0), 3.0);
    float ry = H + 9.0;
    for (int j = 0; j < 8; j++) {
        float on = step(0.45, hash(vec2(float(j), cyc * 7.31 + 1.7)));
        vec2 bc = vec2(W - 44.5 + float(j) * 3.6, ry + 1.5);
        float cov = (1.0 - smoothstep(-aa, aa, abs(p.x - bc.x) - 1.0))
                  * (1.0 - smoothstep(-aa, aa, abs(p.y - bc.y) - 1.5));
        cov *= on;
        outc = over(outc, vec4(thi * cov * 0.6, cov * 0.6));
    }
    float blink = mod(umbriel_time * 1.7, 1.0) < 0.5 ? 0.9 : 0.0;
    vec2 cc = vec2(W - 9.5, H + 10.5);
    float cv = (1.0 - smoothstep(-aa, aa, abs(p.x - cc.x) - 2.0))
             * (1.0 - smoothstep(-aa, aa, abs(p.y - cc.y) - 3.5));
    cv *= blink;
    outc = over(outc, vec4(thi * cv, cv));
    return outc;
}]==],
        ["cyberpunk.toml"] = [==[name    = "Cyberpunk"
from    = "Noctalia"

[palette]
ink = "#5C8AC4"
faint = "#9B6BC1"
mint = "#C4A82E"
mintlo = "#9b8524"
minthi = "#dcc668"
onmint = "#0E1015"
tint = "#0C1017"
panel = "#11151D"
deep    = "#07090d"
off = "#45A0D6"
alert = "#B32D2D"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#0E1015"

[palette.terminal]
foreground = "#d8e0ff"
background = "#0a0d14"
cursor = "#d8e0ff"
cursor_text = "#0a0d14"
selection_bg = "#d8e0ff"
selection_fg = "#0a0d14"

[palette.terminal.normal]
black = "#0c0e14"
red = "#e64572"
green = "#89d36a"
yellow = "#d7a23a"
blue = "#4f8fff"
magenta = "#9d6dff"
cyan = "#43c9ff"
white = "#b7c4f2"
]==],
        ["everdeer.toml"] = [==[name    = "Everdeer"
from    = "Noctalia"

[palette]
ink = "#f4ded9"
faint = "#dfc0b8"
mint = "#ffb4a3"
mintlo = "#ff8a70"
minthi = "#fff7f5"
onmint = "#621000"
tint = "#1c110e"
panel = "#291d1a"
deep    = "#0f0908"
off = "#58423c"
alert = "#ffb4ab"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#621000"

[palette.terminal]
foreground = "#f1dfdb"
background = "#1a110f"
cursor = "#f1dfdb"
cursor_text = "#534340"
selection_bg = "#561f12"
selection_fg = "#ffb4a3"

[palette.terminal.normal]
black = "#1a110f"
red = "#ffb4ab"
green = "#ffb4a3"
yellow = "#dbc58c"
blue = "#ffdad2"
magenta = "#ffdad2"
cyan = "#e7bdb4"
white = "#f1dfdb"
]==],
        ["gruber-darker.toml"] = [==[name    = "Gruber Darker"
from    = "Noctalia"

[palette]
ink = "#e4e4ef"
faint = "#95a99f"
mint = "#ffdd33"
mintlo = "#ffd400"
minthi = "#ffeb85"
onmint = "#181818"
tint = "#181818"
panel = "#282828"
deep    = "#0d0d0d"
off = "#484848"
alert = "#f43841"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#181818"

[palette.terminal]
foreground = "#e4e4ef"
background = "#181818"
cursor = "#e4e4ef"
cursor_text = "#181818"
selection_bg = "#5f627f"
selection_fg = "#f4f4ff"

[palette.terminal.normal]
black = "#181818"
red = "#f43841"
green = "#73c936"
yellow = "#ffdd33"
blue = "#96a6c8"
magenta = "#9e95c7"
cyan = "#95a99f"
white = "#e4e4ef"
]==],
        ["hexa34c.toml"] = [==[name    = "Hexa34C"
from    = "Noctalia"

[palette]
ink = "#dfe4dc"
faint = "#c1c9be"
mint = "#9ad4a1"
mintlo = "#76c580"
minthi = "#d4edd7"
onmint = "#003916"
tint = "#101510"
panel = "#101510"
deep    = "#090c09"
off = "#8b9389"
alert = "#ffb4ab"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#003916"

[palette.terminal]
foreground = "#dfe4dc"
background = "#101510"
cursor = "#dfe4dc"
cursor_text = "#414941"
selection_bg = "#003916"
selection_fg = "#9ad4a1"

[palette.terminal.normal]
black = "#101510"
red = "#ffb4ab"
green = "#9ad4a1"
yellow = "#a1ced8"
blue = "#b5f1bc"
magenta = "#d3e8d2"
cyan = "#b7ccb6"
white = "#dfe4dc"
]==],
        ["jokertheme.toml"] = [==[name    = "JokerTheme"
from    = "Noctalia"

[palette]
ink = "#5C8AC4"
faint = "#9B6BC1"
mint = "#2ec436"
mintlo = "#249b2b"
minthi = "#68dc6f"
onmint = "#0E1015"
tint = "#0C1017"
panel = "#11151D"
deep    = "#07090d"
off = "#45A0D6"
alert = "#B32D2D"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#0E1015"

[palette.terminal]
foreground = "#d8e0ff"
background = "#0a0d14"
cursor = "#d8e0ff"
cursor_text = "#0a0d14"
selection_bg = "#d8e0ff"
selection_fg = "#0a0d14"

[palette.terminal.normal]
black = "#0c0e14"
red = "#e64572"
green = "#89d36a"
yellow = "#d7a23a"
blue = "#4f8fff"
magenta = "#9d6dff"
cyan = "#43c9ff"
white = "#b7c4f2"
]==],
        ["lilac-amoled.toml"] = [==[name    = "Lilac AMOLED"
from    = "Noctalia"

[palette]
ink = "#e8d8ff"
faint = "#b58fff"
mint = "#b58fff"
mintlo = "#935cff"
minthi = "#ebe1ff"
onmint = "#000000"
tint = "#000000"
panel = "#110d1a"
deep    = "#000000"
off = "#4c3a70"
alert = "#ff6f9b"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#000000"

[palette.terminal]
foreground = "#e8d8ff"
background = "#000000"
cursor = "#e8d8ff"
cursor_text = "#000000"
selection_bg = "#4c3a70"
selection_fg = "#e8d8ff"

[palette.terminal.normal]
black = "#000000"
red = "#ff6f9b"
green = "#a8e6cf"
yellow = "#d8b4ff"
blue = "#b58fff"
magenta = "#c79aff"
cyan = "#e0c1ff"
white = "#e8d8ff"
]==],
        ["miasma.toml"] = [==[name    = "Miasma"
from    = "Noctalia"

[palette]
ink = "#c2c2b0"
faint = "#c9a554"
mint = "#c9a554"
mintlo = "#b28c38"
minthi = "#ddc692"
onmint = "#222222"
tint = "#222222"
panel = "#2a2a2a"
deep    = "#131313"
off = "#666666"
alert = "#b36d43"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#222222"

[palette.terminal]
foreground = "#c2c2b0"
background = "#222222"
cursor = "#c7c7c7"
cursor_text = "#eeeeee"
selection_bg = "#e5c47b"
selection_fg = "#000000"

[palette.terminal.normal]
black = "#000000"
red = "#685742"
green = "#5f875f"
yellow = "#b36d43"
blue = "#78824b"
magenta = "#bb7744"
cyan = "#c9a554"
white = "#d7c483"
]==],
        ["mine.toml"] = [==[name    = "Mine"
from    = "Noctalia"

[palette]
ink = "#e1e2d5"
faint = "#e1e2d5"
mint = "#e1e2d5"
mintlo = "#cbcdb7"
minthi = "#ffffff"
onmint = "#1d1b1d"
tint = "#1d1b1d"
panel = "#262427"
deep    = "#100f10"
off = "#000023"
alert = "#d94a59"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1d1b1d"

[palette.terminal]
foreground = "#E1E2D5"
background = "#1D1B1D"
cursor = "#E1E2D5"
cursor_text = "#1D1B1D"
selection_bg = "#E1E2D5"
selection_fg = "#1D1B1D"

[palette.terminal.normal]
black = "#120f18"
red = "#D94A59"
green = "#3DCC61"
yellow = "#FFD400"
blue = "#4ea8de"
magenta = "#5a189a"
cyan = "#04a6c2"
white = "#E1E2D5"
]==],
        ["monochrome.toml"] = [==[name    = "Monochrome"
from    = "Noctalia"

[palette]
ink = "#828282"
faint = "#5d5d5d"
mint = "#aaaaaa"
mintlo = "#909090"
minthi = "#d3d3d3"
onmint = "#111111"
tint = "#111111"
panel = "#191919"
deep    = "#090909"
off = "#3c3c3c"
alert = "#dddddd"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#111111"

[palette.terminal]
foreground = "#828282"
background = "#111111"
cursor = "#aaaaaa"
cursor_text = "#111111"
selection_bg = "#828282"
selection_fg = "#111111"

[palette.terminal.normal]
black = "#191919"
red = "#dddddd"
green = "#cccccc"
yellow = "#aaaaaa"
blue = "#a7a7a7"
magenta = "#dddddd"
cyan = "#cccccc"
white = "#828282"
]==],
        ["noctalia-legacy.toml"] = [==[name    = "Noctalia legacy"
from    = "Noctalia"

[palette]
ink = "#e9e4f0"
faint = "#a79ab0"
mint = "#c7a1d8"
mintlo = "#b27dc9"
minthi = "#eadbf0"
onmint = "#1a151f"
tint = "#1c1822"
panel = "#262130"
deep    = "#0f0d13"
off = "#3e364e"
alert = "#e9899d"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1a151f"

[palette.terminal]
foreground = "#e9e4f0"
background = "#1c1822"
cursor = "#c7a1d8"
cursor_text = "#1c1822"
selection_bg = "#e9e4f0"
selection_fg = "#1c1822"

[palette.terminal.normal]
black = "#262130"
red = "#e9899d"
green = "#e0b7c9"
yellow = "#c7a1d8"
blue = "#a984c4"
magenta = "#e9899d"
cyan = "#e0b7c9"
white = "#e9e4f0"
]==],
        ["oasis-abyss.toml"] = [==[name    = "Oasis Abyss"
from    = "Noctalia"

[palette]
ink = "#FFDACC"
faint = "#F0EBE6"
mint = "#D06666"
mintlo = "#c43f3f"
minthi = "#e3a5a5"
onmint = "#1A1A1A"
tint = "#1A1A1A"
panel = "#080808"
deep    = "#0e0e0e"
off = "#5E5148"
alert = "#FFA0A0"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1A1A1A"

[palette.terminal]
foreground = "#F0EBE6"
background = "#000000"
cursor = "#F58888"
cursor_text = "#000000"
selection_bg = "#5A3824"
selection_fg = "#F0EBE6"

[palette.terminal.normal]
black = "#000000"
red = "#D06666"
green = "#53D390"
yellow = "#F0E68C"
blue = "#519BFF"
magenta = "#C28EFF"
cyan = "#5ABAAE"
white = "#DDDBD5"
]==],
        ["occult-umbral.toml"] = [==[name    = "Occult Umbral"
from    = "Noctalia"

[palette]
ink = "#E4DED2"
faint = "#F2EADF"
mint = "#8B2E2E"
mintlo = "#652121"
minthi = "#c34949"
onmint = "#1C1C28"
tint = "#0A0A12"
panel = "#14141E"
deep    = "#06060a"
off = "#3A3A4A"
alert = "#C25B5B"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1C1C28"

[palette.terminal]
foreground = "#E4DED2"
background = "#0A0A12"
cursor = "#E4DED2"
cursor_text = "#0A0A12"
selection_bg = "#E4DED2"
selection_fg = "#0A0A12"

[palette.terminal.normal]
black = "#1C1C28"
red = "#C25B5B"
green = "#8BAA82"
yellow = "#E6C27A"
blue = "#6270A8"
magenta = "#9A7398"
cyan = "#95B3B0"
white = "#F2EADF"
]==],
        ["one.toml"] = [==[name    = "One"
from    = "Noctalia"

[palette]
ink = "#bbc2cf"
faint = "#61afef"
mint = "#61afef"
mintlo = "#3398ea"
minthi = "#acd5f7"
onmint = "#1e2127"
tint = "#1e2127"
panel = "#282c34"
deep    = "#101215"
off = "#3e4451"
alert = "#e06c75"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1e2127"

[palette.terminal]
foreground = "#abb2bf"
background = "#1e2127"
cursor = "#528bff"
cursor_text = "#1e2127"

[palette.terminal.normal]
black = "#1e2127"
red = "#e06c75"
green = "#98c379"
yellow = "#e5c07b"
blue = "#61afef"
magenta = "#c678dd"
cyan = "#56b6c2"
white = "#abb2bf"
]==],
        ["osaka-jade.toml"] = [==[name    = "Osaka jade"
from    = "Noctalia"

[palette]
ink = "#A6B5B1"
faint = "#99A8A4"
mint = "#1E9177"
mintlo = "#156754"
minthi = "#2dd4ae"
onmint = "#B8C8C4"
tint = "#081512"
panel = "#0F251F"
deep    = "#040c0a"
off = "#1B6352"
alert = "#933636"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#B8C8C4"

[palette.terminal]
foreground = "#dadada"
background = "#141b1e"
cursor = "#dadada"
cursor_text = "#141b1e"
selection_bg = "#141b1e"
selection_fg = "#dadada"

[palette.terminal.normal]
black = "#232a2d"
red = "#e57474"
green = "#8ccf7e"
yellow = "#e5c76b"
blue = "#67b0e8"
magenta = "#c47fd5"
cyan = "#6cbfbf"
white = "#b3b9b8"
]==],
        ["oxide.toml"] = [==[name    = "Oxide"
from    = "Noctalia"

[palette]
ink = "#E6DBD3"
faint = "#B8ACA2"
mint = "#B85A30"
mintlo = "#904625"
minthi = "#d68764"
onmint = "#1D1816"
tint = "#231D1B"
panel = "#2E2623"
deep    = "#13100f"
off = "#3E3532"
alert = "#C25D4E"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#1D1816"

[palette.terminal]
foreground = "#E6DBD3"
background = "#231D1B"
cursor = "#B85A30"
cursor_text = "#1D1816"
selection_bg = "#B8ACA2"
selection_fg = "#1D1816"

[palette.terminal.normal]
black = "#1D1816"
red = "#C25D4E"
green = "#8B9A5A"
yellow = "#D8A657"
blue = "#B85A30"
magenta = "#CC8977"
cyan = "#C4856A"
white = "#B8ACA2"
]==],
        ["oxocarbon.toml"] = [==[name    = "Oxocarbon"
from    = "Noctalia"

[palette]
ink = "#f2f4f8"
faint = "#dde1e6"
mint = "#33b1ff"
mintlo = "#009dff"
minthi = "#85d0ff"
onmint = "#161616"
tint = "#161616"
panel = "#262626"
deep    = "#0c0c0c"
off = "#525252"
alert = "#ee5396"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#161616"

[palette.terminal]
foreground = "#f2f4f8"
background = "#161616"
cursor = "#f2f4f8"
cursor_text = "#161616"
selection_bg = "#f2f4f8"
selection_fg = "#161616"

[palette.terminal.normal]
black = "#262626"
red = "#ee5396"
green = "#42be65"
yellow = "#82cfff"
blue = "#33b1ff"
magenta = "#ff7eb6"
cyan = "#3ddbd9"
white = "#dde1e6"
]==],
        ["paper-overlay.glsl"] = [==[// Vitreus Paper window overlay: the inner half of the one sheet, paired with
// shader.glsl. A light 5% wash of the window-background paper colour unites
// the content with the sheet, then the same brown edge wear, fibres, soft
// mottling and stains as the border continue inward from the window edge
// (the same tear outline and tone, so the worn band crosses the seam without
// a step), and the two washi tape strips continue over the top corners. The
// sheet looks like the Paper theme's drawers and the settings panel. Static,
// palette-aware, legible; source alpha preserved. GLSL ES 1.00.

const vec3 DEEP = vec3(90.0, 77.0, 61.0) / 255.0;       // #5a4d3d Paper deep
const vec3 PAPER_FB = vec3(239.0, 228.0, 205.0) / 255.0; // #efe4cd paper fallback
const vec3 TAPE_Y = vec3(233.0, 219.0, 168.0) / 255.0;  // #e9dba8 washi yellow
const vec3 TAPE_L = vec3(217.0, 198.0, 230.0) / 255.0;  // #d9c6e6 washi lavender

const float B = 2.0;           // clean margin outside the hole (matches border)
const float SR = 6.0;          // corner rounding (Paper corner_rounding 6)
const float ROT_L = -0.13963;  // -8 deg, left tape
const float ROT_R = -0.03491;  // -2 deg, right tape

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Signed distance to an axis-aligned rounded rectangle centred on the origin.
float rrect_sd(vec2 p, vec2 half, float r) {
    vec2 q = abs(p) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Cheap deterministic hash in [0,1) and value noise (after paper.wgsl).
float hash(vec2 q0) {
    vec2 q = fract(q0 * vec2(0.1031, 0.1030));
    q += dot(q, q.yx + vec2(33.33));
    return fract((q.x + q.y) * q.x);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// One side's torn outline, 0 to 1 (paper.wgsl tear_line), identical to the
// border's so the tear and wear line up across the window edge.
float tear_line(float a, float key) {
    float temper = 0.4 + 0.6 * vnoise(vec2(key * 0.37, 1.3));
    float busy = smoothstep(0.22, 0.7, vnoise(vec2(a * 0.035, key + 11.0)));
    float slow = vnoise(vec2(a * 0.07, key));
    float mid = vnoise(vec2(a * 0.33, key + 3.7));
    float ridged = 1.0 - abs(2.0 * vnoise(vec2(a * 0.19, key + 6.2)) - 1.0);
    float fine = vnoise(vec2(a * 1.9, key + 9.1));
    float raw = slow * 0.34 + mid * 0.26 + ridged * ridged * 0.26 + fine * 0.14;
    return clamp(raw * mix(0.18, 1.25, busy) * temper + 0.04 * fine, 0.0, 1.0);
}

// The tear outline value (0..1) at p, each side keyed by its own noise.
float tear_at(vec2 p, float W, float H) {
    float dxl = p.x;
    float dxr = W - p.x;
    float dyt = p.y;
    float dyb = H - p.y;
    float near_v = min(dxl, dxr);
    float near_h = min(dyt, dyb);
    float on_v = smoothstep(-8.0, 8.0, near_h - near_v);
    float key_v = mix(31.0, 7.0, step(dxl, dxr)) * 13.7;
    float key_h = mix(53.0, 19.0, step(dyt, dyb)) * 13.7;
    float tear_v = tear_line(p.y, key_v);
    float tear_h = tear_line(p.x, key_h);
    return mix(tear_h, tear_v, on_v);
}

// The brown edge wear and paper grain (paper.wgsl): rubbed darker from the
// torn outline inward to a depth that wanders along the sides, in patches,
// plus long fibres, soft mottling, a faint stain or two. Returns alpha 0..0.6.
float paper_ink(vec2 p, float W, float H, float tear, float sd_b) {
    float dxl = p.x;
    float dxr = W - p.x;
    float dyt = p.y;
    float dyb = H - p.y;
    float near_v = min(dxl, dxr);
    float near_h = min(dyt, dyb);
    float on_v = smoothstep(-8.0, 8.0, near_h - near_v);
    float key_v = mix(31.0, 7.0, step(dxl, dxr)) * 13.7;
    float key_h = mix(53.0, 19.0, step(dyt, dyb)) * 13.7;
    float reach = 0.4 + 7.4 * tear;
    float into = reach - sd_b;
    float cover = clamp(into + 0.5, 0.0, 1.0);
    float wander = mix(vnoise(vec2(p.x * 0.06, key_h + 5.3)),
                       vnoise(vec2(p.y * 0.06, key_v + 5.3)), on_v);
    float depth = 3.0 + 15.0 * wander * wander + 4.0 * tear;
    float blot = 0.55 + 0.9 * vnoise(p * 0.21);
    float wear = pow(clamp(1.0 - into / depth, 0.0, 1.0), 1.6) * blot;
    float fib = vnoise(vec2(p.x * 0.85, p.y * 0.1))
              * vnoise(vec2(p.x * 0.09, p.y * 0.75));
    float crumple = vnoise(p * 0.045) * 0.6
                  + vnoise(p * 0.13 + vec2(3.0, 8.0)) * 0.4;
    float stain = smoothstep(0.66, 0.92, vnoise(p * 0.017 + vec2(7.0, 2.0)));
    return clamp(wear * 0.34 + fib * 0.07 + (crumple - 0.5) * 0.12
                 + stain * 0.08, 0.0, 0.6) * cover;
}

// One washi strip (settings drawer): pastel fill at 86%, a 1 px deep edge at
// 22%, a white highlight line 1.2 px wide 4 px above its centre at 30%.
vec4 tape(vec4 dst, vec2 p, vec2 c, vec2 half, float rot, vec3 col, float aa) {
    vec2 q = p - c;
    float cr = cos(rot);
    float sr = sin(rot);
    q = vec2(cr * q.x + sr * q.y, -sr * q.x + cr * q.y);
    vec2 e = abs(q) - half;
    float sd = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0);
    float inside = 1.0 - smoothstep(-aa, aa, sd);
    float a = inside * 0.86;
    dst = over(dst, vec4(col * a, a));
    float inner1 = 1.0 - smoothstep(-aa, aa, sd + 1.0);
    float edge = clamp(inside - inner1, 0.0, 1.0) * 0.22;
    dst = over(dst, vec4(DEEP * edge, edge));
    float hl = inside * (1.0 - smoothstep(0.6 - aa, 0.6 + aa, abs(q.y + 4.0)))
             * (1.0 - smoothstep(-aa, aa, abs(q.x) - (half.x - 1.5)));
    float ha = hl * 0.30;
    return over(dst, vec4(vec3(1.0) * ha, ha));
}

vec4 window(vec2 uv) {
    vec4 s = umbriel_sample(uv); // premultiplied window pixels underneath
    vec2 p = uv * umbriel_size;  // logical px from the window's top-left
    float W = umbriel_size.x;
    float H = umbriel_size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec3 paper = umbriel_palette_count > 0 ? umbriel_palette_at(0.25).rgb
                                           : PAPER_FB;
    vec2 ctr = vec2(W * 0.5, H * 0.5);

    // A light 5% wash of the sheet's paper colour over the content, so an app
    // background joins the sheet instead of sitting on it.
    s = over(s, vec4(paper * 0.05, 0.05));

    // The same edge wear and grain as the border, continuing inward from the
    // torn outline: a worn brown band that fades over 3..22 px, mottling and
    // stains, all subtle enough to keep content legible.
    float sd_b = rrect_sd(p - ctr, vec2(W * 0.5 + B, H * 0.5 + B), SR);
    float tear = tear_at(p, W, H);
    float ga = paper_ink(p, W, H, tear, sd_b);
    vec4 outc = over(s, vec4(DEEP * ga, ga));

    // The washi strips continue over the top corners of the window (the same
    // geometry as the border, so the two halves read as one strip).
    outc = tape(outc, p, vec2(24.3, 2.0 - B), vec2(48.6, 9.5), ROT_L, TAPE_Y, aa);
    outc = tape(outc, p, vec2(W - 94.5, 6.0 - B), vec2(37.8, 9.5), ROT_R, TAPE_L, aa);
    return outc;
}
]==],
        ["paper-shader.glsl"] = [==[// Vitreus Paper border: the worn cream sheet of the Paper theme round the
// window, following paper.wgsl and the shell's drawer: a torn, deckled fringe
// outside the sheet (0.4 to 7.8 px, each side with its own temper, calm
// stretches and chewed runs), a pale broken line of fibres along the tear, the
// edge rubbed brown to a depth that wanders inward, soft mottling, fibres and
// stains, a soft brown shadow underneath, and the two washi tape strips of the
// settings drawer holding the top corners. The wear and grain continue inside
// the window edge in overlay.glsl (same noise and tone), so border and window
// read as one sheet. Static, palette-aware. Nothing is painted inside the hole.

const vec3 DEEP = vec3(90.0, 77.0, 61.0) / 255.0;       // #5a4d3d Paper deep
const vec3 PAPER_FB = vec3(239.0, 228.0, 205.0) / 255.0; // #efe4cd paper fallback
const vec3 PALE = vec3(1.0, 0.985, 0.94);               // #fffbef torn fibres
const vec3 TAPE_Y = vec3(233.0, 219.0, 168.0) / 255.0;  // #e9dba8 washi yellow
const vec3 TAPE_L = vec3(217.0, 198.0, 230.0) / 255.0;  // #d9c6e6 washi lavender

const float B = 2.0;           // clean margin outside the hole enclosing its corners
const float SR = 6.0;          // corner rounding (Paper corner_rounding 6)
const float ROT_L = -0.13963;  // -8 deg, left tape (settings drawer)
const float ROT_R = -0.03491;  // -2 deg, right tape

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Signed distance to an axis-aligned rounded rectangle centred on the origin.
float rrect_sd(vec2 p, vec2 half, float r) {
    vec2 q = abs(p) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Cheap deterministic hash in [0,1) and value noise (after paper.wgsl).
float hash(vec2 q0) {
    vec2 q = fract(q0 * vec2(0.1031, 0.1030));
    q += dot(q, q.yx + vec2(33.33));
    return fract((q.x + q.y) * q.x);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// One side's torn outline, 0 to 1, along a with the side's own key
// (paper.wgsl tear_line): calm stretches, then chewed runs with sharp points.
float tear_line(float a, float key) {
    float temper = 0.4 + 0.6 * vnoise(vec2(key * 0.37, 1.3));
    float busy = smoothstep(0.22, 0.7, vnoise(vec2(a * 0.035, key + 11.0)));
    float slow = vnoise(vec2(a * 0.07, key));
    float mid = vnoise(vec2(a * 0.33, key + 3.7));
    float ridged = 1.0 - abs(2.0 * vnoise(vec2(a * 0.19, key + 6.2)) - 1.0);
    float fine = vnoise(vec2(a * 1.9, key + 9.1));
    float raw = slow * 0.34 + mid * 0.26 + ridged * ridged * 0.26 + fine * 0.14;
    return clamp(raw * mix(0.18, 1.25, busy) * temper + 0.04 * fine, 0.0, 1.0);
}

// The tear outline value (0..1) at p, each side keyed by its own noise and
// tied to the sheet, so border and overlay share the same edge.
float tear_at(vec2 p, float W, float H) {
    float dxl = p.x;
    float dxr = W - p.x;
    float dyt = p.y;
    float dyb = H - p.y;
    float near_v = min(dxl, dxr);
    float near_h = min(dyt, dyb);
    float on_v = smoothstep(-8.0, 8.0, near_h - near_v);
    float key_v = mix(31.0, 7.0, step(dxl, dxr)) * 13.7;
    float key_h = mix(53.0, 19.0, step(dyt, dyb)) * 13.7;
    float tear_v = tear_line(p.y, key_v);
    float tear_h = tear_line(p.x, key_h);
    return mix(tear_h, tear_v, on_v);
}

// The brown edge wear and paper grain (paper.wgsl): rubbed darker from the
// torn outline inward to a depth that wanders along the sides, in patches,
// plus long fibres, soft mottling, a faint stain or two. Returns alpha 0..0.6.
float paper_ink(vec2 p, float W, float H, float tear, float sd_b) {
    float dxl = p.x;
    float dxr = W - p.x;
    float dyt = p.y;
    float dyb = H - p.y;
    float near_v = min(dxl, dxr);
    float near_h = min(dyt, dyb);
    float on_v = smoothstep(-8.0, 8.0, near_h - near_v);
    float key_v = mix(31.0, 7.0, step(dxl, dxr)) * 13.7;
    float key_h = mix(53.0, 19.0, step(dyt, dyb)) * 13.7;
    float reach = 0.4 + 7.4 * tear;
    float into = reach - sd_b;
    float cover = clamp(into + 0.5, 0.0, 1.0);
    float wander = mix(vnoise(vec2(p.x * 0.06, key_h + 5.3)),
                       vnoise(vec2(p.y * 0.06, key_v + 5.3)), on_v);
    float depth = 3.0 + 15.0 * wander * wander + 4.0 * tear;
    float blot = 0.55 + 0.9 * vnoise(p * 0.21);
    float wear = pow(clamp(1.0 - into / depth, 0.0, 1.0), 1.6) * blot;
    float fib = vnoise(vec2(p.x * 0.85, p.y * 0.1))
              * vnoise(vec2(p.x * 0.09, p.y * 0.75));
    float crumple = vnoise(p * 0.045) * 0.6
                  + vnoise(p * 0.13 + vec2(3.0, 8.0)) * 0.4;
    float stain = smoothstep(0.66, 0.92, vnoise(p * 0.017 + vec2(7.0, 2.0)));
    return clamp(wear * 0.34 + fib * 0.07 + (crumple - 0.5) * 0.12
                 + stain * 0.08, 0.0, 0.6) * cover;
}

// One washi strip (settings drawer): pastel fill at 86%, a 1 px deep edge at
// 22%, a white highlight line 1.2 px wide 4 px above its centre at 30%.
vec4 tape(vec4 dst, vec2 p, vec2 c, vec2 half, float rot, vec3 col, float aa) {
    vec2 q = p - c;
    float cr = cos(rot);
    float sr = sin(rot);
    q = vec2(cr * q.x + sr * q.y, -sr * q.x + cr * q.y);
    vec2 e = abs(q) - half;
    float sd = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0);
    float inside = 1.0 - smoothstep(-aa, aa, sd);
    float a = inside * 0.86;
    dst = over(dst, vec4(col * a, a));
    float inner1 = 1.0 - smoothstep(-aa, aa, sd + 1.0);
    float edge = clamp(inside - inner1, 0.0, 1.0) * 0.22;
    dst = over(dst, vec4(DEEP * edge, edge));
    float hl = inside * (1.0 - smoothstep(0.6 - aa, 0.6 + aa, abs(q.y + 4.0)))
             * (1.0 - smoothstep(-aa, aa, abs(q.x) - (half.x - 1.5)));
    float ha = hl * 0.30;
    return over(dst, vec4(vec3(1.0) * ha, ha));
}

vec4 border(vec2 uv) {
    float d = umbriel_border_distance(uv);
    if (d < 0.0) {
        return vec4(0.0); // never paint inside the client hole
    }
    vec2 size = umbriel_border_hole.zw * umbriel_size;
    vec2 p = (uv - umbriel_border_hole.xy) * umbriel_size;
    float W = size.x;
    float H = size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec3 bg = umbriel_palette_count > 0 ? umbriel_palette_at(0.25).rgb : PAPER_FB;
    vec2 ctr = vec2(W * 0.5, H * 0.5);
    vec2 half = vec2(W * 0.5 + B, H * 0.5 + B);

    // The sheet's rounded body edge and the torn outline outside it.
    float sd_b = rrect_sd(p - ctr, half, SR);
    float tear = tear_at(p, W, H);
    float reach = 0.4 + 7.4 * tear;
    float into = reach - sd_b;
    float cover = clamp(into + 0.5, 0.0, 1.0);

    // Soft brown shadow first, behind the sheet: the 1.5/3.5 px offset of the
    // shell, soft falloff over 9 px at 42%, only beyond the torn silhouette.
    float sd_sh = rrect_sd(p - ctr - vec2(1.5, 3.5), half, SR);
    float sh = sd_sh > 0.0
             ? pow(max(0.0, 1.0 - sd_sh / 9.0), 2.0) * 0.42
               * smoothstep(0.0, 1.5, sd_b - reach)
             : 0.0;
    vec4 outc = vec4(DEEP * sh, sh);

    // The torn fringe: the paper colour at the focused window's 95% opacity,
    // with a pale broken line of fibres where the tear is (paper.wgsl).
    float pale = (1.0 - smoothstep(0.0, 2.4, into))
               * smoothstep(0.25, 0.7, vnoise(p * 0.9)) * cover;
    vec3 paperCol = mix(bg, PALE, pale * 0.75);
    float fa = cover * 0.95;
    outc = over(outc, vec4(paperCol * fa, fa));

    // The brown edge wear and grain over the fringe, continuing inside the
    // window (overlay.glsl, same formula).
    float ga = paper_ink(p, W, H, tear, sd_b);
    outc = over(outc, vec4(DEEP * ga, ga));

    // The two washi strips of the settings drawer, holding the top corners.
    outc = tape(outc, p, vec2(24.3, 2.0 - B), vec2(48.6, 9.5), ROT_L, TAPE_Y, aa);
    outc = tape(outc, p, vec2(W - 94.5, 6.0 - B), vec2(37.8, 9.5), ROT_R, TAPE_L, aa);
    return outc;
}
]==],
        ["peche.toml"] = [==[name    = "Peche"
from    = "Noctalia"

[palette]
ink = "#ABBCC4"
faint = "#DBE2E6"
mint = "#9DD2C0"
mintlo = "#7ac2aa"
minthi = "#d5ece4"
onmint = "#0e1214"
tint = "#0e1214"
panel = "#192024"
deep    = "#080a0b"
off = "#212B30"
alert = "#A7CCE1"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#0e1214"

[palette.terminal]
foreground = "#ABBCC4"
background = "#0e1214"
cursor = "#ABBCC4"
cursor_text = "#0e1214"
selection_bg = "#212B30"
selection_fg = "#ABBCC4"

[palette.terminal.normal]
black = "#0e1214"
red = "#E8B8A8"
green = "#9DD2C0"
yellow = "#C7E5DB"
blue = "#A7CCE1"
magenta = "#B4E1E4"
cyan = "#FADDD2"
white = "#ABBCC4"
]==],
        ["prism-presets.toml"] = [==[# Vitreus Prism add-on: Umbriel effect presets for the Vitreus themes.
# Written by the Vitreus Prism add-on (addons/vitreus-prism in Vitreus); it is
# rewritten at every add-on start. Shader files sit beside this file, in
# <theme>/shader.glsl (border), <theme>/overlay.glsl (window) and
# uwu/cursor.glsl (cursor).

[effects.preset."vitreus-uwu-border"]
kind = "border"
shader = "uwu/shader.glsl"
padding = 48
overlay = "vitreus-uwu-overlay"
palette = true
animated = true
speed = 1.0

[effects.preset."vitreus-uwu-overlay"]
kind = "window"
shader = "uwu/overlay.glsl"
palette = true

[effects.preset."vitreus-uwu-cursor"]
kind = "cursor"
shader = "uwu/cursor.glsl"
radius = 36
palette = true

[effects.preset."vitreus-proxy-border"]
kind = "border"
shader = "proxy/shader.glsl"
padding = 24
overlay = "vitreus-proxy-overlay"
palette = true
animated = false

[effects.preset."vitreus-proxy-overlay"]
kind = "window"
shader = "proxy/overlay.glsl"
palette = true

[effects.preset."vitreus-retro-border"]
kind = "border"
shader = "retro/shader.glsl"
padding = 32
overlay = "vitreus-retro-overlay"
palette = true
animated = false

[effects.preset."vitreus-retro-overlay"]
kind = "window"
shader = "retro/overlay.glsl"
palette = true

[effects.preset."vitreus-cyber-border"]
kind = "border"
shader = "cyber/shader.glsl"
padding = 32
overlay = "vitreus-cyber-overlay"
palette = true
animated = true

[effects.preset."vitreus-cyber-overlay"]
kind = "window"
shader = "cyber/overlay.glsl"
palette = true

[effects.preset."vitreus-paper-border"]
kind = "border"
shader = "paper/shader.glsl"
padding = 28
overlay = "vitreus-paper-overlay"
palette = true
animated = false

[effects.preset."vitreus-paper-overlay"]
kind = "window"
shader = "paper/overlay.glsl"
palette = true
]==],
        ["proxy-overlay.glsl"] = [==[// Vitreus Proxy window overlay: the shell's hazard-stripe rail inside the
// window bottom (bar_glass.plm: a #0b0d10 band with slanted #ffd21f stripes on
// a 16 px period and dot columns at both ends). Painted over the window pixels;
// everything else passes the sampled frame through untouched. Static.
// GLSL ES 1.00.

const vec3 YELLOW = vec3(1.0, 0.824, 0.122);  // #ffd21f hazard stripes and dots
const vec3 BLACK = vec3(0.043, 0.051, 0.063); // #0b0d10 band and dark dots

const float BAND_H = 10.0;  // rail height
const float GAP = 3.0;      // gap between rail and window bottom
const float PERIOD = 16.0;  // stripe period
const float STRIPE_W = 8.0; // stripe width at the top
const float SLANT = 5.0;    // leftward lean over the band height

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Proxy colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

vec4 window(vec2 uv) {
    vec4 s = umbriel_sample(uv); // premultiplied window pixels underneath
    vec2 p = uv * umbriel_size;  // logical px from the window's top-left
    float W = umbriel_size.x;
    float H = umbriel_size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    float inset = min(54.0, W * 0.15);
    float y0 = H - GAP - BAND_H;

    // Band rectangle, inset from the sides like the shell's rail.
    float bx = p.x - inset;
    float by = p.y - y0;
    float rect = smoothstep(-aa, aa, bx) * (1.0 - smoothstep(-aa, aa, bx - (W - 2.0 * inset)))
               * smoothstep(-aa, aa, by) * (1.0 - smoothstep(-aa, aa, by - BAND_H));

    vec4 outc = s;
    outc = over(outc, vec4(theme_color(BLACK, 0.25) * rect, rect));

    // Slanted yellow stripes: the pattern shears left going down the band.
    float f = mod(bx - SLANT * (1.0 - by / BAND_H), PERIOD);
    float stripe = rect * smoothstep(-aa, aa, f)
                 * (1.0 - smoothstep(STRIPE_W - aa, STRIPE_W + aa, f));
    outc = over(outc, vec4(theme_color(YELLOW, 0.0) * stripe, stripe));

    // Dot columns at both ends: 7 columns x 4 rows, radius and colour stepping
    // per column, staggered by column parity, kept inside the inset ends.
    for (int cc = 0; cc < 7; cc++) {
        float x = 8.0 + float(cc) * (inset - 16.0) / 6.0;
        float r = 0.5 + float(cc) * 0.28;
        vec3 col = mod(float(cc), 2.0) == 0.0 ? theme_color(YELLOW, 0.0)
                                              : theme_color(BLACK, 0.25);
        for (int cw = 0; cw < 4; cw++) {
            float y = H - 14.5 + float(cw) * 3.2 + mod(float(cc), 2.0) * 1.6;
            float cov = 1.0 - smoothstep(-aa, aa,
                min(length(p - vec2(x, y)), length(p - vec2(W - x, y))) - r);
            outc = over(outc, vec4(col * cov, cov));
        }
    }
    return outc;
}
]==],
        ["proxy-shader.glsl"] = [==[// Vitreus Proxy border: the Proxy body's look as an outer slab frame around the
// window - a slanted near-black plate with a thin pale outline and a hard offset
// edge in the second accent, like the shell's drawers (bar_glass.plm body rule:
// border 1.4u pale, shadow 2.5u/3u at 85% in deep). The frame leans like the
// shell's plates: top edge shifted right, bottom edge left, by sk over the height.
// Everything is drawn outside the client hole only. Static, no animation.

// Frame fill: the palette's window-background slot (0.25), so the slab reads as
// part of the screen under any palette; with no palette the Proxy background
// #10161d is the fallback.
const vec3 PALE = vec3(0.572, 0.601, 0.622);   // mix(#e8f1f5, #10161d, 0.4): outline
                                               // fallback when no palette is active
const vec3 DEEP = vec3(0.165, 0.549, 1.0);     // #2a8cff hard offset edge

const float MT = 1.75;  // slab margin above the hole
const float MB = 1.75;  // slab margin below the hole
const float SR = 4.0;   // outer rounded corner radius
const float EDGE = 1.75; // hard edge offset, right and down

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Proxy colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Signed distance to the slanted rounded slab around the hole. p is in logical
// px from the hole's top-left; the y-dependent shift un-skews the parallelogram
// so a plain rounded-rect SDF does the work.
float slab_sd(vec2 p, vec2 size, float sk) {
    float mh = sk * 0.5 + 1.75; // keeps all four hole corners inside the frame
    float tot = size.y + MT + MB;
    float shift = sk * (0.5 - (p.y + MT) / tot);
    vec2 c = vec2(p.x - shift - size.x * 0.5, p.y - size.y * 0.5);
    vec2 half = vec2(size.x * 0.5 + mh, tot * 0.5);
    float r = min(SR, min(half.x, half.y));
    vec2 q = abs(c) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

vec4 border(vec2 uv) {
    float d = umbriel_border_distance(uv);
    if (d < 0.0) {
        return vec4(0.0); // never paint inside the client hole
    }
    vec2 size = umbriel_border_hole.zw * umbriel_size;
    vec2 p = (uv - umbriel_border_hole.xy) * umbriel_size;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    float sk = clamp(size.y * 0.03, 4.0, 10.0);
    float sd = slab_sd(p, size, sk);
    vec3 bg = umbriel_palette_count > 0 ? umbriel_palette_at(0.25).rgb
                                        : vec3(16.0, 22.0, 29.0) / 255.0;

    // Hard offset edge in the first accent at 85%, behind the plate.
    float sh = (1.0 - smoothstep(-aa, aa, slab_sd(p - vec2(EDGE, EDGE), size, sk))) * 0.85;
    vec4 outc = vec4(theme_color(DEEP, 0.0) * sh, sh);

    // Background fill across the slab, outside the hole.
    float plate = 1.0 - smoothstep(-aa, aa, sd);
    outc = over(outc, vec4(bg * plate, plate));

    // Outline after the fill: a ~3 px stroke centred on the outer slab edge
    // (1.5 px outside it, 1.5 px over the fill). Raw palette accent_primary
    // (slot 0.0), no tinting; PALE is the no-palette fallback.
    float band = (1.0 - smoothstep(-aa, aa, sd - 1.5))
               - (1.0 - smoothstep(-aa, aa, sd + 1.5));
    band = clamp(band, 0.0, 1.0);
    vec3 outline_col = umbriel_palette_count > 0 ? umbriel_palette_at(0.0).rgb : PALE;
    outc = over(outc, vec4(outline_col * band, band));
    return outc;
}
]==],
        ["retro-overlay.glsl"] = [==[// Vitreus Retro window overlay: the cassette's details inside the window's
// bottom corners - eight straight vertical grip slots with a lit right edge at
// the bottom right, and a slotted screw at the bottom left (the Cassette
// drawer details in bar_glass.plm). Painted over the sampled window pixels;
// everything else passes through untouched. Static. GLSL ES 1.00.

const vec3 INK = vec3(0.169, 0.157, 0.200);    // #2b2833 deep/ink
const vec3 SLOT = vec3(0.219, 0.208, 0.248);   // mix(#2b2833, white, 6%) grip fill
const vec3 SCREW = vec3(0.485, 0.478, 0.504);  // mix(#2b2833, white, 38%) screw fill
const vec3 WHITE = vec3(1.0);

const float SLOT_W = 6.0;    // grip slot width
const float SLOT_H = 18.0;   // grip slot height: 18 px up from the bottom edge
const float SLOT_GAP = 10.5; // grip slot spacing
const float SLOT_IN = 17.0;  // inset from the right edge (slots reach y = H)
const float SCREW_R = 3.6;   // screw radius
const float SCREW_IN = 12.0; // screw inset from the left and the bottom edge

// Signed distance to an axis-aligned rounded rectangle centred on the origin.
float rrect_sd(vec2 p, vec2 half, float r) {
    vec2 q = abs(p) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Retro colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

vec4 window(vec2 uv) {
    vec4 s = umbriel_sample(uv); // premultiplied window pixels underneath
    vec2 p = uv * umbriel_size;  // logical px from the window's top-left
    float W = umbriel_size.x;
    float H = umbriel_size.y;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec3 slotCol = theme_color(SLOT, 0.25);
    vec3 inkCol = theme_color(INK, 0.25);
    vec4 outc = s;

    // Eight grip slots at the bottom right, reaching the bottom edge, each
    // with a thin lit right edge.
    float yc = H - SLOT_H * 0.5;
    for (int k = 0; k < 8; k++) {
        float xc = W - SLOT_IN - float(k) * SLOT_GAP;
        float cov = 1.0 - smoothstep(-aa, aa,
            rrect_sd(p - vec2(xc, yc), vec2(SLOT_W * 0.5, SLOT_H * 0.5), 0.0));
        outc = over(outc, vec4(slotCol * cov, cov));
        float lit = 1.0 - smoothstep(-aa, aa,
            rrect_sd(p - vec2(xc + 3.6, yc), vec2(0.6, SLOT_H * 0.5), 0.0));
        lit *= 0.45;
        outc = over(outc, vec4(WHITE * lit, lit));
    }

    // Slotted screw at the bottom left: fill, ink ring, diagonal slot line.
    vec2 c = vec2(SCREW_IN, H - SCREW_IN);
    float sd = length(p - c) - SCREW_R;
    float cov = 1.0 - smoothstep(-aa, aa, sd);
    outc = over(outc, vec4(theme_color(SCREW, 0.25) * cov, cov));
    float ring = (1.0 - smoothstep(-aa, aa, sd - 0.55))
               - (1.0 - smoothstep(-aa, aa, sd + 0.55));
    ring = clamp(ring, 0.0, 1.0);
    outc = over(outc, vec4(inkCol * ring, ring));
    vec2 a = c + vec2(-2.0, 2.0);
    vec2 b = c + vec2(2.0, -2.0);
    vec2 v = b - a;
    float t = clamp(dot(p - a, v) / max(dot(v, v), 0.001), 0.0, 1.0);
    float line = 1.0 - smoothstep(-aa, aa, length(p - a - t * v) - 0.65);
    outc = over(outc, vec4(inkCol * line, line));
    return outc;
}
]==],
        ["retro-shader.glsl"] = [==[// Vitreus Retro border: moulded putty plastic around the window - a lit lip on
// the top-left edge, a thin accent-coloured edge line, a hard offset shadow in
// deep ink and the console's accent tab protruding above the top edge near the
// left (themes/retro.toml + the Cassette body in bar_glass.plm / snap.plm). The
// frame fill takes the palette's window-background slot so it matches the app
// window; everything is drawn outside the client hole only. Static.

const vec3 PUTTY = vec3(0.839, 0.816, 0.741);  // #d6d0bd fill fallback (tint)
const vec3 INK = vec3(0.169, 0.157, 0.200);    // #2b2833 outline, shadow, tab stroke
const vec3 ACCENT = vec3(0.902, 0.227, 0.227); // #e63a3a tab fill fallback (mint)
const vec3 WARN = vec3(0.659, 0.141, 0.169);   // #a8242b tab bottom strip (mintlo)
const vec3 PALE = vec3(1.0, 0.953, 0.863);     // #fff3dc tab top highlight (onmint)
const vec3 WHITE = vec3(1.0);

const float MT = 3.5;       // slab margin: hole edges + 3.5 land the 1 px edge
                            // line on pixel centres for full coverage
const float SR = 3.0;       // outer corner radius (square-ish, retro rounding 3)
const float OUTLINE = 0.5; // accent edge half-width: ~1 px visible with AA
const float SHX = 4.5;      // hard shadow offset, right
const float SHY = 5.5;      // hard shadow offset, down
const float TAB_X = 44.0;   // tab left edge, from the hole's left corner
const float TAB_W = 72.0;   // tab width
const float TAB_TOP = 14.0; // how far the tab protrudes above the top edge
const float TAB_H = 16.0;   // tab height (bottom overhangs the hole by 2 px)
const float TAB_R = 4.0;    // tab corner radius

// Grip slots wrapping the bottom edge: the overlay draws them inside the
// window, this shader continues the same columns across the border line.
const vec3 SLOT = vec3(0.219, 0.208, 0.248);  // mix(#2b2833, white, 6%) grip fill
const float SLOT_W = 6.0;    // grip slot width
const float SLOT_GAP = 10.5; // grip slot spacing
const float SLOT_IN = 17.0;  // inset from the right edge
const float SLOT_OUT = 4.0;  // how far the slots run past the hole bottom edge

// Signed distance to an axis-aligned rounded rectangle centred on the origin.
float rrect_sd(vec2 p, vec2 half, float r) {
    vec2 q = abs(p) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The slab: the hole grown by MT on every side. p in logical px from the
// hole's top-left.
float slab_sd(vec2 p, vec2 size) {
    return rrect_sd(p - size * 0.5, size * 0.5 + vec2(MT), SR);
}

// The accent tab: x in [TAB_X, TAB_X + TAB_W], y in [-TAB_TOP, TAB_H - TAB_TOP].
float tab_sd(vec2 p) {
    vec2 c = p - vec2(TAB_X + TAB_W * 0.5, TAB_H * 0.5 - TAB_TOP);
    return rrect_sd(c, vec2(TAB_W * 0.5, TAB_H * 0.5), TAB_R);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded Retro colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

vec4 border(vec2 uv) {
    float d = umbriel_border_distance(uv);
    if (d < 0.0) {
        return vec4(0.0); // never paint inside the client hole
    }
    vec2 size = umbriel_border_hole.zw * umbriel_size;
    vec2 p = (uv - umbriel_border_hole.xy) * umbriel_size;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    float sd = slab_sd(p, size);

    // Hard offset shadow in deep ink behind the slab.
    float sh = (1.0 - smoothstep(-aa, aa, slab_sd(p - vec2(SHX, SHY), size))) * 0.55;
    vec4 outc = vec4(INK * sh, sh);

    // Putty fill from the palette's window-background slot, with the lit lip
    // (40% white) along the inner top and left edges, curving around the corner.
    vec3 fill = umbriel_palette_count > 0 ? umbriel_palette_at(0.25).rgb : PUTTY;
    float sideTL = clamp(step(p.y, 0.0) * step(p.x, size.x)
                       + step(p.x, 0.0) * step(p.y, size.y), 0.0, 1.0);
    float lip = sideTL
              * smoothstep(-MT - aa, -MT + aa, sd)
              * (1.0 - smoothstep(-MT + 0.9 - aa, -MT + 0.9 + aa, sd));
    vec3 col = mix(fill, WHITE, 0.40 * lip);
    float plate = 1.0 - smoothstep(-aa, aa, sd);
    outc = over(outc, vec4(col * plate, plate));

    // Thin accent edge (~1 px) after the fill, in the raw palette accent like
    // the Proxy outline; the ink stays on the shadow, tab and details. A
    // sharper AA (half a pixel) keeps the centre pixel at full coverage, so the
    // edge matches the palette slot exactly instead of blending with the fill.
    vec3 edge = umbriel_palette_count > 0 ? umbriel_palette_at(0.0).rgb : ACCENT;
    float eaa = aa * 0.5;
    float band = smoothstep(-eaa, eaa, sd + OUTLINE)
               - smoothstep(-eaa, eaa, sd - OUTLINE);
    band = clamp(band, 0.0, 1.0);
    outc = over(outc, vec4(edge * band, band));

    // The grip slots continue across the bottom border line and wrap the base,
    // cutting over the outline and shadow like the shell's vents.
    vec3 slotCol = theme_color(SLOT, 0.25);
    float syc = size.y + SLOT_OUT * 0.5;
    for (int k = 0; k < 8; k++) {
        float sxc = size.x - SLOT_IN - float(k) * SLOT_GAP;
        float scov = 1.0 - smoothstep(-aa, aa,
            rrect_sd(p - vec2(sxc, syc), vec2(SLOT_W * 0.5, SLOT_OUT * 0.5), 0.0));
        outc = over(outc, vec4(slotCol * scov, scov));
        float slit = 1.0 - smoothstep(-aa, aa,
            rrect_sd(p - vec2(sxc + 3.6, syc), vec2(0.6, SLOT_OUT * 0.5), 0.0));
        slit *= 0.45;
        outc = over(outc, vec4(WHITE * slit, slit));
    }

    // Accent tab: fill, warning bottom strip, pale top highlight, ink outline.
    float td = tab_sd(p);
    float tcover = 1.0 - smoothstep(-aa, aa, td);
    if (tcover > 0.0) {
        vec3 acc = umbriel_palette_count > 0 ? umbriel_palette_at(0.0).rgb : ACCENT;
        vec3 wrn = umbriel_palette_count > 0 ? umbriel_palette_at(0.5).rgb : WARN;
        vec3 tcol = acc;
        // Warning strip across the bottom of the taller tab, pale highlight
        // line near its top.
        float strip = (TAB_H - TAB_TOP) - 3.5;
        tcol = mix(tcol, wrn, smoothstep(strip - aa, strip + aa, p.y));
        float hi = smoothstep(-TAB_TOP + 3.8 - aa, -TAB_TOP + 3.8 + aa, p.y)
                 * (1.0 - smoothstep(-TAB_TOP + 5.4 - aa, -TAB_TOP + 5.4 + aa, p.y));
        tcol = mix(tcol, PALE, hi);
        float tband = (1.0 - smoothstep(-aa, aa, td - 0.6))
                    - (1.0 - smoothstep(-aa, aa, td + 0.6));
        tband = clamp(tband, 0.0, 1.0);
        vec4 tab = vec4(tcol * tcover, tcover);
        tab = over(tab, vec4(INK * tband, tband));
        outc = over(outc, tab);
    }
    return outc;
}
]==],
        ["uwu-cursor.glsl"] = [==[// Vitreus UwU cursor: the UwU theme's pink blob trail as an Umbriel cursor
// effect. The shell's cursortrail scene relies on a global cursor position,
// which is unavailable on Umbriel, so that scene stops there and the trail is
// drawn here instead: a head blob under the pointer and a tapered ribbon along
// the pointer's recent path (the chain of blobs melts into one goo ribbon),
// shrinking and lightening with age. Coverage is a smooth union cut at the
// same threshold as the shell's goo shader (blur, then cut) at the shell's
// 55% opacity. At rest the ribbon fades and one round blob stays under the
// pointer. Palette-aware (accent slot 0.0, #ff3d9a fallback, lighter #ff7cc0
// tail). GLSL ES 1.00.

const vec3 MINT_FB = vec3(1.0, 0.239, 0.604);    // #ff3d9a UwU mint (head)
const vec3 MINTHI_FB = vec3(1.0, 0.486, 0.753);  // #ff7cc0 UwU minthi (tail)
const float HEAD_R = 16.0;     // head blob radius (logical px, shell 16.0)
const float TAIL_R = 6.4;      // tail blob radius (logical px, shell 6.4)
const float CHAIN_T = 0.30;    // age (s) where the chain reaches the tail size
const float TRAIL_LIFE = 0.95; // oldest trail sample kept (s)
const float GOO = 4.5;         // goo transition half-width (px, shell blur ~9)
const float OPACITY = 0.55;    // the shell group's opacity

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded UwU colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Soft coverage union (1 - product(1 - c)) and coverage-weighted colour, so
// overlapping pieces melt like the shell's blurred goo without counting twice.
void add_coverage(float d, vec3 colour, inout float clear, inout float wsum, inout vec3 colsum) {
    float c = 1.0 - smoothstep(-GOO, GOO, d);
    clear *= 1.0 - c;
    wsum += c;
    colsum += colour * c;
}

vec4 cursor(vec2 uv) {
    vec4 bg = umbriel_sample(uv);
    vec2 here = uv * umbriel_size;
    vec2 ptr = umbriel_pointer * umbriel_size;
    vec3 headCol = theme_color(MINT_FB, 0.0);
    vec3 tailCol = theme_color(MINTHI_FB, 0.0);

    float clear = 1.0;
    float wsum = 0.0;
    vec3 colsum = vec3(0.0);

    // Head blob, always at the pointer: the round blob that remains at rest.
    add_coverage(length(here - ptr) - HEAD_R, headCol, clear, wsum, colsum);

    // Chain: consecutive path samples joined by tapered capsules; older
    // samples shrink and lighten, and fade out once past the chain life.
    vec2 prevPos = ptr;
    float prevR = HEAD_R;
    vec3 prevCol = headCol;
    bool havePrev = false;
    for (int k = 0; k < 64; ++k) {
        if (k < umbriel_pointer_count) {
            vec4 s = umbriel_pointer_path[k];
            float age = max(s.z, 0.0);
            if (age < TRAIL_LIFE) {
                float t = clamp(age / CHAIN_T, 0.0, 1.0);
                float fade = 1.0 - smoothstep(CHAIN_T * 1.5, TRAIL_LIFE, age);
                float r = mix(HEAD_R, TAIL_R, t) * fade;
                if (r > 0.4) {
                    vec2 pos = s.xy * umbriel_size;
                    vec3 col = mix(headCol, tailCol, t);
                    if (havePrev) {
                        vec2 ba = pos - prevPos;
                        vec2 pa = here - prevPos;
                        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
                        float d = length(pa - ba * h) - mix(prevR, r, h);
                        add_coverage(d, mix(prevCol, col, h), clear, wsum, colsum);
                    }
                    prevPos = pos;
                    prevR = r;
                    prevCol = col;
                    havePrev = true;
                }
            }
        }
    }
    if (havePrev) {
        // Close the newest sample to the pointer, where the head blob sits.
        vec2 ba = ptr - prevPos;
        vec2 pa = here - prevPos;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
        float d = length(pa - ba * h) - mix(prevR, HEAD_R, h);
        add_coverage(d, mix(prevCol, headCol, h), clear, wsum, colsum);
    }

    float a = smoothstep(0.30, 0.44, 1.0 - clear) * OPACITY;
    vec3 col = colsum / max(wsum, 0.0001);
    return vec4(mix(bg.rgb, col, a), bg.a);
}
]==],
        ["uwu-overlay.glsl"] = [==[// Vitreus UwU window overlay: two hearts bobbing in the bottom-left corner and
// a trail of three paw prints in the bottom-right corner, painted over the
// window content with grape outlines, as in Vitreus/pages/bar_glass.plm.
// Everything else passes the sampled window pixels through untouched.
// Static, no animation. GLSL ES 1.00.

const vec3 GRAPE = vec3(0.153, 0.102, 0.369);  // #271a5e
const vec3 PINK = vec3(1.0, 0.561, 0.784);     // #ff8fc8 paw fill
const vec3 ROSE = vec3(1.0, 0.431, 0.706);     // #ff6eb4 first heart
const vec3 LILAC = vec3(0.714, 0.612, 1.0);    // #b69cff second heart
const vec3 WHITE = vec3(1.0);

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded UwU colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Exact signed distance to a triangle, negative inside (after iq).
float tri_sd(vec2 p, vec2 a, vec2 b, vec2 c) {
    vec2 e0 = b - a, e1 = c - b, e2 = a - c;
    vec2 v0 = p - a, v1 = p - b, v2 = p - c;
    vec2 q0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    vec2 q1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    vec2 q2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    vec2 d = min(min(vec2(dot(q0, q0), s * (v0.x * e0.y - v0.y * e0.x)),
                     vec2(dot(q1, q1), s * (v1.x * e1.y - v1.y * e1.x))),
                 vec2(dot(q2, q2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

// Heart: two lobes plus a downward triangle, unioned (after bar_glass). x
// returns the exact union distance, y the same shape dilated by 1.5 px for the
// grape rim; the union of min-ed SDFs goes shallow where the parts overlap, so
// the rim is layered as its own shape instead of thresholded from this one.
vec2 heart_sd(vec2 q, float r) {
    float dl = length(q - vec2(-0.52 * r, -0.3 * r)) - 0.62 * r;
    float dr = length(q - vec2(0.52 * r, -0.3 * r)) - 0.62 * r;
    float dt = tri_sd(q, vec2(-1.12 * r, -0.1 * r), vec2(0.0, 1.2 * r),
                      vec2(1.12 * r, -0.1 * r));
    return vec2(min(min(dl, dr), dt),
                min(min(dl + 1.5, dr + 1.5), dt - 1.5));
}

// Paw print: main pad plus four toes, unioned (after bar_glass).
float paw_sd(vec2 q) {
    float d = length(q - vec2(0.0, 2.4)) - 6.0;
    d = min(d, length(q - vec2(-6.4, -3.2)) - 3.4);
    d = min(d, length(q - vec2(-2.4, -7.6)) - 3.4);
    d = min(d, length(q - vec2(2.4, -7.6)) - 3.4);
    d = min(d, length(q - vec2(6.4, -3.2)) - 3.4);
    return d;
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

vec4 window(vec2 uv) {
    vec4 s = umbriel_sample(uv); // premultiplied window pixels underneath
    vec2 p = uv * umbriel_size;  // logical px from the window's top-left
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec4 outc = s;

    // Two hearts in the bottom-left corner: grape rim, coloured fill, white
    // glint; pulsing and bobbing out of phase, like the Vitreus shell.
    for (int hh = 0; hh < 2; hh++) {
        float phase = umbriel_time * 3.6 + float(hh) * 1.7;
        float r = (hh == 0 ? 5.5 : 4.5) * (1.0 + 0.13 * sin(phase));
        vec2 h = vec2(22.0 + float(hh) * 22.0,
                      umbriel_size.y - 11.0 + 1.5 * sin(phase));
        vec2 hs = heart_sd(p - h, r);
        float rim = 1.0 - smoothstep(-aa, aa, hs.y);
        float fill = 1.0 - smoothstep(-aa, aa, hs.x);
        float glint = 1.0 - smoothstep(-aa, aa,
            length((p - h) - vec2(-0.7 * r, -0.5 * r)) - 0.2 * r);
        vec4 src = vec4(GRAPE * rim, rim);
        src = over(src, vec4(mix(theme_color(hh == 0 ? ROSE : LILAC, 0.0),
                                 WHITE, glint * 0.8) * fill, fill));
        outc = over(outc, src);
    }

    // Three paw prints in the bottom-right corner, alternating y offset.
    for (int pw = 0; pw < 3; pw++) {
        vec2 c = vec2(umbriel_size.x - 26.0 - float(pw) * 28.0,
                      umbriel_size.y - 12.0 + (mod(float(pw), 2.0) == 0.0 ? 0.0 : -3.0));
        float ps = paw_sd(p - c);
        float cover = 1.0 - smoothstep(-aa, aa, ps);
        float fill = 1.0 - smoothstep(-aa, aa, ps + 1.3);
        outc = over(outc, vec4(mix(GRAPE, theme_color(PINK, 0.0),
                                   fill) * cover, cover));
    }
    return outc;
}
]==],
        ["uwu-shader.glsl"] = [==[// Vitreus UwU border: cat ears on the top corners, a grape ring around the
// outside of the perimeter, three twinkling stars along the top edge, whiskers
// fanning out of the bottom corners, and a hard pink offset shadow that
// diffuses at its outer edge. Geometry follows Vitreus/pages/bar_glass.plm's
// UwU stickers, in logical pixels measured from the client hole; the hole
// itself is never painted. Static, no animation.

const vec3 GRAPE = vec3(0.153, 0.102, 0.369);   // #271a5e
const vec3 PINK = vec3(1.0, 0.561, 0.784);      // #ff8fc8
const vec3 SHADOW = vec3(1.0, 0.239, 0.604);    // #ff3d9a
const vec3 WHITE = vec3(1.0);
const vec3 LILAC_A = vec3(0.914, 0.886, 1.0);   // #e9e2ff at the ear base
const vec3 LILAC_B = vec3(0.831, 0.784, 1.0);   // #d4c8ff at the ear tip

const float EAR_HALF = 23.0;   // half of the 46 px ear base
const float EAR_H = 34.0;      // ear height above the top edge
const float EAR_LEAN = 10.0;   // how far the tip slopes outward
const float EAR_OUTLINE = 3.0; // grape outline width inside the ear edge
const float RING_W = 5.0;      // grape ring width around the perimeter
const float SHADOW_OFF = 4.5;  // pink shadow offset, right and down
const float SHADOW_FADE = 5.0; // soft diffusion at the shadow's outer edge
const float STAR_GAP = 44.0;   // star spacing along the top edge
const float STAR_OUTLINE = 1.0; // grape rim half-width (3 px stroke on Vitreus
                                // eats the thin sparkle arms at these radii)

// Palette-aware colouring (after community/window/liquid-glass): keep the
// original shade and whiteness, tint with the palette; without a palette the
// hardcoded UwU colours come back untouched.
vec3 theme_color(vec3 original, float position) {
    if (umbriel_palette_count <= 0) return original;
    float value = max(original.r, max(original.g, original.b));
    float white = min(original.r, min(original.g, original.b)) / max(value, 0.0001);
    return value * mix(umbriel_palette_at(position).rgb, vec3(1.0), white * 0.75);
}

// Exact signed distance to a triangle, negative inside (after iq).
float tri_sd(vec2 p, vec2 a, vec2 b, vec2 c) {
    vec2 e0 = b - a, e1 = c - b, e2 = a - c;
    vec2 v0 = p - a, v1 = p - b, v2 = p - c;
    vec2 q0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
    vec2 q1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
    vec2 q2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    vec2 d = min(min(vec2(dot(q0, q0), s * (v0.x * e0.y - v0.y * e0.x)),
                     vec2(dot(q1, q1), s * (v1.x * e1.y - v1.y * e1.x))),
                 vec2(dot(q2, q2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

// Distance to a segment, for the whisker capsules.
float seg_sd(vec2 p, vec2 a, vec2 b) {
    vec2 v = b - a;
    float t = clamp(dot(p - a, v) / max(dot(v, v), 0.001), 0.0, 1.0);
    return length(p - a - t * v);
}

// Signed distance to the rounded client rectangle, after the prelude.
float round_sd(vec2 pc, vec2 half, vec4 radius) {
    float r = pc.y < 0.0 ? (pc.x < 0.0 ? radius.x : radius.y)
                         : (pc.x < 0.0 ? radius.w : radius.z);
    r = min(r, min(half.x, half.y));
    vec2 q = abs(pc) - half + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// One cat ear perched on the top edge, base centered at x = cx; dir slopes the
// tip outward (-1 leans left, +1 leans right). Premultiplied RGBA result.
vec4 ear(vec2 p, float cx, float dir, float aa) {
    vec2 a = vec2(cx - EAR_HALF, 4.0); // base dips into the hole for a clean join
    vec2 b = vec2(cx + EAR_HALF, 4.0);
    vec2 c = vec2(cx + dir * EAR_LEAN, -EAR_H);
    float sd = tri_sd(p, a, b, c);
    float cover = 1.0 - smoothstep(-aa, aa, sd);
    if (cover <= 0.0) {
        return vec4(0.0);
    }
    float outline = smoothstep(-EAR_OUTLINE - aa, -EAR_OUTLINE + aa, sd);
    vec2 g = (a + b + c) / 3.0; // inner triangle shrinks toward the centroid
    float inner = tri_sd(p, g + (a - g) * 0.52, g + (b - g) * 0.52, g + (c - g) * 0.52);
    float pink = 1.0 - smoothstep(-aa, aa, inner);
    float body = clamp(1.0 - outline - pink, 0.0, 1.0);
    vec3 lilac = mix(theme_color(LILAC_A, 0.0), theme_color(LILAC_B, 0.0),
                     clamp(-p.y / EAR_H, 0.0, 1.0));
    return vec4(lilac * body + theme_color(PINK, 0.0) * pink
                + GRAPE * outline, cover);
}

// A whisker: 4 px grape line with a 1.8 px white core, from 6 px inside the
// edge to 26 px outside, tips fanning by `fan`.
vec4 whisker(vec2 p, float edge, float dir, float y, float fan, float aa) {
    vec2 a = vec2(edge - dir * 6.0, y);
    vec2 b = vec2(edge + dir * 26.0, y + fan);
    float d = seg_sd(p, a, b);
    float cov = 1.0 - smoothstep(2.0 - aa, 2.0 + aa, d);
    float core = 1.0 - smoothstep(0.9 - aa, 0.9 + aa, d);
    return vec4(mix(GRAPE, WHITE, core) * cov, cov);
}

// A four-point twinkling star: tips at r, diagonal corners at 0.3 r, 3 px grape
// stroke over the fill. Exact distance to the two quadrant edges plus a folded
// inside test, so the fill metric stays honest in the middle of the star.
float star_sd(vec2 q, float r) {
    float k = 0.3 * r;
    float d = min(seg_sd(q, vec2(0.0, r), vec2(k, k)),
                  seg_sd(q, vec2(k, k), vec2(r, 0.0)));
    bool inside = q.y < k ? q.x < r - q.y * 7.0 / 3.0
                          : (q.y < r ? q.x < (r - q.y) * 3.0 / 7.0 : false);
    return inside ? -d : d;
}

vec4 star(vec2 p, vec2 c, float r, vec3 col, float aa) {
    float sd = star_sd(abs(p - c), r);
    float outer = 1.0 - smoothstep(-aa, aa, sd - STAR_OUTLINE);
    float fill = 1.0 - smoothstep(-aa, aa, sd + STAR_OUTLINE);
    return vec4(mix(GRAPE, col, fill) * outer, outer);
}

// Source-over for premultiplied RGBA: src over dst.
vec4 over(vec4 dst, vec4 src) {
    return src + dst * (1.0 - src.a);
}

vec4 border(vec2 uv) {
    float d = umbriel_border_distance(uv);
    if (d < 0.0) {
        return vec4(0.0); // never paint inside the client hole
    }
    vec2 size = umbriel_border_hole.zw * umbriel_size;
    vec2 p = (uv - umbriel_border_hole.xy) * umbriel_size;
    float aa = 1.0 / max(umbriel_scale, 0.01);
    vec2 half = size * 0.5;

    // Hard pink shadow: the rounded silhouette offset right/down, solid at the
    // window and diffusing over SHADOW_FADE px at its outer edge, on the
    // bottom and right sides only, behind everything else.
    float d_off = round_sd(p - half - vec2(SHADOW_OFF), half, umbriel_border_radius);
    float side = clamp(step(size.y, p.y) * step(0.0, p.x)
                     + step(size.x, p.x) * step(0.0, p.y), 0.0, 1.0);
    float shA = side * (1.0 - smoothstep(0.0, SHADOW_FADE, d_off));
    vec4 outc = vec4(theme_color(SHADOW, 0.0) * shA, shA);

    // Grape ring hugging the outside of the perimeter; the distance field
    // already follows umbriel_border_radius, so the corners come out rounded.
    float ring = 1.0 - smoothstep(RING_W - aa, RING_W + aa, d);
    outc = over(outc, vec4(GRAPE * ring, ring));

    // Whiskers fanning out of the bottom corners, then the stars along the
    // top: stickers sit on top of the ring.
    for (int i = 0; i < 3; i++) {
        float fi = float(i) - 1.0;
        outc = over(outc, whisker(p, 0.0, -1.0, size.y - 20.0 + fi * 7.0, fi * 6.0, aa));
        outc = over(outc, whisker(p, size.x, 1.0, size.y - 20.0 + fi * 7.0, fi * 6.0, aa));
    }
    for (int s = 0; s < 3; s++) {
        float fs = float(s) - 1.0;
        // Twinkle out of phase around each star's own centre; ~2 s period.
        float r = (s == 1 ? 7.0 : 5.0)
            * (1.0 + 0.22 * sin(umbriel_time * 3.0 + float(s) * 2.1));
        vec3 col = s == 0 ? theme_color(vec3(1.0, 0.886, 0.478), 0.5)    // #ffe27a
                 : (s == 1 ? theme_color(WHITE, 0.0)
                           : theme_color(vec3(0.498, 0.827, 1.0), 0.75)); // #7fd3ff
        outc = over(outc, star(p, vec2(size.x * 0.5 + fs * STAR_GAP, -9.0), r, col, aa));
    }

    // Ears last, so they sit on top of the ring instead of being cut by it.
    float cx = min(40.0, max(25.0, size.x * 0.5 - 24.0));
    outc = over(outc, ear(p, cx, -1.0, aa));
    outc = over(outc, ear(p, size.x - cx, 1.0, aa));
    return outc;
}
]==],
        ["vesper.toml"] = [==[name    = "Vesper"
from    = "Noctalia"

[palette]
ink = "#FFFFFF"
faint = "#A0A0A0"
mint = "#FFC799"
mintlo = "#ffab66"
minthi = "#fff4eb"
onmint = "#000000"
tint = "#0C0C0C"
panel = "#1C1C1C"
deep    = "#070707"
off = "#505050"
alert = "#FF8080"

# What the scheme brings besides, as it comes; it reaches the apps.
on_hover = "#000000"

[palette.terminal]
foreground = "#FFFFFF"
background = "#0C0C0C"
cursor = "#FFFFFF"
cursor_text = "#000000"
selection_bg = "#FFC799"
selection_fg = "#000000"

[palette.terminal.normal]
black = "#0C0C0C"
red = "#FF8080"
green = "#99FFE4"
yellow = "#FFC799"
blue = "#80B3FF"
magenta = "#FBADFF"
cyan = "#99FFE4"
white = "#A0A0A0"
]==],
    },
}
