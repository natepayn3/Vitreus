-- Run with: lua5.4 tests/test_engine.lua
local E = dofile("engine.luau")

local failures = 0
local function eq(what, got, want)
    if got ~= want then
        failures = failures + 1
        print(string.format("FAIL %s\n  got  %q\n  want %q", what, tostring(got), tostring(want)))
    end
end

local fixture = {
    ink = "#fef6f1", faint = "#f5f9fa", mint = "#fff2ea", mintlo = "#ffd2b7",
    minthi = "#fff6f0", onmint = "#10161a", tint = "#204d5c", panel = "#296377",
    deep = "#122a33", off = "#51727d", alert = "#ebc3b7", wink = "#fef6f1",
}

-- colour maths
eq("hex shorthand", E.rgb_to_hex(E.hex_to_rgb("#fff")), "#ffffff")
eq("mix", E.mix("#000000", "#ffffff", 0.25), "#404040")
eq("desaturate", E.desaturate("#122a33", 0.12, 0.10), "#161b1d")
eq("rgb_csv", E.format_color("#122a33", "rgb"), "18,42,51")
eq("rgba", E.format_color("#122a33", "rgba"), "18,42,51,255")

-- palette expansion
local p = E.Palette.new(fixture, "dark")
-- The window is the palette's own paper, so an app's page is the page the shell
-- paints: the same `tint`, not a darker colour invented from it.
eq("background is the palette's tint", p:token("background"), "#204d5c")
eq("surface is the palette's panel", p:token("surface"), "#296377")
eq("on_surface is the palette's ink", p:token("on_surface"), "#fef6f1")
eq("dark text contrast", E.contrast(p:token("on_surface"), p:token("background")) >= 4.5, true)
eq("surface stands out", E.contrast(p:token("background"), p:token("surface_container")) >= 1.15, true)
eq("primary", p:token("primary"), "#fff2ea")
eq("secondary", p:token("secondary"), "#fff2ea")
eq("tertiary", p:token("tertiary"), "#ffd2b7")
eq("error", p:token("error"), "#ebc3b7")
eq("terminal background is the window", p:token("terminal_background"), p:token("background"))
eq("terminal bright is brighter", E.luminance(p:token("terminal_bright_red")) > E.luminance(p:token("terminal_normal_red")), true)

-- light themes: a bright tint means the shell is light, so the apps are too
local paper = {
    ink = "#3b3631", faint = "#857b6c", mint = "#6a90c9", mintlo = "#4f76b0",
    minthi = "#a9c1e6", onmint = "#fffaf0", tint = "#efe4cd", panel = "#f6eedd",
    deep = "#5a4d3d", off = "#d9cbae", alert = "#d9594f",
}
eq("detect dark", E.detect_mode(fixture), "dark")
eq("detect light", E.detect_mode(paper), "light")
local light = E.Palette.new(paper)
eq("light active", light.active, "light")
eq("light background is light", E.luminance(light:token("background")) > 220, true)
eq("light surface is lighter", E.luminance(light:token("surface")) > E.luminance(light:token("background")), true)
eq("light text contrast", E.contrast(light:token("on_surface"), light:token("background")) >= 4.5, true)
eq("light dim text contrast", E.contrast(light:token("on_surface_variant"), light:token("background")) >= 4.5, true)
eq("light terminal background", E.luminance(light:token("terminal_background")) > 220, true)
-- On a light ground the accent is text too: taken down its own hue until 4.5:1,
-- never tinted grey. Before, it was left at the palette's tone and read at 3.3.
eq("light accent reads", E.contrast(light:token("primary"), light:token("background")) >= 4.5, true)
local function hue_apart(a, b)
    local d = math.abs(a - b) % 360
    return d > 180 and 360 - d or d
end
eq("light accent keeps its hue",
    hue_apart(tonumber(light:token("primary", nil, "hue")), 217) <= 12, true)

-- The papers keep the palette's own pastel: a cream theme gives a cream app, not
-- a white one. Before, `tint` was washed to 8% saturation and 95% lightness.
eq("light background is not white", E.luminance(light:token("background")) < 250, true)
eq("light background keeps the palette's hue",
    math.abs(tonumber(light:token("background", nil, "hue")) - tonumber(light:token("tint", nil, "hue"))) <= 3, true)
eq("light background keeps the palette's colour",
    tonumber(light:token("background", nil, "saturation")) >= 25, true)

-- The surfaces step along the palette's own ladder instead of fading into it:
-- 1.18 was a panel you could not tell from the background.
eq("light panel stands out", E.contrast(light:token("background"), light:token("surface_container")) >= 1.15, true)
eq("light raised panel stands out",
    E.contrast(light:token("background"), light:token("surface_container_highest")) >= 1.35, true)

