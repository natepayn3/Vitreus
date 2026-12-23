-- Pleamar theme engine: colours, palette tokens and template rendering.
-- Pure Lua/Luau: no io, no os, no file system. `pleamarthemes.luau` does the I/O.

local M = {}

local function hex_to_rgb(hex)
    local s = tostring(hex):gsub("^#", "")
    if #s == 3 then s = s:gsub(".", function(c) return c .. c end) end
    if #s ~= 6 or s:find("%X") then error("not a hex colour: " .. tostring(hex)) end
    return tonumber(s:sub(1, 2), 16) / 255,
           tonumber(s:sub(3, 4), 16) / 255,
           tonumber(s:sub(5, 6), 16) / 255
end

-- Python-style round (half to even), so both engines agree byte for byte.
local function round(x)
    local f = math.floor(x)
    local diff = x - f
    if diff > 0.5 then return f + 1 end
    if diff < 0.5 then return f end
    return (f % 2 == 0) and f or f + 1
end

local function channel(x)
    x = math.max(0, math.min(1, x))
    return round(x * 255)
end

local function rgb_to_hex(r, g, b)
    return string.format("#%02x%02x%02x", channel(r), channel(g), channel(b))
end

local function mix(first, second, amount)
    local ar, ag, ab = hex_to_rgb(first)
    local br, bg, bb = hex_to_rgb(second)
    local t = math.max(0, math.min(1, amount))
    return rgb_to_hex(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end

local function rgb_to_hsl(r, g, b)
    local max, min = math.max(r, g, b), math.min(r, g, b)
    local l = (max + min) / 2
    if max == min then return 0, 0, l end
    local d = max - min
    local s = l > 0.5 and d / (2 - max - min) or d / (max + min)
    local h
    if max == r then h = (g - b) / d + (g < b and 6 or 0)
    elseif max == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    return h / 6, s, l
end

local function hue(p, q, t)
    if t < 0 then t = t + 1 end
    if t > 1 then t = t - 1 end
    if t < 1 / 6 then return p + (q - p) * 6 * t end
    if t < 1 / 2 then return q end
    if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
    return p
end

local function hsl_to_rgb(h, s, l)
    if s == 0 then return l, l, l end
    local q = l < 0.5 and l * (1 + s) or l + s - l * s
    local p = 2 * l - q
    return hue(p, q, h + 1 / 3), hue(p, q, h), hue(p, q, h - 1 / 3)
end

local function desaturate(value, saturation, max_lightness)
    local r, g, b = hex_to_rgb(value)
    local h = rgb_to_hsl(r, g, b)
    local r2, g2, b2 = hsl_to_rgb(h, saturation or 0.12, max_lightness or 0.10)
    return rgb_to_hex(r2, g2, b2)
end



local function luminance(value)
    local r, g, b = hex_to_rgb(value)
    return 0.2126 * r * 255 + 0.7152 * g * 255 + 0.0722 * b * 255
end

-- WCAG contrast, so a palette that looks fine on the shell (Milkbox's ink is a
-- soft blue-grey) still gives app themes text that can be read.
local function relative_luminance(value)
    local function channel_of(c)
        return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
    end
    local r, g, b = hex_to_rgb(value)
    return 0.2126 * channel_of(r) + 0.7152 * channel_of(g) + 0.0722 * channel_of(b)
end

local function contrast(first, second)
    local a, b = relative_luminance(first), relative_luminance(second)
    if a < b then a, b = b, a end
    return (a + 0.05) / (b + 0.05)
end

-- Mix toward black or white a step at a time until the colour carries on that
-- background. A colour that already does is returned untouched.
local function ensure_contrast(colour, background, target)
    if not colour or not background then return colour end
    local toward = luminance(background) > 128 and "#000000" or "#ffffff"
    local result = colour
    for _ = 1, 9 do
        if contrast(result, background) >= target then return result end
        result = mix(result, toward, 0.12)
    end
    return result
end

-- Move a colour up or down in lightness keeping its hue and saturation: a cream
-- stays cream when it is lifted and a slate stays slate when it is taken down.
-- `amount` is absolute in HSL lightness, and `ceiling` keeps a near-white paper
-- from reaching pure white, where `surface` would stop differing from it.
local function lift(value, amount, ceiling)
    local h, s, l = rgb_to_hsl(hex_to_rgb(value))
    return rgb_to_hex(hsl_to_rgb(h, s, math.max(0, math.min(ceiling or 1, l + amount))))
end

-- A step below a colour, with some of its colour taken out: a near-white theme's
-- tint carries a lot of saturation, and lifting it at full strength turned a
-- #fef7ff paper's outline neon magenta.
local function mute(value, amount)
    local h, s, l = rgb_to_hsl(hex_to_rgb(value))
    return rgb_to_hex(hsl_to_rgb(h, s * 0.65, math.max(0, math.min(1, l - amount))))
end

-- Take a colour down until it is `target` times away from `reference`. The
-- palette's own panel is not always a panel (a near-white theme's is #eeeeee,
-- 1.06 from the paper), so the ladder is pushed until it can be seen.
local function at_least(colour, reference, target)
    local result = colour
    for _ = 1, 24 do
        if contrast(result, reference) >= target then return result end
        result = mute(result, 0.025)
    end
    return result
