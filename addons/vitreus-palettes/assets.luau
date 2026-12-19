-- The palette files the Vitreus Palettes add-on installs, embedded so the add-on does not
-- need to know where its own folder is: the logic writes them to its data folder and
-- copies them on. Adapted from Noctalia (https://github.com/noctalia-dev/noctalia);
-- see LICENSE and LICENSE-Noctalia beside this add-on. Each file says from = "Noctalia".
return {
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