-- The terminal spreads the palette's single accent round the wheel: it asked for
-- six hues and used to get eight reds.
local function hue_of(name) return tonumber(light:token(name, nil, "hue")) or 0 end
local function apart(a, b)
    local d = math.abs(a - b) % 360
    return d > 180 and 360 - d or d
end
-- Absolute anchors: a terminal's green is green and its blue is blue, whatever
-- hue the theme's accent has (rotating from a blue accent made "green" pink).
eq("terminal green is green", apart(hue_of("terminal_normal_green"), 128) <= 10, true)
eq("terminal blue is blue", apart(hue_of("terminal_normal_blue"), 214) <= 10, true)
eq("terminal green and blue differ",
    apart(hue_of("terminal_normal_green"), hue_of("terminal_normal_blue")) > 60, true)
eq("terminal colours are not all the accent",
    light:token("terminal_normal_green") ~= light:token("terminal_normal_red"), true)
-- The palettes that broke the first cut of the light ladder: a near-white paper,
-- a saturated one, a grey one, and a dark palette forced light.
local nearw = { ink = "#3a3a3a", faint = "#6f6f6f", mint = "#7d9fd0", mintlo = "#5b7fb5",
    minthi = "#a8c0e0", onmint = "#ffffff", tint = "#f7f7f7", panel = "#eeeeee",
    deep = "#2a2a2a", off = "#dcdcdc", alert = "#d05a5a" }
local nw = E.Palette.new(nearw)
eq("near-white paper is not white", nw:token("background") ~= "#ffffff", true)
eq("near-white paper keeps a card", nw:token("surface") ~= nw:token("background"), true)
eq("near-white panel stands out",
    E.contrast(nw:token("background"), nw:token("surface_container")) >= 1.15, true)

local mat = { ink = "#1b1b1f", faint = "#49454f", mint = "#6750a4", mintlo = "#eaddff",
    minthi = "#4f378b", onmint = "#ffffff", tint = "#fef7ff", panel = "#f5eff7",
    deep = "#1b1b1f", off = "#79747e", alert = "#b3261e" }
eq("a near-white saturated paper is not turned neon", E.Palette.new(mat):token("background") ~= "#fcebff", true)
eq("its outline is not neon", tonumber(E.Palette.new(mat):token("outline", nil, "saturation")) <= 45, true)

local dark_raw = {
    ink = "#fef6f1", faint = "#f5f9fa", mint = "#fff2ea", mintlo = "#ffd2b7",
    minthi = "#fff6f0", onmint = "#10161a", tint = "#204d5c", panel = "#296377",
    deep = "#122a33", off = "#51727d", alert = "#ebc3b7" }
local dark_fixture = E.Palette.new(dark_raw, "dark")
eq("chip text reads", E.contrast(dark_fixture:token("on_primary_container"),
    dark_fixture:token("primary_container")) >= 4.5, true)
eq("text on the accent reads", E.contrast(dark_fixture:token("on_primary"), dark_fixture:token("primary")) >= 4.5, true)

-- A palette that names its own terminal colours keeps them.
local term = E.Palette.new({ tint = "#204d5c", deep = "#122a33", ink = "#fef6f1", mint = "#fff2ea",
    panel = "#296377", off = "#51727d",
    terminal = { background = "#ffffff", normal = { red = "#aa0000" } } }, "dark")
eq("authored terminal colour kept", term:token("terminal_normal_red"), "#aa0000")
eq("authored terminal ground kept", term:token("terminal_background"), "#ffffff")

-- Every palette, both modes: the promises hold whatever the colours are.
for _, raw in ipairs({ paper, nearw, mat, dark_raw }) do
    for _, forced in ipairs({ "light", "dark" }) do
        local t = E.Palette.new(raw, forced):tokens(forced)
        local where = "generated " .. forced .. " from " .. (raw.tint or "?")
        eq(where .. ": text reads", E.contrast(t.on_surface, t.background) >= 4.5, true)
        eq(where .. ": dim text reads", E.contrast(t.on_surface_variant, t.background) >= 4.5, true)
        eq(where .. ": accent reads", E.contrast(t.primary, t.background) >= 4.5, true)
        eq(where .. ": text on accent reads", E.contrast(t.on_primary, t.primary) >= 4.5, true)
        eq(where .. ": text on chip reads", E.contrast(t.on_primary_container, t.primary_container) >= 4.5, true)
        eq(where .. ": panel stands out", E.contrast(t.background, t.surface_container) >= 1.15, true)
    end
end

-- Pywalfox is fed a pywal file: dark background and light text in both modes
eq("pywal dark bg on a dark theme", E.luminance(p:token("wal_background")) < 100, true)
eq("pywal light text on a dark theme", E.luminance(p:token("wal_foreground")) > 180, true)
eq("pywal dark bg on a light theme", E.luminance(light:token("wal_background")) < 90, true)
eq("pywal light text on a light theme", E.luminance(light:token("wal_foreground")) > 200, true)