end

-- Take a colour down its own lightness until it reads on `background`. Unlike
-- `ensure_contrast` it never mixes with black or white, so an accent keeps its
-- hue: a red stays red instead of turning into a brick.
local function readable_on(colour, background, target)
    if not colour or not background then return colour end
    if contrast(colour, background) >= target then return colour end
    -- Which end of the range this ground can carry at all. Sampling the colour
    -- itself misled: from white on a pale chip both samples were equally bad and
    -- the loop walked to the white wall, leaving the text at 2.5:1.
    local step = contrast("#000000", background) >= contrast("#ffffff", background) and -0.05 or 0.05
    local result = colour
    for _ = 1, 26 do
        result = lift(result, step)
        if contrast(result, background) >= target then return result end
    end
    local end_colour = step < 0 and "#000000" or "#ffffff"
    if contrast(end_colour, background) > contrast(result, background) then return end_colour end
    return result
end

-- A colour turned round the hue wheel from `seed`. A Vitreus theme carries one
-- accent and the terminal asks for six hues; the other five come from the wheel
-- at a lightness that reads on the ground, never from a grey.
local function hue_turn(seed, degrees, mode)
    local _, s = rgb_to_hsl(hex_to_rgb(seed))
    s = math.max(0.45, math.min(0.80, s))
    return rgb_to_hex(hsl_to_rgb((degrees % 360) / 360, s, mode == "light" and 0.34 or 0.66))
end

-- Whether the palette is a light one. Vitreus themes are flat: `tint` is the
-- surface the shell paints its panels with, so a bright tint means a light
-- theme (Paper, Milk) and a dark tint a dark one (Glass, Cyber).
local function detect_mode(raw)
    local probe = raw.tint or raw.panel or raw.deep
    if not probe then return "dark" end
    return luminance(probe) >= 0.45 * 255 and "light" or "dark"
end

local function rgb_csv(value)
    local r, g, b = hex_to_rgb(value)
    return string.format("%d,%d,%d", channel(r), channel(g), channel(b))
end

local function rgb_csv_spaced(value)
    local r, g, b = hex_to_rgb(value)
    return string.format("%d, %d, %d", channel(r), channel(g), channel(b))
end

local function rgba(value, alpha)
    return string.format("%s,%d", rgb_csv(value), alpha or 255)
end

local function hsl_text(value)
    local r, g, b = hex_to_rgb(value)
    local h, s, l = rgb_to_hsl(r, g, b)
    return string.format("%d,%d%%,%d%%", round(h * 360), round(s * 100), round(l * 100))
end

