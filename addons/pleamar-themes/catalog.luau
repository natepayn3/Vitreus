-- The templates this add-on owns. `file` is the source; tools/build_templates.lua
-- regenerates templates.luau from them. Keep both in sync before a release.
--
-- `app` is the switch in the panel that owns the entry (see apps.luau).
-- `marker` is how the add-on knows a file is its own: a foreign file without it
-- is never touched, unless the entry says `takeover`, and then it is copied to
-- `<file>.pleamar-orig` before the write; that copy is refreshed every time the
-- file there is not ours, so Restore gives back the last version that was.
-- `detect` names what has to be found on the machine for the entry to be written; when it is a list (the vaults of
-- Obsidian), the entry is written once for each.
-- `reload` names the program that makes the app re-read the file, when there is one.
return {
    { id = "kitty", app = "kitty", input = "kitty/pleamar", file = "templates/kitty/pleamar.conf", output = "$XDG_CONFIG_HOME/kitty/themes/pleamar.conf", marker = "# pleamar-theme-engine", reload = "kitty" },
    { id = "ghostty", app = "ghostty", input = "ghostty/pleamar", file = "templates/ghostty/pleamar", output = "$XDG_CONFIG_HOME/ghostty/themes/pleamar", marker = "# pleamar-theme-engine", takeover = true, reload = "ghostty" },
    { id = "strata", app = "strata", input = "strata/pleamar", file = "templates/strata/pleamar.toml", output = "$XDG_CONFIG_HOME/strata/themes/pleamar.toml", marker = "# pleamar-theme-engine" },
    { id = "neovim", app = "neovim", input = "neovim/pleamar", file = "templates/neovim/pleamar.lua", output = "$XDG_CONFIG_HOME/nvim/lua/pleamar.lua", marker = "-- pleamar-theme-engine" },
    { id = "btop", app = "btop", input = "btop/pleamar", file = "templates/btop/pleamar.theme", output = "$XDG_CONFIG_HOME/btop/themes/pleamar.theme", marker = "# pleamar-theme-engine" },
    { id = "kcolorscheme", app = "kdeqt", input = "kde/pleamar", file = "templates/kde/pleamar.colors", output = "$XDG_DATA_HOME/color-schemes/pleamar.colors", marker = "# pleamar-theme-engine" },
    { id = "qt", app = "kdeqt", input = "qt/pleamar", file = "templates/qt/pleamar.conf", output = { "$XDG_CONFIG_HOME/qt5ct/colors/pleamar.conf", "$XDG_CONFIG_HOME/qt6ct/colors/pleamar.conf" }, marker = "# pleamar-theme-engine" },
    { id = "opencode", app = "opencode", input = "opencode/pleamar", file = "templates/opencode/pleamar.json", output = "$XDG_CONFIG_HOME/opencode/themes/pleamar.json", marker = "pleamar-theme-engine" },
    { id = "oh_my_posh", app = "ohmyposh", input = "oh-my-posh/pleamar-palette", file = "templates/oh-my-posh/pleamar-palette.json", output = "$XDG_CONFIG_HOME/oh-my-posh/pleamar-palette.json", marker = "pleamar-theme-engine" },
    { id = "oh_my_posh_theme", app = "ohmyposh", input = "oh-my-posh/pleamar-theme", file = "templates/oh-my-posh/pleamar.omp.json", output = "$XDG_CONFIG_HOME/oh-my-posh/pleamar.omp.json", marker = "pleamar-theme-engine" },
    { id = "fastfetch", app = "fastfetch", input = "fastfetch/pleamar", file = "templates/fastfetch/pleamar.jsonc", output = "$XDG_CONFIG_HOME/fastfetch/themes/pleamar.jsonc", marker = "// pleamar-theme-engine" },
    { id = "umbriel", app = "umbriel", input = "umbriel/pleamar", file = "templates/umbriel/pleamar.toml", output = "$XDG_CONFIG_HOME/umbriel/pleamar.toml", marker = "# pleamar-theme-engine" },
    { id = "zen_chrome", app = "zen", input = "zen-browser/pleamar-userChrome", file = "templates/zen-browser/pleamar-userChrome.css", output = "{{zen_profile}}/chrome/userChrome.css", detect = "zen_profile", marker = "/* pleamar-theme-engine */" },
    { id = "zen_content", app = "zen", input = "zen-browser/pleamar-userContent", file = "templates/zen-browser/pleamar-userContent.css", output = "{{zen_profile}}/chrome/userContent.css", detect = "zen_profile", marker = "/* pleamar-theme-engine */" },
    { id = "gimp", app = "gimp", input = "gimp/pleamar", file = "templates/gimp/pleamar.css", output = "$XDG_CONFIG_HOME/GIMP/{{gimp_version}}/gimp.css", detect = "gimp_version", marker = "/* pleamar-theme-engine */", takeover = true },
    { id = "steam", app = "steam", input = "steam/pleamar", file = "templates/steam/pleamar.css", output = "$HOME/.steam/steam/steamui/skins/Material-Theme/css/main/colors/matugen.css", detect = "steam_skin", marker = "/* pleamar-theme-engine */", takeover = true },
    { id = "gtk3", app = "gtk", input = "gtk/pleamar", file = "templates/gtk/pleamar.css", output = "$XDG_CONFIG_HOME/gtk-3.0/pleamar.css", marker = "/* pleamar-theme-engine */" },
    { id = "gtk4", app = "gtk", input = "gtk/pleamar", file = "templates/gtk/pleamar.css", output = "$XDG_CONFIG_HOME/gtk-4.0/pleamar.css", marker = "/* pleamar-theme-engine */" },
    { id = "pywalfox", app = "pywalfox", input = "pywalfox/pleamar", file = "templates/pywalfox/pleamar.json", output = "$XDG_CACHE_HOME/wal/colors.json", marker = "pleamar-theme-engine", takeover = true, reload = "pywalfox" },
    { id = "discord_vencord", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_vencord}}/themes/pleamar.theme.css", detect = "discord_vencord", marker = "/* pleamar-theme-engine */" },
    { id = "discord_vencord_flatpak", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_vencord_flatpak}}/themes/pleamar.theme.css", detect = "discord_vencord_flatpak", marker = "/* pleamar-theme-engine */" },
    { id = "discord_equicord", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_equicord}}/themes/pleamar.theme.css", detect = "discord_equicord", marker = "/* pleamar-theme-engine */" },
    { id = "discord_vesktop", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_vesktop}}/themes/pleamar.theme.css", detect = "discord_vesktop", marker = "/* pleamar-theme-engine */" },
    { id = "discord_vesktop_flatpak", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_vesktop_flatpak}}/themes/pleamar.theme.css", detect = "discord_vesktop_flatpak", marker = "/* pleamar-theme-engine */" },
    { id = "discord_equibop", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_equibop}}/themes/pleamar.theme.css", detect = "discord_equibop", marker = "/* pleamar-theme-engine */" },
    { id = "discord_betterdiscord", app = "discord", input = "discord/pleamar", file = "templates/discord/pleamar.theme.css", output = "{{discord_betterdiscord}}/themes/pleamar.theme.css", detect = "discord_betterdiscord", marker = "/* pleamar-theme-engine */" },
    { id = "zed", app = "zed", input = "zed/pleamar", file = "templates/zed/pleamar.json", output = "$XDG_CONFIG_HOME/zed/themes/pleamar.json", marker = "pleamar-theme-engine" },
    { id = "limusic", app = "limusic", input = "limusic/pleamar", file = "templates/limusic/pleamar.css", output = "$XDG_CONFIG_HOME/limusic/matugen.css", marker = "/* pleamar-theme-engine */" },
    { id = "obsidian", app = "obsidian", input = "obsidian/pleamar", file = "templates/obsidian/pleamar.css", output = "{{obsidian_vaults}}/.obsidian/snippets/pleamar.css", detect = "obsidian_vaults", marker = "/* pleamar-theme-engine */", takeover = true },
    { id = "telegram", app = "telegram", input = "telegram/pleamar", file = "templates/telegram/pleamar.tdesktop-theme", output = "$XDG_CONFIG_HOME/pleamar-themes/telegram.tdesktop-theme", detect = "telegram", marker = "// pleamar-theme-engine" },
    { id = "spicetify", app = "spicetify", input = "spicetify/color", file = "templates/spicetify/color.ini", output = "$XDG_CONFIG_HOME/spicetify/Themes/pleamar/color.ini", detect = "spicetify", marker = "; pleamar-theme-engine", reload = "spicetify" },
    { id = "nimbra", app = "nimbra", input = "nimbra/theme", file = "templates/nimbra/theme.json", output = "$XDG_DATA_HOME/nimbra/settings.json", detect = "nimbra", marker = "pleamar-theme-engine" },
}
