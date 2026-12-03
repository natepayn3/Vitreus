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
eq("background", p:token("background"), "#121d21")
eq("surface", p:token("surface"), "#1d282c")
eq("on_surface", p:token("on_surface"), "#f5f9fa")
eq("dark text contrast", E.contrast(p:token("on_surface"), p:token("background")) >= 4.5, true)
eq("primary", p:token("primary"), "#fff2ea")
eq("secondary", p:token("secondary"), "#fff2ea")
eq("tertiary", p:token("tertiary"), "#ffd2b7")
eq("error", p:token("error"), "#ebc3b7")
eq("terminal_background", p:token("terminal_background"), "#121d21")
eq("terminal_bright_red", p:token("terminal_bright_red"), "#eed6ce")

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
eq("light dim text contrast", E.contrast(light:token("on_surface_variant"), light:token("background")) >= 3, true)
eq("light terminal background", E.luminance(light:token("terminal_background")) > 220, true)
eq("light accent kept", light:token("primary"), "#6a90c9")
-- Pywalfox is fed a pywal file: dark background and light text in both modes
eq("pywal dark bg on a dark theme", E.luminance(p:token("wal_background")) < 60, true)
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
eq("render default", E.render("bg={{colors.background.default.hex}}", p), "bg=#121d21")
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

if failures > 0 then
    print(string.format("%d failure(s)", failures))
    os.exit(1)
end
print("engine.luau: all checks passed")