local function format_color(value, fmt)
    fmt = fmt or "hex"
    if fmt == "hex" then return value:lower() end
    if fmt == "hex_stripped" then return value:lower():gsub("^#", "") end
    if fmt == "rgb" then return rgb_csv(value) end
    if fmt == "rgb_csv" then return rgb_csv_spaced(value) end
    if fmt == "rgba" then return rgba(value, 255) end
    if fmt == "hsl" then return hsl_text(value) end
    if fmt == "hsla" then return hsl_text(value) .. ",1" end
    local r, g, b = hex_to_rgb(value)
    local h, s, l = rgb_to_hsl(r, g, b)
    if fmt == "red" then return tostring(channel(r)) end
    if fmt == "green" then return tostring(channel(g)) end
    if fmt == "blue" then return tostring(channel(b)) end
    if fmt == "alpha" then return "255" end
    if fmt == "hue" then return tostring(round(h * 360)) end
    if fmt == "saturation" then return tostring(round(s * 100)) end
    if fmt == "lightness" then return tostring(round(l * 100)) end
    error("unknown colour format: " .. tostring(fmt))
end

local function snake(name)
    local out = tostring(name):gsub("(%u)", function(c) return "_" .. c:lower() end)
    out = out:gsub("^_", "")
    out = out:gsub("^m_", "")
    return out
end

local ALIASES = {
    background = "deep", surface = "panel", surface_variant = "tint",
    on_surface = "ink", on_surface_variant = "faint",
    primary = "mint", on_primary = "onmint",
    primary_container = "mintlo", on_primary_container = "minthi",
    secondary = "wink", on_secondary = "onmint",
    tertiary = "alert", on_tertiary = "onmint",
    error = "alert", on_error = "onmint",
    outline = "off", shadow = "deep", hover = "mintlo", on_hover = "onmint",
}

