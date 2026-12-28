-- The apps this add-on can theme, in the order the panel shows them.
-- `off = true` means it starts switched off: it takes over a file the person
-- may have set up themselves, so it waits for a deliberate switch. The panel in
-- pleamarthemes.plm draws the same list by hand (a scene cannot read this file).

return {
    { id = "kitty", label = "kitty" },
    { id = "neovim", label = "Neovim" },
    { id = "btop", label = "btop" },
    { id = "fastfetch", label = "fastfetch" },
    { id = "ohmyposh", label = "oh-my-posh" },
    { id = "opencode", label = "opencode" },
    { id = "strata", label = "strata" },
    { id = "umbriel", label = "umbriel" },
    { id = "kdeqt", label = "KDE / Qt" },
    { id = "zen", label = "Zen" },
    { id = "discord", label = "Discord" },
    { id = "gimp", label = "GIMP", off = true },
    { id = "steam", label = "Steam", off = true },
    { id = "pywalfox", label = "Pywalfox", off = true },
    { id = "gtk", label = "GTK 3/4", off = true },
    { id = "ghostty", label = "Ghostty", off = true },
    { id = "zed", label = "Zed" },
    { id = "limusic", label = "Limusic" },
    { id = "obsidian", label = "Obsidian", off = true },
    { id = "telegram", label = "Telegram", off = true },
    { id = "spicetify", label = "Spotify (Spicetify)", off = true },
    { id = "nimbra", label = "Nimbra", off = true },
}