-- Forcing dark on a light palette turns the same colours over: the darkest role
-- is the ground and the lightest the text, accents untouched.
local milk = {
    ink = "#6c7390", faint = "#9aa1b8", mint = "#7f8cff", mintlo = "#6672e6",
    minthi = "#aab3ff", onmint = "#ffffff", tint = "#e0e5ee", panel = "#e6eaf2",
    deep = "#a3acc2", off = "#d3d9e5", alert = "#ee6a86",
}
local milk_dark = E.Palette.new(milk, "dark")
eq("milk forced dark ground", milk_dark:token("background"), "#16171d")
eq("milk forced dark text", milk_dark:token("on_surface"), "#ffffff")
eq("milk forced dark accent kept", milk_dark:token("primary"), "#7f8cff")
eq("milk forced dark contrast", E.contrast(milk_dark:token("on_surface"), milk_dark:token("background")) >= 4.5, true)

-- rendering
eq("render default", E.render("bg={{colors.background.default.hex}}", p), "bg=" .. p:token("background"))
eq("render dark", E.render("x={{colors.primary.dark.hex}}", p), "x=#fff2ea")
eq("render set_alpha", E.render("x={{colors.primary.default.hex | set_alpha: 0.3}}", p), "x=255,242,234,76")
eq("render image", E.render("w={{image}}", p, "dark", "/tmp/w.jpg"), "w=/tmp/w.jpg")
eq("render unknown fails", pcall(E.render, "{{colors.nope.default.hex}}", p), false)

-- paths
local env = { HOME = "/home/u" }
eq("xdg path", E.expand_path("$XDG_CONFIG_HOME/kitty/x", env, "/cfg"), "/home/u/.config/kitty/x")
eq("home path", E.expand_path("~/.config/x", env, "/cfg"), "/home/u/.config/x")
eq("relative path", E.expand_path("out/x", env, "/cfg"), "/cfg/out/x")

-- plan
local plan = E.plan(
    { { id = "demo", input = "t", output = "$XDG_CACHE_HOME/demo/pleamar.conf", marker = "// p" } },
    { t = "v={{colors.primary.default.hex}}" },
    p, { env = env, config_dir = "/cfg" })
eq("plan count", #plan, 1)
eq("plan content", plan[1].content, "v=#fff2ea")
eq("plan output", plan[1].outputs[1], "/home/u/.cache/demo/pleamar.conf")
eq("plan app defaults to id", plan[1].app, "demo")
eq("plan takeover off", plan[1].takeover, false)

-- an app that is off is left out; an app whose target was not found too
local entries = {
    { id = "on", app = "on", input = "t", output = "$HOME/on.conf", marker = "m" },
    { id = "off", app = "off", input = "t", output = "$HOME/off.conf", marker = "m" },
    { id = "gimp", app = "gimp", input = "t", output = "$HOME/GIMP/{{gimp_version}}/gimp.css", marker = "m", detect = "gimp_version", takeover = true },
}
local mixed = E.plan(entries, { t = "{{gimp_version}}" }, p, {
    env = env, config_dir = "/cfg",
    enabled = { on = true, off = false, gimp = true },
    detect = { gimp_version = "3.2" },
})
eq("plan filters off apps", #mixed, 2)
eq("plan detects the version in the path", mixed[2].outputs[1], "/home/u/GIMP/3.2/gimp.css")
eq("plan substitutes detected text", mixed[2].content, "3.2")
eq("plan marks the takeover", mixed[2].takeover, true)
eq("plan skips undetected targets", #E.plan(entries, { t = "" }, p, {
    env = env, config_dir = "/cfg", enabled = { on = true, off = true, gimp = true }, detect = {},
}), 2)

eq("parse_lines", table.concat(E.parse_lines("  a \n\nb\r\n"), "|"), "a|b")

-- The window is the palette's tint; the card is the palette's panel; and every
-- template that paints a window paints it with the window, not with a card.
local T = dofile("templates.luau")
local retro = { ink = "#2b2833", faint = "#6a665a", mint = "#e63a3a", mintlo = "#a8242b",
    minthi = "#ff7b5c", onmint = "#fff3dc", tint = "#d6d0bd", panel = "#bfb9a5",
    deep = "#2b2833", off = "#a39e8e", alert = "#d81b60" }
local cyber = { ink = "#d6f7ff", faint = "#7fb4c9", mint = "#2bd6ff", mintlo = "#1a7f9c",
    minthi = "#ff2bd6", onmint = "#04070d", tint = "#04070d", panel = "#0a1220",
    deep = "#ff2bd6", off = "#26384a", alert = "#ff2bd6" }