local function expand(raw, mode)
    mode = mode or "dark"
    local flat = raw.deep ~= nil and raw.panel ~= nil
    local tokens = {}
    for key, value in pairs(raw) do
        if key ~= "terminal" and type(value) == "string" then
            local ok = pcall(hex_to_rgb, value)
            if ok then tokens[snake(key)] = value:lower() end
        end
    end
    for target, source in pairs(ALIASES) do
        if tokens[target] == nil and tokens[source] ~= nil then tokens[target] = tokens[source] end
    end

    if flat and tokens.deep then
        tokens.secondary = tokens.mint or tokens.wink or tokens.deep
        tokens.tertiary = tokens.mintlo or tokens.mint or tokens.deep
        local light = mode == "light"
        local tint = tokens.tint or tokens.panel or tokens.deep
        local panel = tokens.panel or tint
        local line = tokens.off or panel
        local lightest = tint
        for _, role in ipairs({ "onmint", "wink", "minthi", "ink", "faint", "panel" }) do
            local value = tokens[role]
            if value and luminance(value) > luminance(lightest) then lightest = value end
        end
        -- The window is the palette's own paper: `tint`. That is what the shell
        -- paints its windows with, so an app's page is the page the person sees.
        -- A palette asked for the other mode has no such paper (Light on a dark
        -- one), so its lightest role stands in; Dark on a light one takes its
        -- darkest down to a ground.
        local window = tint
        if light then
            if luminance(window) < 140 then window = lightest end
        elseif luminance(window) > 90 then
            local ground, darkest = tokens.deep, nil
            for _, role in ipairs({ "deep", "tint", "panel", "ink", "faint", "off" }) do
                local value = tokens[role]
                if value then
                    local level = luminance(value)
                    if not darkest or level < darkest then ground, darkest = value, level end
                end
            end
            local hue, saturation = rgb_to_hsl(hex_to_rgb(ground or "#000000"))
            window = rgb_to_hex(hsl_to_rgb(hue, math.min(saturation, 0.30), 0.10))
        end
        tokens.background = window
        -- Cards are the palette's own `panel` — the colour the shell paints its
        -- cards with — when it is a step from the window and not a world away (a
        -- forced mode carries the other mode's panel). Otherwise they are worked
        -- out from the window, and always a step that can be seen: a near-white
        -- theme's panel is #eeeeee, 1.08 from its paper and kept.
        local close = math.abs(luminance(panel) - luminance(window)) <= 80
        local card = panel
        if not close or contrast(panel, window) < 1.04 then
            local up = lift(window, 0.06, 0.96)
            card = contrast(up, window) >= 1.05 and up or nil
        end
        local function deepen(colour, target)
            local result = colour
            for _ = 1, 30 do
                if contrast(result, window) >= target then return result end
                result = light and mute(result, 0.025) or mix(result, lightest, 0.12)
            end
            return result
        end
        if not card then card = deepen(mute(window, 0.04), 1.06) end
        tokens.surface = deepen(card, 1.05)
        tokens.surface_variant = deepen(mix(window, card, 0.5), 1.06)
        tokens.surface_container_lowest = deepen(mix(window, card, 0.4), 1.04)
        tokens.surface_container_low = deepen(mix(window, card, 0.7), 1.10)
        tokens.surface_container = deepen(card, 1.18)
        tokens.surface_container_high = deepen(mix(card, line, 0.5), 1.32)
        tokens.surface_container_highest = deepen(line, 1.45)
        tokens.outline = deepen(line, 2.2)
        tokens.outline_variant = deepen(mix(line, window, 0.45), 1.30)
        -- The theme's own ink is the body text when it reads on this window; a
        -- palette asked for the other mode has ink meant for the other ground
        -- (a light palette's ink is #3b3631, invisible on the dark one it is
        -- being forced into), so the lightest or darkest role stands in.
        local darks, lights = {}, {}
        for _, role in ipairs({ "ink", "faint", "deep" }) do
            if tokens[role] then darks[#darks + 1] = tokens[role] end
        end
        for _, role in ipairs({ "ink", "faint", "wink", "onmint", "minthi" }) do
            if tokens[role] then lights[#lights + 1] = tokens[role] end
        end
        table.sort(darks, function(a, b) return luminance(a) < luminance(b) end)
        table.sort(lights, function(a, b) return luminance(a) > luminance(b) end)
        local order = light and darks or lights
        local function best_on(background, skip)
            local best
            for _, value in ipairs(order) do
                if value ~= skip and (not best or contrast(value, background) > contrast(best, background)) then
                    best = value
                end
            end
            return best
        end
        local body = tokens.ink
        if not body or contrast(body, window) < 4.5 then body = best_on(window) end
        local dim = tokens.faint
        if not dim or dim == body or contrast(dim, window) < 4.5 then dim = best_on(window, body) end
        tokens.on_surface = body or tokens.deep
        tokens.on_background = tokens.on_surface
        tokens.on_surface_variant = dim or tokens.on_surface
    end

    local surface = tokens.surface or tokens.panel
    local background = tokens.background or tokens.deep
    -- Text an app shows has to be readable on what it sits on: 4.5:1 for the
    -- main text and the dimmed one, on the window and on the card.
    if tokens.on_surface and background then
        tokens.on_surface = readable_on(tokens.on_surface, background, 4.5)
    end
    if tokens.on_surface and tokens.surface then
        -- A card that borrows the palette's own panel can be a step away from the
        -- page; the text has to read on both.
        tokens.on_surface = readable_on(tokens.on_surface, tokens.surface, 4.5)
    end
    if tokens.on_surface_variant and background then
        -- Still dimmer than the body text, but readable on the palette's own
        -- paper: on a cream ground the same grey fell to 4.1:1.
        tokens.on_surface_variant = readable_on(tokens.on_surface_variant, background, 4.5)
    end
    if tokens.on_surface_variant and tokens.surface then
        -- And on the card, which is now the palette's own panel and can be a
        -- step away from the page (Umbriel's unfocused title bar fell to 3.6:1).
        tokens.on_surface_variant = readable_on(tokens.on_surface_variant, tokens.surface, 4.5)
    end
    local outline = tokens.outline or tokens.off
    local on_surface = tokens.on_surface or tokens.ink
    if surface and background then
        tokens.surface_container = tokens.surface_container or mix(surface, background, 0.25)
        tokens.surface_container_low = tokens.surface_container_low or mix(surface, background, 0.12)
        tokens.surface_container_high = tokens.surface_container_high or mix(surface, tokens.mintlo or surface, 0.12)
        tokens.surface_container_highest = tokens.surface_container_highest or mix(surface, tokens.mintlo or surface, 0.25)
    end
    if outline and background then
        tokens.outline_variant = tokens.outline_variant or mix(outline, background, 0.5)
    end

    -- The accent is also text (links, the active tab), so it is taken along its
    -- own hue until it reads: 4.5:1, the same as the body text. On a light ground
    -- it comes down, on a dark one it goes up; a red stays red either way.
    if background then
        for _, role in ipairs({ "primary", "secondary", "tertiary", "error" }) do
            tokens[role] = readable_on(tokens[role], background, 4.5)
        end
    end
    for _, role in ipairs({ "primary", "secondary", "tertiary", "error" }) do
        local colour = tokens[role]
        if colour and background then
            tokens[role .. "_fixed_dim"] = tokens[role .. "_fixed_dim"] or mix(colour, background, 0.15)
            local container = tokens[role .. "_container"] or mix(colour, background, 0.75)
            tokens[role .. "_container"] = container
            -- The text that sits on the accent itself. The palette's own ink is
            -- kept when it already reads, so a theme's character survives; when
            -- it does not (3.8:1 was the case here) the best of the inks is
            -- taken to 4.5:1, which on a bright accent means dark text.
            local on = tokens["on_" .. role] or on_surface
            if contrast(on, colour) < 4.5 then
                local best = on
                for _, candidate in ipairs({ on_surface, tokens.ink, "#000000", "#ffffff" }) do
                    if candidate and contrast(candidate, colour) > contrast(best, colour) then best = candidate end
                end
                on = readable_on(best, colour, 4.5)
            end
            tokens["on_" .. role] = on
            -- And the text on the chip the accent fills lightly: the accent
            -- itself, dark enough to read on it (the palette's `minthi` gave 1.9).
            tokens["on_" .. role .. "_container"] =
                readable_on(tokens["on_" .. role .. "_container"] or colour, container, 4.5)
        end
    end
    if tokens.secondary then
        tokens.secondary_fixed = tokens.secondary_fixed or mix(tokens.secondary, surface or background, 0.1)
        tokens.secondary_fixed_dim = tokens.secondary_fixed_dim or mix(tokens.secondary, background or surface, 0.15)
    end
    if on_surface then tokens.on_background = tokens.on_background or on_surface end
    if surface and tokens.primary then
        tokens.surface_bright = tokens.surface_bright or mix(surface, tokens.primary, 0.05)
    end
    if surface and background then
        tokens.surface_container_lowest = tokens.surface_container_lowest or mix(surface, background, 0.4)
    end

    local term = raw.terminal
    local given = {}
    if type(term) == "table" then
        for key, value in pairs(term) do
            if type(value) == "string" then
                given["terminal_" .. snake(key)] = true
                tokens["terminal_" .. snake(key)] = value:lower()
            elseif type(value) == "table" then
                for name, colour in pairs(value) do
                    if type(colour) == "string" then
                        given["terminal_" .. snake(key) .. "_" .. snake(name)] = true
                        tokens["terminal_" .. snake(key) .. "_" .. snake(name)] = colour:lower()
                    end
                end
            end
        end
    end

    local defaults = {
        terminal_background = background,
        terminal_foreground = on_surface,
        terminal_cursor = tokens.primary,
        terminal_cursor_text = tokens.on_primary,
        terminal_selection_bg = tokens.surface_container_highest,
        terminal_selection_fg = tokens.on_surface_variant,
        terminal_normal_black = background,
        terminal_normal_red = tokens.error,
        terminal_normal_green = tokens.hover,
        terminal_normal_yellow = tokens.primary_container,
        terminal_normal_blue = tokens.primary_fixed_dim or outline,
        terminal_normal_magenta = tokens.tertiary,
        terminal_normal_cyan = tokens.secondary,
        terminal_normal_white = tokens.on_surface_variant,
    }
    for name, value in pairs(defaults) do
        if value and tokens[name] == nil then tokens[name] = value end
    end
    -- A Vitreus palette carries one accent and the terminal asks for six hues.
    -- Green, yellow, blue, magenta and cyan come from the wheel around the
    -- accent, at a lightness that reads on the ground: eight reds are not a
    -- terminal. What the palette itself names is left exactly as it is.
    if tokens.primary then
        -- Absolute anchors: a colour a terminal calls green has to be green,
        -- whatever hue the theme's accent happens to have.
        local spreads = {
            terminal_normal_green = 128,
            terminal_normal_yellow = 48,
            terminal_normal_blue = 214,
            terminal_normal_magenta = 300,
            terminal_normal_cyan = 180,
        }
        for name, turn in pairs(spreads) do
            if not given[name] then tokens[name] = hue_turn(tokens.primary, turn, mode) end
        end
    end
    -- Terminal text has to be read: the wheel and the palette's own red are taken
    -- to 4.5:1 on the ground, hue kept.
    for _, suffix in ipairs({ "red", "green", "yellow", "blue", "magenta", "cyan", "white" }) do
        local name = "terminal_normal_" .. suffix
        -- Only the ones this engine derived: a palette that names its own
        -- terminal colours keeps them, judged by its own terminal background.
        if tokens[name] and tokens.background and not given[name] then
            tokens[name] = readable_on(tokens[name], tokens.background, 4.5)
        end
    end
    local normals = {}
    for name in pairs(tokens) do
        if name:match("^terminal_normal_") then normals[#normals + 1] = name end
    end
    for _, name in ipairs(normals) do
        local suffix = name:match("^terminal_normal_(.+)$")
        local bright = "terminal_bright_" .. suffix
        if tokens[bright] == nil then tokens[bright] = mix(tokens[name], on_surface or "#ffffff", 0.35) end
    end

    -- Pywalfox reads a pywal file, and pywal files are always dark: `color0` is
    -- the background and `color15` the text. Its own light mode derives the
    -- light UI from those (background from `color7`, text from `color0`), so a
    -- light palette written straight in would give white on white. These two
    -- are the darkest and the lightest of the palette, whatever its mode.
    -- `on_background` is written before the text is taken to its contrast, so it
    -- is brought along here too: a dark palette forced light left it invisible.
    if tokens.on_background and tokens.background then
        tokens.on_background = readable_on(tokens.on_background, tokens.background, 4.5)
    end

    local a, b = tokens.background or tokens.surface, tokens.on_surface or tokens.on_background
    if a and b then
        local bg, fg = a, b
        if luminance(bg) > luminance(fg) then bg, fg = fg, bg end
        -- A light theme's darkest role is often a mid grey (Milkbox's ink):
        -- push it dark enough to carry light text, and the text light enough
        -- to be read on it. A value already dark or light is left alone.
        if luminance(bg) > 90 then bg = mix(bg, "#000000", 0.55) end
        if luminance(fg) < 200 then fg = mix(fg, "#ffffff", 0.5) end
        tokens.wal_background, tokens.wal_foreground = bg, fg
    end
    return tokens
end

local Palette = {}
Palette.__index = Palette

function Palette.new(data, mode)
    local variants = {}
    if data.dark or data.light then
        if data.dark then variants.dark = expand(data.dark, "dark") end
        if data.light then variants.light = expand(data.light, "light") end
        if not variants.dark then variants.dark = variants.light end
        if not variants.light then variants.light = variants.dark end
        mode = mode or detect_mode(data.dark or data.light)
    else
        -- Vitreus palettes are one flat set of roles: both variants hold the
        -- same colours, worked out for the mode the palette itself is in.
        mode = mode or detect_mode(data)
        variants.dark = expand(data, mode)
        variants.light = expand(data, mode)
    end
    local active = variants[mode] and mode or "dark"
    return setmetatable({ variants = variants, active = active }, Palette)
end

function Palette:token(name, mode, fmt)
    local resolved = (mode == nil or mode == "default") and self.active or mode
    local variant = self.variants[resolved] or self.variants[self.active] or self.variants.dark
    local value = variant[name]
    if not value then error("unknown colour token: " .. tostring(name)) end
    return format_color(value, fmt)
end

function Palette:tokens(mode)
    local resolved = (mode == nil or mode == "default") and self.active or mode
    local copy = {}
    for key, value in pairs(self.variants[resolved] or self.variants[self.active]) do copy[key] = value end
    return copy
end

local function render(text, palette, mode, image)
    local active = mode or palette.active
    local function pick(token, token_mode, fmt)
        if token_mode == "default" then token_mode = active end
        return palette:token(token, token_mode, fmt)
    end
    text = text:gsub("{{%s*colors%.([%w_]+)%.([%w_]+)%.([%w_]+)%s*|%s*set_alpha:%s*([%d%.]+)%s*}}",
        function(token, token_mode, _fmt, alpha)
            return rgba(pick(token, token_mode, "hex"), round(tonumber(alpha) * 255))
        end)
    text = text:gsub("{{%s*colors%.([%w_]+)%.([%w_]+)%.([%w_]+)%s*}}",
        function(token, token_mode, fmt) return pick(token, token_mode, fmt) end)
    text = text:gsub("{{%s*image%s*}}", image or "")
    text = text:gsub("{{%s*mode%s*}}", active)      -- "light" or "dark", for the apps that ask which one it is
    return text
end

local XDG = {
    XDG_CONFIG_HOME = { ".config" },
    XDG_DATA_HOME = { ".local", "share" },
    XDG_CACHE_HOME = { ".cache" },
    XDG_STATE_HOME = { ".local", "state" },
}

local function join(parts, from)
    local out = from or ""
    for i = (from and 1 or 0) + 0, #parts do
        if parts[i] then out = out .. (out ~= "" and "/" or "") .. parts[i] end
    end
    return out
end

local function expand_path(value, env, config_dir)
    env = env or {}
    local home = env.HOME or ""
    for key, parts in pairs(XDG) do
        local default = home .. "/" .. table.concat(parts, "/")
        local actual = env[key] or default
        value = value:gsub("%${" .. key .. "}", actual)
        value = value:gsub("%$" .. key, actual)
    end
    value = value:gsub("%${HOME}", home):gsub("%$HOME", home):gsub("^~", home)
    value = value:gsub("{{config_dir}}", config_dir or "")
    if value:sub(1, 1) ~= "/" then value = (config_dir or ".") .. "/" .. value end
    value = value:gsub("//+", "/")
    return value
end

-- Nothing is written here: the caller gets one plan per template and does the I/O.
-- `opts.enabled` holds the apps the person switched on; `opts.detect` holds what
-- was found on this machine (`gimp_version`, `steam_skin`, `zen_profile`).
-- An entry whose app is off, or whose target was not found, is left out.
function M.plan(catalog, templates, palette, opts)
    opts = opts or {}
    local detect = opts.detect or {}
    local enabled = opts.enabled
    local out = {}
    for _, entry in ipairs(catalog) do
        local app = entry.app or entry.id
        local include = not (enabled and enabled[app] == false)
        if entry.detect and detect[entry.detect] == nil then include = false end
        if include then
            local text = templates[entry.input]
            if not text then error("no template for " .. tostring(entry.input)) end
            local content = render(text, palette, entry.mode or opts.mode, opts.image)
            for key, value in pairs(detect) do
                if type(value) == "string" then
                    content = content:gsub("{{" .. key .. "}}", function() return value end)
                end
            end
            local outputs = entry.output
            if type(outputs) == "string" then outputs = { outputs } end
            local paths = {}
            --  What was found can be several places (Obsidian's vaults): one path for each.
            local found = entry.detect and detect[entry.detect]
            local places = type(found) == "table" and found or { false }
            for _, path in ipairs(outputs) do
                for _, place in ipairs(places) do
                    local filled = path:gsub("{{([%w_]+)}}", function(key)
                        if place and key == entry.detect then return place end
                        return type(detect[key]) == "string" and detect[key] or ""
                    end)
                    paths[#paths + 1] = expand_path(filled, opts.env, opts.config_dir)
                end
            end
            out[#out + 1] = {
                id = entry.id, app = app, outputs = paths, content = content,
                marker = entry.marker, takeover = entry.takeover or false,
                reload = entry.reload,
            }
        end
    end
    return out
end

-- A program's output, split into the lines that are not empty.
function M.parse_lines(out)
    local lines = {}
    for line in tostring(out or ""):gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then lines[#lines + 1] = line end
    end
    return lines
end

M.hex_to_rgb = hex_to_rgb
M.rgb_to_hex = rgb_to_hex
M.mix = mix
M.desaturate = desaturate
M.luminance = luminance
M.format_color = format_color
M.snake = snake
M.expand = expand
M.Palette = Palette
M.render = render
M.expand_path = expand_path
M.detect_mode = detect_mode
M.contrast = contrast
M.ensure_contrast = ensure_contrast

return M
