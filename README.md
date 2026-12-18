<div align="center">

  <img src="assets/banner.jpeg" alt="VITREUS: a glass-themed desktop shell" width="100%" />

  <p><strong>A liquid-glass desktop shell: a bar, and panels that flow out of it.</strong></p>

  <p>
    <a href="https://github.com/k4ditano/pleamar"><img src="https://img.shields.io/badge/pleamar-required-9ed6bd?style=for-the-badge" alt="pleamar" /></a>
    <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-33CCFF?style=for-the-badge&logo=hyprland&logoColor=white" alt="Hyprland" /></a>
    <a href="https://github.com/niri-wm/niri"><img src="https://img.shields.io/badge/niri-5A6BFF?style=for-the-badge" alt="niri" /></a>
    <img src="https://img.shields.io/badge/Umbriel-6E5A8C?style=for-the-badge" alt="Umbriel" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg?style=for-the-badge" alt="MIT License" /></a>
  </p>

</div>

https://github.com/user-attachments/assets/dd7cda7a-2225-4b31-ad20-5b7cb26bac26

---

**Vitreus** is a liquid-glass desktop shell for Wayland, built on [pleamar](https://github.com/k4ditano/pleamar). Panels grow out of the bar and fold back into it.

It runs on **Hyprland**, **niri**, **Umbriel** and **pleamar-wm**.

> [!WARNING]
> Vitreus is in active development, so things can change or break between updates. It was built with AI tools.

## 🚀 Install

```sh
curl -fsSL https://raw.githubusercontent.com/natepayn3/Vitreus/main/install.sh | sh
```

Run it again to update. To try Vitreus without changing your setup, add `--test` (`sh -s -- --test`). More in **[docs/INSTALL.md](docs/INSTALL.md)**.

## ⌨️ Keys

| Keys | Opens |
| --- | --- |
| `SUPER + Space` | Launcher |
| `SUPER + SHIFT + Space` | Settings |
| `SUPER + SHIFT + D` | Dashboard |
| `SUPER + D` | myPad |
| `SUPER + B` | Wallpaper picker |
| `SUPER + C` | Control Center |
| `SUPER + E` | Files |
| `SUPER + A` | Snap (screenshot) |
| `SUPER + L` | Lock |

## ✨ What's inside

* **Bar** in four layouts: Island, Frame, Notches or Minimal (Settings > Bar > position: no frame or top room, corner pieces hidden that drop out from the top edge like jelly on a magnet pull (their corner curve follows the compositor's window rounding), title/player, tray and right icons in one piece against the right edge with no bar clock, a themed clock tab — the faro — always visible in the bottom-right corner with larger numbers and its glass part of the bar's own, so the playback waves melt into it (in Proxy it wears the same slanted plate and tinted card as the top pieces), the side and bottom edge tabs growing out of the screen edge, each trimmed with its theme's own marks (Proxy's as the creator's slanted plate and tinted card), and the add-on pill sitting on the screen's edge as it does on the Notches frame)
* **Launcher** for apps, files, emoji, clipboard, sums and web searches
* **Control Center**, **Dashboard**, **notifications** and a **player** with lyrics
* **myPad**: notes, drawing, a terminal, an AI chat and more
* **Wallpaper picker**, an **audio visualiser** and desktop widgets
* Its own apps: **Snap**, **Files** and **View**
* **Lock screen**, login screen and password dialog
* **Themes** (Settings > Theme, [make your own](themes/README.md)) and **add-ons** ([guide](addons/README.md))

## 🆘 Something not working?

```sh
curl -fsSL https://raw.githubusercontent.com/natepayn3/Vitreus/main/bin/vitreus-report | sh
```

It writes a plain-text report with personal details blanked out. Attach it to a [GitHub issue](https://github.com/natepayn3/Vitreus/issues/new/choose).

## 📄 License

[MIT](LICENSE). pleamar is BSD-3-Clause and not part of this repository.

## ⭐ Star History


<a href="https://www.star-history.com/?repos=natepayn3%2Fvitreus&type=date&legend=top-left">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=natepayn3/vitreus&type=date&theme=dark&legend=top-left" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=natepayn3/vitreus&type=date&legend=top-left" />
   <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=natepayn3/vitreus&type=date&legend=top-left" />
 </picture>
</a>