local function with_wink(raw)
    local copy = {}
    for k, v in pairs(raw) do copy[k] = v end
    copy.wink = E.luminance(copy.tint) > 0.45 * 255 and "#f7f4fb" or copy.ink
    return copy
end
for _, case in ipairs({ { "retro", retro, "light" }, { "cyber", cyber, "dark" } }) do
    local name, raw, mode = case[1], case[2], case[3]
    local q = E.Palette.new(with_wink(raw), mode)
    eq(name .. ": the window is the tint", q:token("background"), raw.tint)
    eq(name .. ": the card is the panel", q:token("surface"), raw.panel)
    eq(name .. ": body text reads on the window",
        E.contrast(q:token("on_surface"), q:token("background")) >= 4.5, true)
    eq(name .. ": body text reads on the card",
        E.contrast(q:token("on_surface"), q:token("surface")) >= 4.5, true)
    eq(name .. ": dim text reads on the card",
        E.contrast(q:token("on_surface_variant"), q:token("surface")) >= 4.5, true)
    eq(name .. ": the card stands out",
        E.contrast(q:token("background"), q:token("surface_container")) >= 1.15, true)
end
-- A panel that is already a step is kept as written; one that is not is pushed,
-- which is what the README says the cards do.
eq("retro: the card is the panel as written", E.Palette.new(with_wink(retro), "light"):token("surface"), "#bfb9a5")
eq("near-white: a panel 8% away is kept", E.Palette.new(with_wink(nearw), "light"):token("surface"), "#eeeeee")

local rp = E.Palette.new(with_wink(retro), "light")
local function rendered(name) return E.render(T[name], rp, nil) end
eq("gimp paints its window with the tint",
    rendered("gimp/pleamar"):match("@define%-color theme_bg_color%s+#(%x%x%x%x%x%x)"), "d6d0bd")
eq("umbriel paints its windows with the tint",
    rendered("umbriel/pleamar"):match('background = "(#%x%x%x%x%x%x)FF'), "#d6d0bd")
eq("opencode's panel is the palette's panel",
    rendered("opencode/pleamar"):match('"backgroundPanel":%s*{%s*"dark":%s*"([%w_]+)"'), "surface")
eq("opencode's element is the palette's panel",
    rendered("opencode/pleamar"):match('"backgroundElement":%s*{%s*"dark":%s*"([%w_]+)"'), "surface")
eq("neovim's page is the tint",
    rendered("neovim/pleamar"):match("base00 = '#(%x%x%x%x%x%x)'"), "d6d0bd")
eq("btop's page is the tint",
    rendered("btop/pleamar"):match('theme%[main_bg%]="#(%x%x%x%x%x%x)"'), "d6d0bd")
eq("kitty's page is the tint",
    rendered("kitty/pleamar"):match("background #(%x%x%x%x%x%x)"), "d6d0bd")

eq("ghostty's page is the tint",
    rendered("ghostty/pleamar"):match("background = #(%x%x%x%x%x%x)"), "d6d0bd")
eq("discord's page is the tint",
    rendered("discord/pleamar"):match("background%-base%-lowest: #(%x%x%x%x%x%x)"), "d6d0bd")
do  -- every line of its block is a colour CSS can read (the engine's own alpha filter writes "r,g,b,a", which is not)
    local bad = nil
    for name, value in rendered("discord/pleamar"):gmatch("%-%-([%w%-]+): ([^\n]*);\n") do
        if not value:match("^#%x%x%x%x%x%x$") and not value:match("^color%-mix%(in srgb, #%x%x%x%x%x%x[ ,].*%)$") then bad = name end
    end
    eq("discord's colours are all CSS colours", bad, nil)
end
eq("nothing is left unfilled in discord's", rendered("discord/pleamar"):find("{{", 1, true), nil)
for _, name in ipairs({ "zed", "obsidian", "limusic" }) do
    eq("nothing is left unfilled in " .. name .. "'s", rendered(name .. "/pleamar"):find("{{", 1, true), nil)
end
eq("zed's page is the tint", rendered("zed/pleamar"):match('"editor.background": "#(%x%x%x%x%x%x)ff"'), "d6d0bd")
eq("zed is told which mode it is", rendered("zed/pleamar"):match('"appearance": "(%a+)"'), "light")
eq("obsidian's page is the tint", rendered("obsidian/pleamar"):match("background%-primary: #(%x%x%x%x%x%x)"), "d6d0bd")
eq("limusic's page is the tint", rendered("limusic/pleamar"):match("%-%-background: #(%x%x%x%x%x%x)"), "d6d0bd")
eq("nothing is left unfilled in ghostty's", rendered("ghostty/pleamar"):find("{{", 1, true), nil)

if failures > 0 then
    print(string.format("%d failure(s)", failures))
    os.exit(1)
end
print("engine.luau: all checks passed")
