#!/bin/sh
# Vitreus: install it, keep it up to date, take it away. One script for all.
#
#   curl -fsSL https://raw.githubusercontent.com/natepayn3/Vitreus/main/install.sh | sh
#   ./install.sh                   install (or, if it is there, update)
#   ./install.sh --help            the options (they are listed once, in usage below)
#
# What it does, in order:
#   1. the packages Vitreus uses      (Arch and its relatives: pacman, and yay/paru for the AUR;
#                                      on any other distribution it lists what to install by hand).
#                                      hyprsunset is required on Hyprland (Night mode): without it, this stops
#   2. pleamar, the runtime           (its own installer, into your home; a few minutes to build)
#   3. the fonts                      (Space Grotesk, Space Mono for the terminal, and the typeface each theme is drawn in;
#                                      into ~/.local/share/fonts, no sudo)
#   4. the shell                      (into ~/.config/pleamar/shells/vitreus: cloned, or updated)
#   5. your palette, autostart entry  (made once and never written over)
#   5b. the helpers                  (the programs in bin/, linked into ~/.local/bin; vitreus-inhibit and vitreus-watch, built there;
#                                      vitreus-mail, new mail in the Notifications tab, built with cargo when it is there, and off until an account is added;
#                                      vitreus-wallscan, which reads the wallpapers for the picker, built with cargo too: without it ImageMagick does)
#   5c. Files, as a program            (its icon and entry in ~/.local/share; asked: the file manager for folders and «Show in folder», files/integrate.sh)
#   5d. View, as a program             (its icon and entry in ~/.local/share; asked: what opens pictures, videos and music, and what opens PDFs, view/integrate.sh)
#   5e. Peek Run, the game          (a program of its own, from its own repository: its newest release is fetched and built with cargo into ~/.local/bin, with its icon and entry)
#   6. its Hyprland key binds         (hypr_vitreus.lua linked into ~/.config/hypr, and loaded from hyprland.lua, which also starts the
#                                      shell (pleamar --autostart); a hyprland.lua not written yet is made from Hyprland's stock one)
#   6b. the daemons                   (awww, hypridle and the clipboard history: lines in ~/.config/pleamar/autostart, run on any compositor)
#   6c. niri                        (config.kdl includes vitreus.kdl, the room round the windows the shell writes, and niri_vitreus.kdl, its key binds; with niri installed)
#   7. pleamar-wm, as a session       (pleamar-wm/: its keys, window scene, hyprctl shim, and, with sudo,
#                                      its entry in the login screen; only if pleamar-wm is installed)
#   8. the login screen               (SDDM itself, installed and enabled where the machine has no display manager; and sddm/: the lock screen's
#                                      look as an SDDM theme, with sudo, asked for; where SDDM already has a theme it asks
#                                      before it is replaced. ./sddm/install.sh [IMAGE] does it again with another picture)
#   9. the terminal                   (terminal/: Ghostty in the Vitreus look, Space Mono, frosted, a cursor trail, by one config-file line in ~/.config/ghostty/config.ghostty;
#                                      and vitfetch, the fetch, when a terminal opens: a line in your shell's rc file, with Ghostty or kitty installed. Both asked)
#
# It never installs a compositor: Vitreus is developed on Hyprland, and needs one that has layer-shell.
#
# Everything below is inside one { … }: the shell reads all of it before it does any of it. Piped from curl, a download cut short then runs
# nothing (not half of an install), and a program that reads its input cannot eat the rest of the script; and an update may replace this file.
{
set -eu

usage() {
    cat <<'HELP'
Vitreus: install it, keep it up to date, take it away.

  curl -fsSL https://raw.githubusercontent.com/natepayn3/Vitreus/main/install.sh | sh
  curl -fsSL https://raw.githubusercontent.com/natepayn3/Vitreus/main/install.sh | sh -s -- --dry-run

  ./install.sh                   install (or, if it is there, update)
  ./install.sh --yes             don't ask anything: answer yes to everything
  ./install.sh --dry-run         say what it would do, and do nothing
  ./install.sh --no-deps         only the shell itself: no packages, no font, no pleamar
  ./install.sh --no-autostart    don't touch ~/.config/pleamar/autostart
  ./install.sh --no-binds        don't touch ~/.config/hypr (the key binds, and what Settings saves there) or niri's config
  ./install.sh --no-wm           don't set up pleamar-wm (its login-screen entry, keys, window scene and autostart lines)
  ./install.sh --no-login        don't install the login screen (the SDDM theme)
  ./install.sh --refresh         what Settings > Update runs after it has pulled: no questions, no sudo, nothing downloaded but fonts,
                                 the bundled add-ons' and Peek Run's newest releases; it links the new helpers, adds the new
                                 autostart lines and binds, and lists the packages that are missing
  ./install.sh --force           install even when another Quickshell desktop shell is in use
  ./install.sh --test            try it next to another shell (Quickshell): no autostart, key binds, terminal look or pleamar-wm;
                                 stops that shell and starts Vitreus now
  ./install.sh --stop            end a --test: stop Vitreus and start the other shell again
  ./install.sh --uninstall       take the shell away (your data in ~/.local/share stays)

VITREUS_PLAIN=1 (or NO_COLOR=1) prints plain lines: no colours, no banner, no Peek.
HELP
}

# ~/.local/bin (pleamar, pleamar-update and the helpers) and ~/.cargo/bin are often not on the PATH of the terminal this runs in: looked in as
# well, last. (Without it a pleamar that was there "was not found", and the programs built with a rustup cargo were skipped.)
user_path=$PATH
PATH="$PATH:$HOME/.local/bin:$HOME/.cargo/bin"
export PATH
# git must never stop to ask for a name and a password (a repository that has moved): it fails, and that is said.
export GIT_TERMINAL_PROMPT=0

repo="${VITREUS_REPO:-https://github.com/natepayn3/Vitreus.git}"
# Peek Run, the game: a program of its own, in its own repository (built here with cargo, from its newest release).
peekrun_repo="${PEEKRUN_REPO:-https://github.com/natepayn3/peekrun.git}"
pleamar_installer="${PLEAMAR_INSTALLER:-https://raw.githubusercontent.com/k4ditano/pleamar/main/install.sh}"
font_url="https://github.com/google/fonts/raw/main/ofl/spacegrotesk/SpaceGrotesk%5Bwght%5D.ttf"
# The terminal's typeface, Space Mono (Space Grotesk's monospaced sibling; Google Fonts, OFL), for terminal/ghostty.conf.
spacemono_url="https://github.com/google/fonts/raw/main/ofl/spacemono"
# The Retro theme's typeface, Audiowide (a rounded sci-fi face), and the UwU theme's (both Google Fonts, OFL).
# Both are optional: without one, that theme keeps Space Grotesk.
dot_url="https://github.com/google/fonts/raw/main/ofl/audiowide/Audiowide-Regular.ttf"
dot_licence_url="https://github.com/google/fonts/raw/main/ofl/audiowide/OFL.txt"
mochiy_url="https://github.com/google/fonts/raw/main/ofl/mochiypopone/MochiyPopOne-Regular.ttf"
# The Cyber theme's typeface, Orbitron (a squared techno face; Google Fonts, OFL).
orbitron_url="https://github.com/google/fonts/raw/main/ofl/orbitron/Orbitron%5Bwght%5D.ttf"
orbitron_licence_url="https://github.com/google/fonts/raw/main/ofl/orbitron/OFL.txt"
# The Milkbox theme's typeface, Zen Kurenaido (a soft hand-drawn face; Google Fonts, OFL).
kurenaido_url="https://github.com/google/fonts/raw/main/ofl/zenkurenaido/ZenKurenaido-Regular.ttf"
kurenaido_licence_url="https://github.com/google/fonts/raw/main/ofl/zenkurenaido/OFL.txt"
# The Proxy theme's typeface, Titan One (a chunky rounded display face; Google Fonts, OFL).
titan_url="https://github.com/google/fonts/raw/main/ofl/titanone/TitanOne-Regular.ttf"
titan_licence_url="https://github.com/google/fonts/raw/main/ofl/titanone/OFL.txt"
# The Paper theme's typeface, Fuzzy Bubbles (a bubbly marker handwriting; Google Fonts, OFL).
fuzzy_url="https://github.com/google/fonts/raw/main/ofl/fuzzybubbles/FuzzyBubbles-Regular.ttf"
fuzzy_bold_url="https://github.com/google/fonts/raw/main/ofl/fuzzybubbles/FuzzyBubbles-Bold.ttf"
fuzzy_licence_url="https://github.com/google/fonts/raw/main/ofl/fuzzybubbles/OFL.txt"
# The Doodle theme's typeface, Kalam (a marker handwriting face in Light, Regular and Bold; Google Fonts, OFL).
kalam_url="https://github.com/google/fonts/raw/main/ofl/kalam"

conf="${XDG_CONFIG_HOME:-$HOME/.config}"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
# Ghostty's config: config.ghostty (its name since 1.2, and what it makes itself), or the older plain `config` when only that one is there.
ghostty_conf="$conf/ghostty/config.ghostty"
[ ! -f "$ghostty_conf" ] && [ -f "$conf/ghostty/config" ] && ghostty_conf="$conf/ghostty/config"
dest="$conf/pleamar/shells/vitreus"
autostart="$conf/pleamar/autostart"
fonts="$data/fonts/SpaceGrotesk"
fonts_dot="$data/fonts/Audiowide"
fonts_spacemono="$data/fonts/SpaceMono"
fonts_mochiy="$data/fonts/MochiyPopOne"
fonts_orbitron="$data/fonts/Orbitron"
fonts_kurenaido="$data/fonts/ZenKurenaido"
fonts_titan="$data/fonts/TitanOne"
fonts_fuzzy="$data/fonts/FuzzyBubbles"
fonts_kalam="$data/fonts/Kalam"

# Official-repo packages, then AUR ones: what each is for is in docs/INSTALL.md.
pacman_pkgs="gcc pkgconf wayland wayland-protocols git curl jq python fontconfig socat glib2 file imagemagick cava playerctl networkmanager bluez bluez-utils brightnessctl hypridle libnotify xdg-user-dirs xdg-utils wl-clipboard cliphist awww ffmpeg yt-dlp xdg-desktop-portal-gtk grim slurp wf-recorder power-profiles-daemon pacman-contrib polkit python-gobject python-pillow fastfetch ttf-space-mono-nerd pipewire-audio wireplumber pipewire-pulse pipewire-alsa sound-theme-freedesktop tesseract tesseract-data-eng"
aur_pkgs="iris-colors mpvpaper"
# Debian and Ubuntu: the same list by their names. UNTESTED (written without a Debian machine to try it on), and some of these are
# not in every release (hypridle, cliphist, wf-recorder...): each is looked up and installed on its own, and a missing one is only said.
# Not here, because Debian has no package: awww, mpvpaper, hyprsunset, iris, the Space Mono Nerd Font (listed below for hand install).
apt_pkgs="gcc pkgconf libwayland-dev wayland-protocols git curl jq python3 fontconfig socat libglib2.0-bin file imagemagick cava playerctl network-manager bluez brightnessctl hypridle libnotify-bin xdg-user-dirs xdg-utils wl-clipboard cliphist ffmpeg yt-dlp xdg-desktop-portal-gtk grim slurp wf-recorder power-profiles-daemon polkitd python3-gi python3-pil fastfetch pipewire-bin wireplumber pipewire-pulse pulseaudio-utils sound-theme-freedesktop tesseract-ocr tesseract-ocr-eng"

# Night mode is hyprsunset on Hyprland, and wlsunset everywhere else (niri, pleamar-wm): each is only wanted where its compositor is,
# and wlsunset also where there is no Hyprland at all. A machine with Hyprland and pleamar-wm gets both. (Here `have` is not defined yet.)
# Debian has no hyprsunset package: it is in the hand-install list below.
on_hypr=false
{ command -v Hyprland > /dev/null 2>&1 || command -v hyprland > /dev/null 2>&1; } && on_hypr=true
$on_hypr && pacman_pkgs="$pacman_pkgs hyprsunset"
if command -v niri > /dev/null 2>&1 || command -v pleamar-wm > /dev/null 2>&1 || ! $on_hypr; then
    pacman_pkgs="$pacman_pkgs wlsunset"
    apt_pkgs="$apt_pkgs wlsunset"
fi
# Mail (bin/vitreus-mail: new mail in the Notifications tab) is built with cargo, and its TLS with OpenSSL's headers. Rust is only wanted
# where cargo does not already work: a rustup install has its own, and Arch's `rust` package conflicts with `rustup`.
if ! cargo --version > /dev/null 2>&1; then
    if command -v rustup > /dev/null 2>&1; then
        :   # rustup with no toolchain chosen: `rustup default stable` is what it needs, not a package (said below, at the build)
    else
        pacman_pkgs="$pacman_pkgs rust"
        apt_pkgs="$apt_pkgs cargo"
    fi
fi
# Its passwords go in the keyring through secret-tool, which is libsecret's (without it they are kept in a file only the user can read).
pacman_pkgs="$pacman_pkgs openssl libsecret"
# Peek Run (the game, built with cargo too) plays through ALSA and finds game controllers through udev: their headers.
pacman_pkgs="$pacman_pkgs alsa-lib"
apt_pkgs="$apt_pkgs libasound2-dev libudev-dev"
apt_pkgs="$apt_pkgs libssl-dev libsecret-tools"
# Files: USB drives are mounted and ejected with udisksctl, PDF previews and View's PDF pages are pdftoppm's (poppler) and its marks on them poppler-glib's, "Connect…" mounts network places through gvfs
# (gvfs-smb for Windows shares). Debian also needs bsdtar for archives, and mpv for View's video links (on Arch both come with other packages).
pacman_pkgs="$pacman_pkgs udisks2 poppler poppler-glib python-cairo gvfs gvfs-smb"
apt_pkgs="$apt_pkgs udisks2 poppler-utils gir1.2-poppler-0.18 python3-gi-cairo python3-cairo gvfs-backends libarchive-tools mpv"
# A share's password, with "Remember the password", is kept in the keyring (the Secret Service, where gvfs looks before it asks). Whatever
# already gives one is kept (KWallet, KeePassXC, GNOME Keyring...): gnome-keyring is only added on a machine where nothing does.
if ! grep -qsl '^Name=org\.freedesktop\.secrets' /usr/share/dbus-1/services/*.service && ! { command -v pacman > /dev/null 2>&1 && pacman -Qq gnome-keyring kwallet kwallet5 keepassxc oo7-daemon 2> /dev/null | grep -q .; }; then
    pacman_pkgs="$pacman_pkgs gnome-keyring"
    apt_pkgs="$apt_pkgs gnome-keyring"
fi
# Settings > Display under pleamar-wm changes the monitors at once through wlr-randr (without it, only at the next login).
pacman_pkgs="$pacman_pkgs wlr-randr"
apt_pkgs="$apt_pkgs wlr-randr"
# Sound: pipewire-audio is only PipeWire's audio plugins. Nothing plays without a session manager (wireplumber) to open the card,
# and the shell's volume, mute and output picker are pactl, which needs a PulseAudio server (pipewire-pulse). A system that runs
# PulseAudio itself already has both jobs done, and pipewire-pulse conflicts with it there, so the two are left out.
if command -v pacman > /dev/null 2>&1 && pacman -Qi pulseaudio > /dev/null 2>&1; then
    pacman_pkgs=$(printf '%s\n' $pacman_pkgs | grep -vxE 'wireplumber|pipewire-pulse' | tr '\n' ' ')
fi
if command -v dpkg > /dev/null 2>&1 && dpkg -s pulseaudio > /dev/null 2>&1; then
    apt_pkgs=$(printf '%s\n' $apt_pkgs | grep -vxE 'wireplumber|pipewire-pulse' | tr '\n' ' ')
fi

# sddm/install.sh cuts the login screen's three weights out of the one variable Space Grotesk with fontTools (without it they all look the same).
fonttools_pacman=python-fonttools
fonttools_apt=python3-fonttools

assume_yes=false
dry=false
deps=true
do_autostart=true
do_binds=true
do_wm=true
do_login=true
force=false
refresh=false
trial=false
action=install
for a in "$@"; do
    case "$a" in
        --yes|-y) assume_yes=true ;;
        --dry-run) dry=true ;;
        --no-deps) deps=false ;;
        --no-autostart) do_autostart=false ;;
        --no-binds) do_binds=false ;;
        --no-wm) do_wm=false ;;
        --no-login) do_login=false ;;
        --refresh) refresh=true ;;
        --force) force=true ;;
        --test) trial=true; force=true; do_autostart=false; do_binds=false; do_wm=false; do_login=false ;;
        --stop) action=stop ;;
        --uninstall) action=uninstall ;;
        --help|-h) usage; exit 0 ;;
        *) printf 'vitreus · I do not know "%s" (try --help)\n' "$a" >&2; exit 1 ;;
    esac
done
# The new version's installer, taking over from the one that was here (newer_installer, below): its copy is not needed once it is read.
if [ -n "${VITREUS_RESUMED:-}" ] && [ "$VITREUS_RESUMED" = "$0" ]; then rm -f "$VITREUS_RESUMED"; fi
installlog="${XDG_STATE_HOME:-$HOME/.local/state}/vitreus/install.log"
log() { $dry || printf '%s\n' "$*" >> "$installlog" 2> /dev/null || true; }
# A first install: no copy of Vitreus here, and no data of the shell's yet. (Asked now: files/integrate.sh makes the data folder, and the tour,
# which only a first install is shown, was then never shown to anyone who made Files their file manager.)
first_install=false
[ -d "$data/pleamar/vitreus" ] || first_install=true

# ── how it looks ───────────────────────────────────────────────────────────
# On a terminal: the word VITREUS pinned at the top (everything below scrolls under it, in a scroll region), a bar for the step it is on, and
# Peek, from Peek Run, running back and forth while something is being worked on. Piped, run by Settings (--refresh), or with NO_COLOR or
# VITREUS_PLAIN set: plain "vitreus ·" lines. A terminal too small for the banner gets the colours and marks without it.
esc=$(printf '\033')
color=false
fancy=false
# (No locale set, as on a fresh install's console, is not a terminal without UTF-8: only a locale that names another charset is.)
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) utf=true ;; *.*) utf=false ;; *) utf=true ;; esac
if [ -t 1 ] && $utf && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR:-}" ] && [ -z "${VITREUS_PLAIN:-}" ] && ! $refresh; then color=true; fi
truecolor=false
case "${COLORTERM:-}" in truecolor|24bit) truecolor=true ;; esac
if $color; then
    c0="$esc[0m"; c_b="$esc[1m"; c_dim="$esc[2m"
    c_acc="$esc[38;5;45m"; c_ok="$esc[38;5;114m"; c_warn="$esc[38;5;221m"; c_bad="$esc[38;5;203m"; c_q="$esc[38;5;177m"; c_rule="$esc[38;5;238m"; c_fish="$esc[38;5;215m"
    # The word's colours, one per letter, cyan to violet to pink (24-bit where the terminal says it has it).
    i=0
    if $truecolor; then
        for c in "94;234;255" "72;204;255" "96;165;250" "129;140;248" "167;139;250" "200;130;250" "236;121;220"; do i=$((i + 1)); eval "g$i=\"\$esc[38;2;${c}m\""; done
    else
        for c in 51 45 39 33 63 135 171; do i=$((i + 1)); eval "g$i=\"\$esc[38;5;${c}m\""; done
    fi
    c_end="$esc\\[0m"         # c0, as a pattern for sed
else
    c0=""; c_b=""; c_dim=""; c_acc=""; c_ok=""; c_warn=""; c_bad=""; c_q=""; c_rule=""; c_fish=""
fi

# The word, letter by letter (| between letters, so each takes its own colour).
art1='██╗   ██╗|██╗|████████╗|██████╗ |███████╗|██╗   ██╗|███████╗'
art2='██║   ██║|██║|╚══██╔══╝|██╔══██╗|██╔════╝|██║   ██║|██╔════╝'
art3='██║   ██║|██║|   ██║   |██████╔╝|█████╗  |██║   ██║|███████╗'
art4='╚██╗ ██╔╝|██║|   ██║   |██╔══██╗|██╔══╝  |██║   ██║|╚════██║'
art5=' ╚████╔╝ |██║|   ██║   |██║  ██║|███████╗|╚██████╔╝|███████║'
art6='  ╚═══╝  |╚═╝|   ╚═╝   |╚═╝  ╚═╝|╚══════╝|╚═════╝ |╚══════╝'

# Peek, twice. Ghostty and kitty show real pictures (kitty's graphics protocol), so there she is her own 16 x 15 pixels, scaled down to five rows. Any
# other terminal draws her with characters, two pixels to each (half blocks): a smaller drawing, 12 x 11 in six rows, with the head as tall for its width as the real one.
# Each letter is a colour (see peek_read), a dot is nothing. The heads (@head...) go on the bodies: "@run1 head" is the body run1 under the head `head`.
# She faces right here; the other way is the same picture turned round. One row more than is drawn is her bounce.
peek_art_big() {
    cat <<'PEEK'
@head
....d......d....
...dpd.dd.dpd...
...pwpppppppwp..
...pppplpppppp..
..ppppllpppppp..
..ppppppsppspp..
..pppspssspssp..
..pppsesssesp...
..pppsesssesp...
...pp.sssss.p...
@headhappy
....d......d....
...dpd.dd.dpd...
...pwpppppppwp..
...pppplpppppp..
..ppppllpppppp..
..ppppppsppspp..
..pppspssspssp..
..pppsksssksp...
..pppkskskskp...
...pp.ssrss.p...
@headsad
....d......d....
...dpd.dd.dpd...
...pwpppppppwp..
...pppplpppppp..
..ppppllpppppp..
..ppppppsppspp..
..pppspssspssp..
..pppsssssssp...
..pppkkssskkp...
...pp.sskss.p...
@run1 head
.t...bbwrwb.....
.tt.sbbbrbbs....
..tttnnnnnn.....
.....s....s.....
....rr.....rr...
@run2 head
.....bbwrwb.....
tt...bsbrbb.....
.ttttnnnnnn.....
......s..s......
......rr.rr.....
@run3 head
.....bbwrwb.....
.t...bbsrbb.....
.ttttnnnnnn.....
.......ss.......
.......rrr......
@run4 head
t....bbwrwb.....
tt...bsbrbb.....
.ttttnnnnnn.....
.....s...s......
.....r...rr.....
@stand head
.t...bbwrwb.....
.t..sbbbrbbs....
.ttttnnnnnn.....
......s..s......
......rr.rr.....
@cheer headhappy
.t.s.bbwrwb.s...
.t..bbbbrbbb....
.ttttnnnnnn.....
......s..s......
......rr.rr.....
@sad headsad
.....bbwrwb.....
.....bsrbsb.....
....tnnnnnn.....
...tt.s..s......
.ttt..rr.rr.....
PEEK
}
peek_art() {
    cat <<'PEEK'
@head
...d.....d..
..dpd.d.dpd.
..pwpppppwp.
..pplpppppp.
..ppppsppsp.
..ppsessesp.
..ppsessesp.
..p.sssss.p.
@headhappy
...d.....d..
..dpd.d.dpd.
..pwpppppwp.
..pplpppppp.
..ppppsppsp.
..ppskssksp.
..ppkskksks.
..p.ssrss.p.
@headsad
...d.....d..
..dpd.d.dpd.
..pwpppppwp.
..pplpppppp.
..ppppsppsp.
..ppssssssp.
..ppkksskkp.
..p.sskss.p.
@run1 head
t..sbwrwbs..
tttnnnnnn...
...rr...rr..
@run2 head
t...bwrwb...
.ttnnnnnn...
....rr.rr...
@run3 head
.t..bwrwb...
.ttnnnnnn...
.....rrr....
@run4 head
t...bwrwb...
tttnnnnnn...
....r..rr...
@stand head
.t.sbwrwbs..
.ttnnnnnn...
....rr.rr...
@cheer headhappy
.ts.bwrwb.s.
.ttnnnnnn...
....rr.rr...
@sad headsad
....bwrwb...
..tnnnnnn...
.tt.rr.rr...
PEEK
}
# The awk that reads them: col[letter] is a colour, px[pose, row] a row, cnt[pose] how many rows there are, poses[1..np] their names, in order.
peek_read='
    BEGIN {
        n = split("d 209;72;127 168|p 247;120;166 211|l 255;179;205 218|w 255;255;255 231|s 255;224;207 224|e 194;31;69 161|k 138;36;82 89|b 91;147;199 74|n 52;70;143 61|t 247;120;166 211|r 238;45;71 203", a, "|")
        for (i = 1; i <= n; i++) { split(a[i], b, " "); rgb[b[1]] = b[2]; col[b[1]] = (tc == "true") ? "2;" b[2] : "5;" b[3] }
    }
    /^@head/ { name = substr($1, 2); n = 0; ishead = 1; next }
    /^@/ { name = substr($1, 2); ishead = 0; n = 0; poses[++np] = name; h = $2; for (i = 1; i <= hn[h]; i++) px[name, ++n] = head[h, i]; cnt[name] = n; next }
    length($0) { if (ishead) { head[name, ++n] = $0; hn[name] = n } else { px[name, ++n] = $0; cnt[name] = n } }
    function bounce(    p, k, n, y, blank) {     # the blank row goes under her in the two steps where she is off the ground, over her in the others
        blank = px[poses[1], 1]; gsub(/./, ".", blank)
        for (p = 1; p <= np; p++) {
            k = poses[p]; n = cnt[k] + 1
            if (k == "run2" || k == "run4") px[k, n] = blank
            else { for (y = n - 1; y > 0; y--) px[k, y + 1] = px[k, y]; px[k, 1] = blank }
            cnt[k] = n
        }
    }'
# In characters: shell variables pk_<pose>_<way>_<row>, a string each (way 0 is right, 1 is left), with a blank on either side that wipes where she was.
peek_make() {
    eval "$(peek_art | awk -v tc="$truecolor" "$peek_read"'
        function cell(t, u,    s) {      # the character for a pixel over another
            if (t == "." && u == ".") { s = (cur == "") ? " " : "\033[0m "; cur = ""; return s }
            if (t == ".") s = "0;38;" col[u] "|▄"
            else if (u == ".") s = "0;38;" col[t] "|▀"
            else if (t == u) s = "0;38;" col[t] "|█"
            else s = "0;38;" col[t] ";48;" col[u] "|▀"
            split(s, v, "|")
            if (v[1] == cur) return v[2]
            cur = v[1]
            return "\033[" v[1] "m" v[2]
        }
        END {
            bounce(); q = sprintf("%c", 39)
            for (p = 1; p <= np; p++) for (way = 0; way < 2; way++) for (y = 1; y < cnt[poses[p]]; y += 2) {
                t = px[poses[p], y]; u = px[poses[p], y + 1]; w = length(t); cur = ""; out = " "
                for (x = 1; x <= w; x++) { i = way ? w + 1 - x : x; out = out cell(substr(t, i, 1), substr(u, i, 1)) }
                printf "pk_%s_%d_%d=%s%s\033[0m %s\n", poses[p], way, (y - 1) / 2, q, out, q
            }
        }')"
}
# In pictures: each is sent to the terminal once, under a number of its own (from this run's process, so an older run's in the scrollback stays as it is),
# nine dots to a pixel so that scaling it keeps its edges. A pixel is then always the same 48 letters of base64.
peek_send() {
    peek_art_big | awk -v tc=true -v id="$pk_id" "$peek_read"'
        function b64(v, w, x) { return substr(abc, int(v / 4) + 1, 1) substr(abc, v % 4 * 16 + int(w / 16) + 1, 1) substr(abc, w % 16 * 4 + int(x / 64) + 1, 1) substr(abc, x % 64 + 1, 1) }
        END {
            abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
            for (k in rgb) { split(rgb[k], v, ";"); s = b64(v[1], v[2], v[3]) b64(255, v[1], v[2]) b64(v[3], 255, v[1]) b64(v[2], v[3], 255); dot[k] = s s s }
            s = b64(0, 0, 0) b64(0, 0, 0) b64(0, 0, 0) b64(0, 0, 0); dot["."] = s s s
            bounce()
            for (p = 1; p <= np; p++) for (way = 0; way < 2; way++) {
                w = length(px[poses[p], 1]); lines = 0; total = cnt[poses[p]] * 9; out = ""; first = 1
                for (y = 1; y <= cnt[poses[p]]; y++) {
                    r = ""; for (x = 1; x <= w; x++) r = r dot[substr(px[poses[p], y], way ? w + 1 - x : x, 1)]
                    for (i = 0; i < 9; i++) {
                        out = out r; lines++
                        if (lines % 5 == 0 || lines == total) {       # 4096 letters at most in one piece
                            printf "\033_G%sm=%d;%s\033\\", first ? "a=t,f=32,s=" w * 9 ",v=" total ",i=" id + (p - 1) * 2 + way ",q=2," : "q=2,", lines < total, out
                            out = ""; first = 0
                        }
                    }
                }
            }
        }'
}
pk_pics=false; pk_id=$(($$ * 16)); pk_shown=""
if [ -z "${TMUX:-}" ]; then case "${TERM:-}" in xterm-ghostty|xterm-kitty) pk_pics=true ;; esac; fi
pk_w=12                    # her width, in columns
pk_h=6; ! $pk_pics || pk_h=5      # and her height, in rows
bar_w=54                   # the bar she runs on: as wide as the word over it, the fish at its end included
pk_min=3; pk_max=$((pk_min + bar_w - 5 - pk_w))      # from its start to the fish
pk_x=$pk_min; pk_way=0; pk_t=0; pk_pose=stand

if [ "$action" = uninstall ]; then ui_mode="taking it away"
elif [ "$action" = stop ]; then ui_mode="ending the test"
elif $trial; then ui_mode="trying it out"
elif [ -f "$dest/vitreus.plm" ]; then ui_mode="updating"
else ui_mode="installing"; fi
$dry && ui_mode="dry run"
stage_n=0
stage_total=0
stage_name=""
ui_state=run               # run, done or failed: the colour of the step line
ui_began=$(date +%s)
notes=""                   # every warning of the run, said again at the end: the terminal does not keep what scrolls away under a pinned banner
head_h=0
rows=0; cols=0

term_size() {
    u_sz=$(stty size < /dev/tty 2> /dev/null) || u_sz=""
    rows=${u_sz% *}; cols=${u_sz#* }
    case "$rows$cols" in ''|*[!0-9]*) rows=$(tput lines 2> /dev/null) || rows=0; cols=$(tput cols 2> /dev/null) || cols=0 ;; esac
    case "$rows" in ''|*[!0-9]*) rows=0 ;; esac
    case "$cols" in ''|*[!0-9]*) cols=0 ;; esac
}
repeat() { u_r=""; u_k=0; while [ "$u_k" -lt "$2" ]; do u_r="$u_r$1"; u_k=$((u_k + 1)); done; printf '%s' "$u_r"; }
# 75 -> 1:15
clock() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }
# Where things go: a blank, the word (6), what it is (where the terminal is tall enough for it), Peek (5), the bar she runs on, the step, a rule.
ui_layout() {
    tagline=0; [ "$rows" -lt 28 ] || tagline=1
    pk_top=$((8 + tagline))
    head_h=$((pk_top + pk_h + 2))
}
draw_word() {
    for u_n in 1 2 3 4 5 6; do
        eval "u_row=\$art$u_n"
        u_line=""; u_i=0
        u_old_ifs=$IFS; IFS='|'; set -- $u_row; IFS=$u_old_ifs
        for u_piece in "$@"; do u_i=$((u_i + 1)); eval "u_line=\"\$u_line\$g$u_i\$u_piece\""; done
        printf '%s[2K  %s%s%s\n' "$esc" "$c_b" "$u_line" "$c0"
    done
}
# The bar of the steps done, with a fish at its end: Peek's, once she gets there.
bar() {
    u_bw=$((bar_w - 5)); u_full=0
    [ "$stage_total" -gt 0 ] && [ "$stage_n" -gt 0 ] && u_full=$(((stage_n - 1) * u_bw / stage_total))
    if [ "$ui_state" = done ]; then printf '  %s%s%s' "$c_acc" "$(repeat ━ "$bar_w")" "$c0"; return 0; fi
    printf '  %s%s%s%s%s %s><>%s' "$c_acc" "$(repeat ━ "$u_full")" "$c_rule" "$(repeat ─ $((u_bw - u_full)))" "$c0" "$c_fish" "$c0"
}
# The step line: which it is on, and how many there are.
status_line() {
    case "$ui_state" in
        done)   printf '  %s✓ %s%s' "$c_ok$c_b" "$stage_name" "$c0" ;;
        failed) printf '  %s✗ stopped at: %s%s' "$c_bad$c_b" "$stage_name" "$c0" ;;
        *)
            printf '  '
            [ "$stage_total" = 0 ] || printf '%s%d/%d%s  ' "$c_dim" "$stage_n" "$stage_total" "$c0"
            printf '%s%s%s' "$c_b" "$stage_name" "$c0" ;;
    esac
    [ "$tagline" = 1 ] || printf '  %s·%s  %s' "$c_acc" "$c0" "$ui_mode"
}
banner_status() {
    $fancy || return 0
    printf '%s7%s[%d;1H%s[2K%s\n%s[2K%s%s8' "$esc" "$esc" $((head_h - 2)) "$esc" "$(bar)" "$esc" "$(status_line)" "$esc"
}
draw_banner() {
    printf '%s[H%s[2K\n' "$esc" "$esc"
    draw_word
    [ "$tagline" = 0 ] || printf '%s[2K  %sa glass desktop shell for pleamar%s  %s·%s  %s\n' "$esc" "$c_dim" "$c0" "$c_acc" "$c0" "$ui_mode"
    u_k=0; while [ "$u_k" -lt "$pk_h" ]; do printf '%s[2K\n' "$esc"; u_k=$((u_k + 1)); done
    printf '%s[2K%s\n' "$esc" "$(bar)"
    printf '%s[2K%s\n' "$esc" "$(status_line)"
    printf '%s[2K%s%s%s' "$esc" "$c_rule" "$(repeat ─ "$cols")" "$c0"
    peek_frame "$pk_pose"; printf '%s' "$u_f"
}
# Peek in a pose, where she is: the text that draws her, in u_f. It leaves the cursor beside her. (It does not save it: a terminal has one place to keep
# a cursor, not a pile, and ui_pin is using it when it draws her. Saved twice, the text went on over what was already there.)
peek_frame() {
    pk_pose=$1
    if $pk_pics; then
        case "$1" in run1) u_k=0 ;; run2) u_k=2 ;; run3) u_k=4 ;; run4) u_k=6 ;; stand) u_k=8 ;; cheer) u_k=10 ;; *) u_k=12 ;; esac      # their order in peek_art_big
        u_k=$((pk_id + u_k + pk_way))
        u_f="${esc}[${pk_top};${pk_x}H${esc}_Ga=p,i=$u_k,p=1,r=$pk_h,C=1,q=2$esc\\"
        [ -z "$pk_shown" ] || [ "$pk_shown" = "$u_k" ] || u_f="$u_f${esc}_Ga=d,d=i,i=$pk_shown,p=1,q=2$esc\\"
        pk_shown=$u_k
        return 0
    fi
    u_f=""; u_k=0
    while [ "$u_k" -lt "$pk_h" ]; do
        eval "u_f=\"\$u_f\${esc}[$((pk_top + u_k));$((pk_x - 1))H\$pk_${1}_${pk_way}_$u_k\""
        u_k=$((u_k + 1))
    done
}
# The same, on the screen, with the cursor put back. One write, and shown whole (2026: terminals that know it do not show half a picture).
peek_draw() {
    $fancy || return 0
    peek_frame "$1"
    printf '%s' "${esc}[?2026h${esc}7$u_f${esc}8${esc}[?2026l"
}
# One step of her run: a column on, a new picture every other step, and round at each end.
peek_step() {
    pk_t=$((pk_t + 1))
    if [ "$pk_way" = 0 ]; then pk_x=$((pk_x + 1)); [ "$pk_x" -lt "$pk_max" ] || pk_way=1
    else pk_x=$((pk_x - 1)); [ "$pk_x" -gt "$pk_min" ] || pk_way=0; fi
    peek_draw "run$((pk_t / 2 % 4 + 1))"
}
# Her pictures, made (or sent) the first time there is somewhere to show them.
pk_made=false
peek_ready() {
    $pk_made && return 0
    pk_made=true
    if $pk_pics; then peek_send; else peek_make; fi
}
ui_over=false              # the run has ended: nothing is drawn at the top any more
ui_start() {
    $color || return 0
    term_size
    ui_rows=$rows; ui_cols=$cols
    if [ "$rows" -ge 24 ] && [ "$cols" -ge 60 ]; then
        fancy=true
        ui_layout
        peek_ready
        # Push what is on the screen up into the scrollback, draw the banner, and keep the rest of the run below it.
        u_k=0; while [ "$u_k" -lt "$rows" ]; do printf '\n'; u_k=$((u_k + 1)); done
        ui_pin
        printf '%s[%d;1H' "$esc" $((head_h + 1))
    elif [ "$cols" -ge 60 ]; then
        printf '\n'; draw_word
        printf '\n  %sa glass desktop shell for pleamar%s  %s·%s  %s\n' "$c_dim" "$c0" "$c_acc" "$c0" "$ui_mode"
    else
        printf '\n  %sV I T R E U S%s  %s%s%s\n' "$g1$c_b" "$c0" "$c_dim" "$ui_mode" "$c0"
    fi
}
# The banner, and the scroll region that keeps it: drawn again after anything that may have cleared the screen or let the region go.
ui_pin() {
    $fancy || return 0
    printf '%s7' "$esc"
    draw_banner
    printf '%s[%d;%dr%s8' "$esc" $((head_h + 1)) "$rows" "$esc"
}
# The window changed size: draw the banner again (the terminal may have dropped the scroll region), give it up when it no longer fits, or put it up when
# now it does (a tiling window manager opens a terminal small and then stretches it, by when this has started).
ui_fit() {
    { $color && ! $ui_over; } || return 0
    term_size
    [ "$rows" = "$ui_rows" ] && [ "$cols" = "$ui_cols" ] && return 0
    ui_rows=$rows; ui_cols=$cols
    if [ "$rows" -lt 24 ] || [ "$cols" -lt 60 ]; then
        $fancy || return 0
        [ -z "$pk_shown" ] || printf '%s' "${esc}_Ga=d,d=i,i=$pk_shown,q=2$esc\\"
        pk_shown=""; fancy=false
        printf '%s7%s[r%s8' "$esc" "$esc" "$esc"
        return 0
    fi
    u_old_h=$head_h
    ui_layout
    printf '%s[r' "$esc"
    if $fancy; then
        u_k=$head_h; while [ "$u_k" -lt "$u_old_h" ]; do u_k=$((u_k + 1)); printf '%s[%d;1H%s[2K' "$esc" "$u_k" "$esc"; done
    else
        fancy=true
        peek_ready
        # what is at the top goes up into the scrollback, to make room
        printf '%s[%d;1H' "$esc" "$rows"
        u_k=0; while [ "$u_k" -lt "$head_h" ]; do printf '\n'; u_k=$((u_k + 1)); done
    fi
    ui_pin
    printf '%s[%d;1H' "$esc" "$rows"      # the last row: where the cursor was may be under the banner now
}
# The end of the run: the whole screen scrolls again, the banner stays where it is until the next lines push it up.
ui_end() {
    ui_over=true
    $fancy || return 0
    fancy=false; printf '%s7%s[r%s8' "$esc" "$esc" "$esc"
}

stage() {
    stage_n=$((stage_n + 1)); stage_name=$1
    log "── $1"
    $color || return 0
    ui_fit
    printf '\n  %s▍%s%s%s\n' "$c_acc" "$c_b" "$1" "$c0"
    ui_pin
}
# A line with its mark: $HOME is written ~, and what does not fit goes on under its own text.
marked() {          # MARK COLOUR TEXT
    u_v=$(printf '%s' "$3" | sed "s|$HOME/|~/|g")
    u_w=$((cols - 6))
    if [ "$u_w" -lt 30 ] || [ ${#u_v} -le "$u_w" ]; then printf '  %s%s %s%s%s\n' "$1" "$c0" "$2" "$u_v" "$c0"; return 0; fi
    u_m="$1$c0"
    printf '%s\n' "$u_v" | fold -s -w "$u_w" | while IFS= read -r u_l; do printf '  %s %s%s%s\n' "$u_m" "$2" "$u_l" "$c0"; u_m=" "; done
}
# (`|| true`: --refresh writes to the shell that started it, and that shell may be gone, restarted by the very update: a line that could not be
# written ended the script under `set -e`, half way through an update)
say()  { log "$*"; if $color; then ui_fit; marked "$c_acc•" "" "$*"; else printf 'vitreus · %s\n' "$*" 2> /dev/null || true; fi; }
good() { log "$*"; if $color; then ui_fit; marked "$c_ok✓" "" "$*"; else printf 'vitreus · %s\n' "$*" 2> /dev/null || true; fi; }
warn() {
    log "warning: $*"
    notes="$notes$*
"
    if $color; then ui_fit; marked "$c_warn$c_b!" "$c_warn" "$*" >&2; else { printf 'vitreus · %s\n' "$*" >&2; } 2> /dev/null || true; fi
}
fail() {
    log "FAILED: $*"
    if $color; then
        { printf '\n'; marked "$c_bad$c_b✗" "$c_bad" "$*"; } >&2
        [ -n "$stage_name" ] || stage_name=$ui_mode
        ui_state=failed; banner_status; peek_draw sad
        $dry || printf '    %sthe log: %s%s\n' "$c_dim" "$installlog" "$c0" >&2
    else { printf 'vitreus · %s\n' "$*" >&2; } 2> /dev/null || true; fi
    exit 1
}
ui_done() {
    if $color; then
        ui_fit
        stage_name="done"; ui_state=done
        pk_way=0; pk_x=$((pk_min + bar_w - pk_w)); pk_pose=cheer      # at the end of the bar, where the fish was
        ui_pin
        if $dry; then printf '\n  %s✓ dry run done: nothing was changed%s\n' "$c_ok$c_b" "$c0"
        else printf '\n  %s✓ Vitreus is ready%s  %s%s%s\n' "$c_ok$c_b" "$c0" "$c_dim" "$(clock $(($(date +%s) - ui_began)))" "$c0"; fi
        log "done."
        long_work=true; bell
    else say "done."; fi
}
# The run's warnings again, last of all, where they are still on the screen when it ends.
ui_notes() {
    $color && [ -n "$notes" ] || return 0
    heading "Worth a look"
    printf '%s' "$notes" | while IFS= read -r u_l; do marked "$c_warn$c_b!" "" "$u_l"; done
}
# The questions' look (the asking itself is ask and ask_no, below). Peek stands and waits.
prompt() {
    if $color; then
        ui_fit; peek_draw stand; bell
        printf '%s%s%s%s ' "$(marked "$c_q$c_b?" "" "$1 $2" | sed "\$s/\[[yYnN]\/[yYnN]\]$c_end\$//")" "$c_dim" "$2" "$c0" > /dev/tty
    else printf 'vitreus · %s %s ' "$1" "$2" > /dev/tty; fi
}
# After a long job the person has gone to do something else: the terminal calls them back.
long_work=false
bell() { if $long_work; then printf '\a'; fi; long_work=false; }
# What --dry-run says it would do, dimmed.
would() { if $color; then ui_fit; marked " " "$c_dim" "would $*"; else printf '    would %s\n' "$*"; fi; }
# The list at the end: a label, dimmed, and what it says.
heading() { if $color; then printf '\n  %s%s%s\n' "$c_acc$c_b" "$1" "$c0"; else printf '\n  %s\n' "$1"; fi; }
# On a terminal, $HOME is written ~ and a long line wraps under its own column.
row() {
    if $color; then
        u_v=$(printf '%s' "$2" | sed "s|$HOME/|~/|g")
        u_w=$((${cols:-0} - 27))
        if [ "$u_w" -ge 30 ]; then
            u_first=true
            printf '%s\n' "$u_v" | fold -s -w "$u_w" | while IFS= read -r u_l; do
                if $u_first; then printf '  %s%-22s%s %s\n' "$c_dim" "$1" "$c0" "$u_l"; u_first=false; else printf '  %-22s %s\n' "" "$u_l"; fi
            done
            return 0
        fi
        printf '  %s%-22s%s %s\n' "$c_dim" "$1" "$c0" "$u_v"
    else
        printf '  %-22s %s\n' "$1" "$2"
    fi
}
have() { command -v "$1" > /dev/null 2>&1; }

# ── doing things ───────────────────────────────────────────────────────────
tmpd=$(mktemp -d) || { echo "vitreus · no temporary folder can be made" >&2; exit 1; }
work_pid=""
tty_saved=""
stashed=false
# Every process under one, it included. (One that runs as root through sudo cannot be stopped from here, and pacman should not be: it is waited for.)
kill_tree() { for u_kid in $(pgrep -P "$1" 2> /dev/null); do kill_tree "$u_kid"; done; kill "$1" 2> /dev/null || true; }
# While Peek runs the keyboard is quiet: what is typed is not written over her, and does not answer the next question.
tty_quiet() {
    $color || return 0
    tty_saved=$(stty -g < /dev/tty 2> /dev/null) || tty_saved=""
    [ -z "$tty_saved" ] || stty -echo -icanon min 0 time 0 < /dev/tty 2> /dev/null || true
    printf '%s[?25l' "$esc"
}
tty_back() {
    $color || return 0
    if [ -n "$tty_saved" ]; then
        cat < /dev/tty > /dev/null 2>&1 || true
        stty "$tty_saved" < /dev/tty 2> /dev/null || true
    fi
    tty_saved=""
    printf '%s[?25h' "$esc"
}
leave() {
    u_rc=$?
    trap - EXIT
    trap '' INT TERM HUP
    if [ -n "$work_pid" ]; then kill_tree "$work_pid"; wait "$work_pid" 2> /dev/null || true; fi
    tty_back 2> /dev/null || true
    # stopped in the middle of an update, with the person's own changes set aside for it: they go back
    if $stashed; then git -C "$dest" stash pop --quiet > /dev/null 2>&1 || printf 'vitreus · your changes in %s are kept in git: git -C %s stash pop\n' "$dest" "$dest" >&2; fi
    if [ "$u_rc" = 130 ] && $color; then
        [ -n "$stage_name" ] || stage_name=$ui_mode
        ui_state=failed; banner_status; peek_draw sad
        printf '\r%s[2K\n  %s✗ stopped%s: run it again to go on from here\n' "$esc" "$c_bad$c_b" "$c0" >&2
    fi
    ui_end
    rm -rf "$tmpd"
    [ "$u_rc" -eq 0 ] || log "stopped with status $u_rc"
    exit "$u_rc"
}
trap leave EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# (--refresh goes on to its end when the shell that started it is restarted: see say)
if $refresh; then trap '' HUP PIPE; else trap 'exit 143' HUP; fi

# Do a command, or, with --dry-run, only say it.
run() {
    if $dry; then would "run: $*"; return 0; fi
    if $refresh; then
        # into a file first: nothing a step prints can stop it when nobody is reading any more
        u_rc=0; "$@" > "$tmpd/said" 2>&1 < /dev/null || u_rc=$?
        cat "$tmpd/said" 2> /dev/null || true
    else
        u_rc=0; "$@" || u_rc=$?
    fi
    [ "$u_rc" = 0 ] || log "command failed ($u_rc): $*"
    return "$u_rc"
}
# work "what it is" CMD…: a command that takes a while and asks nothing. What it prints goes into a file; on a terminal its last line is shown beside
# what it is, and Peek runs until it ends. When it fails, the end of what it printed is shown and kept in the install log.
work() {
    u_label=$1; shift
    if $dry; then would "run ($u_label): $*"; return 0; fi
    u_out="$tmpd/out"; : > "$u_out"; rm -f "$tmpd/rc"
    u_began=$(date +%s)
    if ! $color; then
        printf 'vitreus · %s\n' "$u_label" 2> /dev/null || true
        log "$u_label"
        u_rc=0; "$@" > "$u_out" 2>&1 < /dev/null 9>&- || u_rc=$?
    else
        log "$u_label"
        ui_fit
        tty_quiet
        { if "$@" > "$u_out" 2>&1 < /dev/null 9>&-; then echo 0; else echo $?; fi > "$tmpd/rc"; } &
        work_pid=$!
        u_t=0; u_tail_line=""; u_took=0
        while [ ! -s "$tmpd/rc" ] && kill -0 "$work_pid" 2> /dev/null; do
            if [ $((u_t % 8)) = 0 ]; then
                ui_fit
                u_took=$(($(date +%s) - u_began))
                u_room=$((cols - ${#u_label} - 16)); [ "$u_room" -gt 0 ] || u_room=0
                # the last thing it printed: no colours, no control characters, plain letters only (a character cut in half would spoil the line)
                u_tail_line=$(tail -c 600 "$u_out" 2> /dev/null | tr '\r' '\n' | sed "s/$esc\[[0-9;?]*[A-Za-z]//g" | tr -cd '\n\40-\176' | sed '/^ *$/d; s/^ *//' | tail -n 1 | cut -c "1-$((u_room + 1))")
                [ "$u_room" -gt 8 ] || u_tail_line=""
                printf '\r%s[2K    %s  %s%s  %s%s' "$esc" "$u_label" "$c_dim" "$(clock "$u_took")" "$u_tail_line" "$c0"
            fi
            case $((u_t % 10)) in 0) u_s=⠋ ;; 1) u_s=⠙ ;; 2) u_s=⠹ ;; 3) u_s=⠸ ;; 4) u_s=⠼ ;; 5) u_s=⠴ ;; 6) u_s=⠦ ;; 7) u_s=⠧ ;; 8) u_s=⠇ ;; 9) u_s=⠏ ;; esac
            printf '\r  %s%s%s' "$c_acc" "$u_s" "$c0"
            $fancy && peek_step
            u_t=$((u_t + 1))
            sleep 0.08
        done
        wait "$work_pid" 2> /dev/null || true
        work_pid=""
        u_rc=$(cat "$tmpd/rc" 2> /dev/null) || u_rc=1
        u_rc=${u_rc:-1}
        tty_back
        u_took=$(($(date +%s) - u_began))
        $fancy && peek_draw stand
        if [ "$u_rc" = 0 ]; then u_s="$c_ok✓"; else u_s="$c_bad✗"; fi
        printf '\r%s[2K  %s%s %s' "$esc" "$u_s" "$c0" "$u_label"
        [ "$u_took" -lt 3 ] || printf '  %s%s%s' "$c_dim" "$(clock "$u_took")" "$c0"
        printf '\n'
        [ "$u_took" -lt 20 ] || long_work=true
    fi
    [ "$u_rc" = 0 ] && return 0
    log "command failed ($u_rc): $*"
    $dry || tail -n 40 "$u_out" | sed 's/^/    | /' >> "$installlog" 2> /dev/null || true
    if ! $refresh; then tail -n 10 "$u_out" | tr '\r' '\n' | sed "s/$esc\[[0-9;?]*[A-Za-z]//g; s/^/    $c_dim| /; s/\$/$c0/" >&2; fi
    return "$u_rc"
}
# work, and then what it said, line by line (the integrate.sh scripts: what opens in what now, and what did before).
work_told() {
    work "$@" || return 1
    $dry && return 0
    while IFS= read -r u_said; do say "${u_said#vitreus · }"; done < "$tmpd/out"
}
# A command that has the terminal to itself, because it may ask something. The banner is put back after it.
alone() {
    if $dry; then would "run: $*"; return 0; fi
    u_rc=0
    if tty_ok; then "$@" < /dev/tty 9>&- || u_rc=$?; else "$@" < /dev/null 9>&- || u_rc=$?; fi
    ui_pin
    [ "$u_rc" = 0 ] || log "command failed ($u_rc): $*"
    return "$u_rc"
}
# sudo_ready: the password is asked for here, before the work, never in the middle of it. 0: sudo will not ask again for a while.
# 1: it said no. 2: this sudo never remembers (timestamp_timeout=0), so what needs it has to have the terminal.
sudo_ready() {
    have sudo || { warn "sudo is not installed, and this needs it"; return 1; }
    sudo -n true 2> /dev/null && return 0
    if $color; then peek_draw stand; bell; printf '  %s?%s your password, for sudo\n' "$c_q$c_b" "$c0"; fi
    u_rc=0
    if tty_ok; then sudo -v < /dev/tty || u_rc=1; else sudo -v || u_rc=1; fi
    [ "$u_rc" = 0 ] || return 1
    sudo -n true 2> /dev/null || return 2
}
# root_work "what it is" CMD…: work, as root. with_sudo "what it is" CMD…: work, for a command that calls sudo by itself.
root_work() { u_l=$1; shift; with_sudo "$u_l" sudo "$@"; }
with_sudo() {
    if $dry; then would "run ($1): $(shift; printf '%s' "$*")"; return 0; fi
    u_rc=0; sudo_ready || u_rc=$?
    case "$u_rc" in
        0) work "$@" ;;
        2) say "$1"; shift; alone "$@" ;;
        *) return 1 ;;
    esac
}
# sed -i that writes through a link: a config file is often one, into the person's dotfiles, and a plain -i puts a copy in its place.
sedi() { sed -i --follow-symlinks "$@"; }

# ask "question": yes/no, default yes. Reads the keyboard even when the script itself was piped in.
# ask_no "question": the same, default no, for what cannot be undone; with no keyboard (and no --yes) it is a no.
# all_yes: the person said yes to all of it once, at the start (a question whose answer is normally no is still asked).
all_yes=false
tty_ok() { [ -r /dev/tty ] && ( exec < /dev/tty ) 2> /dev/null; }
ask() {
    $refresh && return 1
    $dry && return 0          # a dry run asks nothing: it says what a yes to each would do
    { $assume_yes || $all_yes; } && return 0
    if tty_ok; then
        prompt "$1" "[Y/n]"
        read -r answer < /dev/tty || answer=y
        case "$answer" in [nN]*) return 1 ;; *) return 0 ;; esac
    fi
    warn "no keyboard to ask on: $1 (answering yes; use --yes to skip questions)"
    return 0
}
ask_no() {
    { $refresh || $dry; } && return 1
    $assume_yes && return 0
    if tty_ok; then
        prompt "$1" "[y/N]"
        read -r answer < /dev/tty || answer=n
        case "$answer" in [yY]*) return 0 ;; *) return 1 ;; esac
    fi
    warn "no keyboard to ask on: $1 (answering no; --yes says yes)"
    return 1
}

[ "$(id -u)" -ne 0 ] || fail "run this as yourself, not as root: it installs into your home (and asks for sudo only for packages)"
[ "$(uname -s)" = Linux ] || fail "Vitreus is a Linux (Wayland) shell"

# One run at a time: two at once (an update from Settings, and Build it in Mail) built the same programs over each other and mixed their logs.
if ! $dry; then
    mkdir -p "$(dirname "$installlog")" 2> /dev/null || true
    lock="$(dirname "$installlog")/install.lock"
    if [ "$action" != stop ] && have flock && ( : > "$lock" ) 2> /dev/null; then
        exec 9> "$lock"
        if ! flock -n 9; then
            echo "vitreus · the installer is already running: waiting for it to end" 2> /dev/null || true
            flock -w 1800 9 || fail "the installer that was already running has not ended in half an hour"
        fi
    fi
    # What this run said and what failed, kept short: `vitreus-report` reads it, so a person whose install stopped half way can send it
    # without knowing what to look for.
    {
        if [ -f "$installlog" ]; then tail -n 300 "$installlog" > "$installlog.tmp" && mv "$installlog.tmp" "$installlog"; fi
        printf '\n=== %s · install.sh %s ===\n' "$(date)" "$*" >> "$installlog"
    } 2> /dev/null || true
fi

# The steps the bar counts (an install or update; --no-deps leaves out the four of the packages).
if [ "$action" = install ]; then if $deps; then stage_total=15; else stage_total=11; fi; fi
ui_start

# ── uninstall ──────────────────────────────────────────────────────────────
if [ "$action" = uninstall ]; then
    say "taking Vitreus away"
    if [ -f "$autostart" ] && grep -q 'vitreus.plm' "$autostart"; then
        run sedi '/vitreus\.plm/d' "$autostart"
        say "removed its line from $autostart"
    fi
    # hypridle's config, if it is the link to Vitreus's: it would point into the folder about to go, and leave hypridle with no config. The file
    # it replaced comes back. (Neither was done: a dangling link, and the person's own file left aside.)
    idle_dst="$conf/hypr/hypridle.conf"
    if [ -L "$idle_dst" ] && case "$(readlink -f "$idle_dst" 2> /dev/null)" in "$dest"/*) true ;; *) false ;; esac; then
        run rm -f "$idle_dst"
        if [ -f "$idle_dst.before-vitreus-idle" ]; then run mv "$idle_dst.before-vitreus-idle" "$idle_dst"; say "put your own $idle_dst back"
        else say "removed $idle_dst, which was Vitreus's"; fi
    fi
    # The lock screen, the wallpaper transition and the desktop clock are scenes of their own, each with its line.
    if [ -f "$autostart" ] && grep -q 'vitreus/lockscreen/lockscreen.plm' "$autostart"; then
        run sedi '/vitreus\/lockscreen\/lockscreen\.plm/d' "$autostart"
        say "removed the lock screen's line from $autostart (hypridle and any key binding that lock with it are yours to change)"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/wptrans/wptrans.plm' "$autostart"; then
        run sedi '/vitreus\/wptrans\/wptrans\.plm/d' "$autostart"
        say "removed the wallpaper transition's line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/desktopclock/desktopclock.plm' "$autostart"; then
        run sedi '/vitreus\/desktopclock\/desktopclock\.plm/d' "$autostart"
        say "removed the desktop clock's line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/desktopsysmon/desktopsysmon.plm' "$autostart"; then
        run sedi '/vitreus\/desktopsysmon\/desktopsysmon\.plm/d' "$autostart"
        say "removed the desktop system monitor's line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/cursortrail/cursortrail.plm' "$autostart"; then
        run sedi '/vitreus\/cursortrail\/cursortrail\.plm/d' "$autostart"
        say "removed the UwU cursor trail's line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/desktopcava/desktopcava.plm' "$autostart"; then
        run sedi '/vitreus\/desktopcava\/desktopcava\.plm/d' "$autostart"
        say "removed the desktop audio visualiser's line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/desktopnotes/desktopnotes.plm' "$autostart"; then
        run sedi '/vitreus\/desktopnotes\/desktopnotes\.plm/d' "$autostart"
        say "removed the desktop notes' line from $autostart"
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus/desktopmenu/desktopmenu.plm' "$autostart"; then
        run sedi '/vitreus\/desktopmenu\/desktopmenu\.plm/d' "$autostart"
        say "removed the desktop menu's line from $autostart"
    fi
    hyprlua="$conf/hypr/hyprland.lua"
    if [ -f "$hyprlua" ] && grep -q '^-- >>> vitreus' "$hyprlua"; then
        run sedi '/^-- >>> vitreus/,/^-- <<< vitreus/d' "$hyprlua"
        say "removed Vitreus's lines from $hyprlua (its keys go back to what the rest of the file binds)"
    fi
    nirikdl="$conf/niri/config.kdl"
    if [ -f "$nirikdl" ] && grep -q '^// >>> vitreus' "$nirikdl"; then
        tmp=$(mktemp)
        sed '/^\/\/ >>> vitreus/,/^\/\/ <<< vitreus/d' "$nirikdl" > "$tmp" && run sh -c "cat '$tmp' > '$nirikdl'"
        rm -f "$tmp"
        run rm -f "$conf/niri/niri_vitreus.kdl" "$conf/niri/vitreus.kdl"   # (under `run`: --dry-run really deleted them)
        say "removed Vitreus's lines from $nirikdl"
    fi
    if [ -f "$autostart" ] && grep -q -E '^# >>> vitreus \((pleamar-wm|session)\)' "$autostart"; then
        run sedi -E '/^# >>> vitreus \((pleamar-wm|session)\)/,/^# <<< vitreus/d' "$autostart"
        say "removed its daemon lines from $autostart"
    fi
    # Marea and swaybg, which the pleamar-wm step turned off, are turned back on.
    if [ -f "$autostart" ] && grep -q '  (turned off by Vitreus: it is the bar now)$' "$autostart"; then
        run sedi 's/^# \(.*\)  (turned off by Vitreus: it is the bar now)$/\1/' "$autostart"
        say "turned Marea (and swaybg) back on in $autostart"
    fi
    if [ -f "$autostart" ] && grep -q '^# wm: swaybg' "$autostart"; then
        say "an older install commented out «wm: swaybg» in $autostart without a mark: uncomment it if you want it back"
    fi
    if [ -f "$conf/pleamar/session.conf" ] && grep -q 'Vitreus Files floats' "$conf/pleamar/session.conf"; then
        run sedi -e '/^# Vitreus Files floats rather than tiling/d' -e '/^window app=vitreus\.files float$/d' -e '/^window app=vitreus\.vetris float$/d' -e '/^window app=vitreus\.peekrun float$/d' -e '/^window app=peekrun float$/d' "$conf/pleamar/session.conf"
        say "pleamar-wm no longer floats Files by a rule of ours"
    fi
    for l in "$conf/pleamar/keys.conf" "$conf/pleamar/wm" "$HOME/.local/bin/hyprctl"; do
        case "$(readlink -f "$l" 2> /dev/null)" in "$(readlink -f "$dest")"/*) run rm -f "$l"; say "removed the link $l" ;; esac
    done
    if [ -f /usr/share/wayland-sessions/pleamar-wm.desktop ]; then
        say "pleamar-wm's login-screen entry is left in place; to take it away: sudo sh $dest/pleamar-wm/install-session.sh --remove"
    fi
    if [ -d /usr/share/sddm/themes/vitreus ]; then
        say "the Vitreus login screen is left in place; to take it away (and put the old theme back): sh $dest/sddm/install.sh --remove"
    fi
    # Settings > Network > Skip the VPN: its root part (root-owned copies in /usr/local/lib/vitreus, a path unit, the daemon's service and a
    # NetworkManager hook) would go on running as root with nothing left to switch it off. The root-owned copy takes all of it out, and the
    # rules with it.
    if [ -x /usr/local/lib/vitreus/vitreus-vpn-split ]; then
        if ask "take out the root part of «Skip the VPN» (its services and its rules; needs sudo)?"; then
            root_work "taking out the root part of «Skip the VPN»" /usr/local/lib/vitreus/vitreus-vpn-split root-remove && { $dry || say "took out the root part of «Skip the VPN»"; } || warn "could not: run  sudo /usr/local/lib/vitreus/vitreus-vpn-split root-remove  yourself"
        else
            say "the root part of «Skip the VPN» is left in place, and running; to take it away: sudo /usr/local/lib/vitreus/vitreus-vpn-split root-remove"
        fi
    fi
    if [ -f "$dest/files/integrate.sh" ]; then work_told "taking Files out of your programs" sh "$dest/files/integrate.sh" --remove || true; fi
    if [ -f "$dest/view/integrate.sh" ]; then work_told "taking View out of your programs" sh "$dest/view/integrate.sh" --remove || true; fi
    if [ -f "$dest/vetris/integrate.sh" ]; then work_told "taking Vetris out of your programs" sh "$dest/vetris/integrate.sh" --remove || true; fi
    # Peek Run: the program, its icon and its entry (and an older Vitreus's), and where it was built (its best score, in ~/.local/share/peekrun, is left)
    for f in "$HOME/.local/bin/peekrun" "$HOME/.local/share/applications/peekrun.desktop" "$HOME/.local/share/icons/hicolor/scalable/apps/peekrun.svg" \
        "$data/applications/vitreus-peekrun.desktop" "$data/icons/hicolor/scalable/apps/vitreus-peekrun.svg"; do
        if [ -e "$f" ]; then run rm -f "$f"; fi
    done
    if [ -d "${XDG_CACHE_HOME:-$HOME/.cache}/vitreus-peekrun" ]; then run rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/vitreus-peekrun"; fi
    # Settings > Umbriel: the include in the compositor's config.toml, and the file it names (before the helper that knows them goes).
    if [ -f "$conf/umbriel/configs/vitreus.toml" ] && [ -f "$dest/bin/vitreus-umbriel" ]; then
        run sh "$dest/bin/vitreus-umbriel" drop && say "took Vitreus's settings out of $conf/umbriel/config.toml" || warn "could not take configs/vitreus.toml out of $conf/umbriel/config.toml: do it yourself"
    fi
    # The helpers: every link in ~/.local/bin that points into Vitreus's folder, whatever this version calls them; and the programs built there.
    for l in "$HOME"/.local/bin/*; do
        [ -L "$l" ] || continue
        case "$(readlink "$l")" in "$dest"/*) run rm -f "$l" ;; esac
    done
    for f in vitreus-inhibit vitreus-watch vitreus-wallscan; do
        if [ -f "$HOME/.local/bin/$f" ]; then run rm -f "$HOME/.local/bin/$f"; fi
    done
    # the mail watcher: its service, then the program (its accounts in ~/.config/vitreus-mail are left: they are the user's)
    if [ -f "$conf/systemd/user/vitreus-mail.service" ]; then
        # (`|| true`: with no user session to ask, as over ssh, this ended the uninstall half way)
        if have systemctl; then run systemctl --user disable --now vitreus-mail.service 2> /dev/null || true; fi
        run rm -f "$conf/systemd/user/vitreus-mail.service"
    fi
    if [ -f "$HOME/.local/bin/vitreus-mail" ]; then run rm -f "$HOME/.local/bin/vitreus-mail"; fi
    for f in vitreus-mail-build vitreus-wallscan-build; do      # where they were built: hundreds of megabytes that nothing else uses
        if [ -d "${XDG_CACHE_HOME:-$HOME/.cache}/$f" ]; then run rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/$f"; fi
    done
    # the terminal: the include line in Ghostty's config, and vitfetch's line in the shell's rc files (both marked)
    for gc in "$conf/ghostty/config.ghostty" "$conf/ghostty/config"; do   # both: an older install wrote to the plain one
        [ -f "$gc" ] && grep -q 'vitreus/terminal/ghostty.conf' "$gc" || continue
        run sedi '/^# Vitreus: the terminal look/d; /vitreus\/terminal\/ghostty\.conf/d' "$gc"
        say "took the Vitreus look out of $gc"
    done
    for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$conf/fish/config.fish"; do
        if [ -f "$rc" ] && grep -q '# vitreus: vitfetch' "$rc"; then run sedi '/# vitreus: vitfetch/d' "$rc"; say "took vitfetch out of $rc"; fi
    done
    if [ -L "$conf/hypr/hypr_vitreus.lua" ]; then run rm -f "$conf/hypr/hypr_vitreus.lua"; fi
    run rm -f "$conf/hypr/vitreus_monitors.lua" "$conf/hypr/vitreus_hypr.lua" "$conf/hypr/vitreus_colors.lua"
    if [ -d "$dest" ] && ask_no "delete $dest?"; then run rm -rf "$dest"; fi
    pgrep -f "vitreus-keep $dest/" > /dev/null 2>&1 && say "Vitreus is still on the screen: it is gone when you log out"
    say "left as they were: your data in $data/pleamar/vitreus, the caches in ${XDG_CACHE_HOME:-$HOME/.cache}/pleamar/vitreus"
    say "and .../pleamar/lockscreen, and pleamar and the packages. To remove the data too: rm -rf $data/pleamar/vitreus"
    exit 0
fi

# ── --stop: end a --test and bring the other shell back ───────────────────
trial_file="$data/pleamar/vitreus/test-restore"
if [ "$action" = stop ]; then
    say "stopping Vitreus"
    # (`|| true`: with nothing of Vitreus running, pkill's 1 ended the script under `set -e`, before the other shell was started again)
    run pkill -f "vitreus-keep $dest/" || true
    run pkill -f "pleamar --scene $dest/" || true
    if [ -f "$trial_file" ] && ! $dry; then
        sleep 1
        while IFS= read -r cmd; do
            [ -n "$cmd" ] || continue
            say "starting your other shell again: $cmd"
            setsid sh -c "$cmd" > /dev/null 2>&1 < /dev/null 9>&- &
        done < "$trial_file"
        rm -f "$trial_file"
    else
        say "(no other shell was stopped by --test, so none is started again)"
    fi
    exit 0
fi

# ── this script's own newer version ────────────────────────────────────────
# ./install.sh in a copy that is behind: the steps to do are the new version's, not this one's. So what is new is fetched, nothing of the shell
# is touched yet, and the new version's install.sh carries on from here with the same options. (It was only pulled half way through, and the old
# steps went on over the new files: a helper or a package the new version brought needed the script run twice.)
newer_installer() {
    [ "$action" = install ] && ! $refresh && ! $dry && [ -z "${VITREUS_RESUMED:-}" ] && [ -d "$dest/.git" ] && have git || return 1
    [ "$(readlink -f "$0" 2> /dev/null)" = "$(readlink -f "$dest/install.sh")" ] || return 1
    git -C "$dest" diff --quiet HEAD -- install.sh || return 1          # an installer with your own changes in it is the one you want
    work "looking for a newer version" git -C "$dest" fetch --quiet || return 1
    git -C "$dest" merge-base --is-ancestor HEAD '@{u}' 2> /dev/null || return 1
    ! git -C "$dest" diff --quiet HEAD '@{u}' -- install.sh 2> /dev/null || return 1
    new_self=$(mktemp) || return 1
    git -C "$dest" show '@{u}:install.sh' > "$new_self" 2> /dev/null && sh -n "$new_self" 2> /dev/null && return 0
    rm -f "$new_self"
    return 1
}
if newer_installer; then
    say "the installer itself is newer: going on with that one"
    ui_end
    rm -rf "$tmpd"
    VITREUS_RESUMED="$new_self" exec sh "$new_self" "$@"
fi

# ── another desktop shell ──────────────────────────────────────────────────
# Vitreus is a whole desktop shell, not an add-on: it starts its own bar, notifications, launcher, lock screen and wallpaper, takes SUPER + Space,
# L, B, C, D, E, F, A and TAB (and more: hypr_vitreus.lua), and sets Hyprland's gaps, borders, layout and monitors. Next to another shell the two fight over the same jobs (only one can
# own the notifications, the wallpaper or the polkit agent), so this stops before touching anything. Which shell does not matter: Quickshell is
# running (qs or quickshell) and it has a configuration of any kind in ~/.config/quickshell or the system's XDG_CONFIG_DIRS (/etc/xdg).
# --yes does not skip it, since it is not a question of packages: only --force does. An update of Vitreus itself is not stopped.
stage "looking for another shell"
if [ "$action" = install ] && ! $force && ! $refresh && ! { [ -f "$autostart" ] && grep -q 'vitreus.plm' "$autostart"; }; then
    if pgrep -x qs > /dev/null 2>&1 || pgrep -x quickshell > /dev/null 2>&1; then
        # Any configuration at all (a folder, or a shell.qml directly in it), where Quickshell looks: the user's, then the system's (XDG_CONFIG_DIRS).
        qsdir=""
        for d in "$conf" $(printf '%s' "${XDG_CONFIG_DIRS:-/etc/xdg}" | tr ':' ' '); do
            if [ -n "$(find "$d/quickshell" -mindepth 1 -maxdepth 1 2> /dev/null | head -n 1)" ]; then qsdir="$d/quickshell"; break; fi
        done
        if [ -n "$qsdir" ]; then
            warn "Quickshell is running, and $qsdir has a configuration: another desktop shell is in use"
            warn "Vitreus is a whole shell, not an add-on. Installed next to it, both start at login and fight over the notifications, the wallpaper,"
            warn "the lock screen and the polkit agent; it also takes SUPER + Space, L, B, C, D, E, F, A and TAB from you and sets Hyprland's gaps, borders,"
            warn "layout and monitors. To switch to Vitreus: take the other shell's autostart line out of your hyprland.lua (and its key binds), log out,"
            warn "and run this again. To install anyway: ./install.sh --force"
            if $dry; then
                say "(--dry-run: this is where it would stop)"
            elif ! $assume_yes && tty_ok && ask_no "install Vitreus next to it anyway?"; then
                say "going on, as you said"
            else
                fail "stopped before changing anything. Nothing was installed."
            fi
        fi
    fi
fi

# A first install is asked about once: yes, and it goes on by itself; no, and each step asks. (An update always asks each: a "no" to one of them
# last time must not become a "yes" now.)
if [ "$action" = install ] && $first_install && [ ! -e "$dest" ] && $deps && ! $assume_yes && ! $refresh && ! $trial && ! $dry && tty_ok; then
    say "This installs Vitreus and what it needs: packages (with sudo), pleamar, its fonts, helpers and Peek Run, and:"
    say "  · it starts with the desktop, and its key binds are added to Hyprland's or niri's config (a copy of yours is kept)"
    say "  · Files opens your folders, and View your pictures, videos, music and PDFs"
    say "  · the login screen, and the look of Ghostty and vitfetch in new terminals, where those are installed"
    say "./install.sh --uninstall takes it out again."
    if ask "do all of that now, stopping only for your password? (n: ask me about each)"; then all_yes=true; fi
fi

# SDDM, the login screen, goes in with the packages where the machine has no display manager at all (a fresh install): one that is
# there (GDM, greetd, ly...) is the person's choice and is left alone, as is a machine that logs in on a TTY when told --no-login.
want_sddm=false
if $do_login && ! $refresh && ! command -v sddm > /dev/null 2>&1 && [ ! -e /etc/systemd/system/display-manager.service ] && [ ! -L /etc/systemd/system/display-manager.service ]; then
    want_sddm=true
    pacman_pkgs="$pacman_pkgs sddm"
    apt_pkgs="$apt_pkgs sddm"
fi
if $do_login && ! $refresh && { $want_sddm || have sddm; }; then
    pacman_pkgs="$pacman_pkgs $fonttools_pacman"
    apt_pkgs="$apt_pkgs $fonttools_apt"
fi

# ── 1. packages ────────────────────────────────────────────────────────────
if $deps; then
    stage "the packages"
    if have pacman; then
        # (pacman -T asks whether something provides each: with awww-git or another build installed, asking for the package by its own name tried to
        # install it over that one, and the conflict stopped every other package too)
        missing=""
        for p in $(pacman -T $pacman_pkgs 2> /dev/null || true); do missing="$missing $p"; done
        if [ -n "$missing" ] && $refresh; then
            # Settings reads this line: the update itself needs no sudo, so it only says what is missing.
            printf 'vitreus-missing:%s\n' "$missing" 2> /dev/null || true
        elif [ -n "$missing" ]; then
            say "packages to install:$missing"
            if ask "install them with sudo pacman?"; then
                # a machine that has never fetched pacman's lists knows no package at all
                ls /var/lib/pacman/sync/*.db > /dev/null 2>&1 || root_work "fetching pacman's package lists" pacman -Sy || true
                # One name the repositories do not have stops pacman before it installs any of the others: those are set apart, and said.
                there=""; absent=""
                for p in $missing; do if pacman -Si "$p" > /dev/null 2>&1; then there="$there $p"; else absent="$absent $p"; fi; done
                [ -z "$absent" ] || warn "pacman's repositories have no:$absent (what each is for: docs/INSTALL.md)"
                if [ -n "$there" ]; then
                    n=$(printf '%s\n' $there | wc -l)
                    if ! root_work "installing $n packages" pacman -S --needed --noconfirm $there; then
                        # Most often the lists are older than the mirrors, and the versions they name are gone. Fetching only the lists and installing on top
                        # is a partial upgrade, which Arch does not support: so it is the whole system or nothing, and never without being asked.
                        if ! $dry && ! $assume_yes && tty_ok && ask_no "that is often a system that is behind: update all of it (sudo pacman -Syu) and try again?" \
                            && root_work "updating the system" pacman -Syu --noconfirm && root_work "installing $n packages" pacman -S --needed --noconfirm $there; then :
                        else warn "pacman could not install them all:$there (try  sudo pacman -Syu  and run this again)"; fi
                    fi
                fi
            else
                warn "skipped: parts of Vitreus will stay quiet without them"
            fi
        else
            good "the packages are all there"
        fi
        aur_missing=""
        for p in $(pacman -T $aur_pkgs 2> /dev/null || true); do aur_missing="$aur_missing $p"; done
        if [ -n "$aur_missing" ] && ! $refresh; then
            helper=""
            # (paru shows each recipe in a pager to be read, which nobody could see here)
            have yay && helper="yay --sudoloop"
            [ -z "$helper" ] && have paru && helper="paru --sudoloop --skipreview"
            if [ -n "$helper" ]; then
                say "from the AUR (with ${helper%% *}):$aur_missing"
                if ask "install them?"; then
                    with_sudo "building$aur_missing" $helper -S --needed --noconfirm $aur_missing || warn "${helper%% *} could not build them all:$aur_missing (the shell works without them)"
                fi
            else
                warn "from the AUR, and no helper (yay, paru) was found:$aur_missing"
                for p in $aur_missing; do
                    echo "    git clone https://aur.archlinux.org/$p.git && (cd $p && makepkg -si)"
                done
            fi
        fi
    else
        if have apt-get; then
            # Debian, Ubuntu and relatives (best effort, untested): each package on its own, so one that this release lacks costs only itself.
            apt_has() { dpkg-query -W -f '${Status}\n' "$1" 2> /dev/null | grep -q 'ok installed'; }      # (`dpkg -s` also says yes to one that was removed)
            if ! $refresh; then for p in $apt_pkgs; do apt_has "$p" || { root_work "fetching apt's package lists" apt-get update || true; break; }; done; fi
            apt_missing=""
            apt_absent=""
            for p in $apt_pkgs; do
                apt_has "$p" && continue
                if apt-cache show "$p" > /dev/null 2>&1; then apt_missing="$apt_missing $p"; else apt_absent="$apt_absent $p"; fi
            done
            if [ -n "$apt_missing" ] && $refresh; then
                printf 'vitreus-missing:%s\n' "$apt_missing" 2> /dev/null || true
            elif [ -n "$apt_missing" ]; then
                say "packages to install:$apt_missing"
                if ask "install them with sudo apt?"; then
                    for p in $apt_missing; do
                        root_work "installing $p" env DEBIAN_FRONTEND=noninteractive apt-get install -y "$p" || warn "could not install $p: run  sudo apt install $p  yourself"
                    done
                else
                    warn "skipped: parts of Vitreus will stay quiet without them"
                fi
            else
                good "the packages Debian has are all there"
            fi
            [ -z "$apt_absent" ] || warn "this release has no package for:$apt_absent (the feature each is for will be missing; see the list below)"
        fi
        $refresh || {
        say "Vitreus uses these programs. On a system that is not Arch-based, anything not installed above you add by hand"
        say "(all optional except pleamar, and hyprsunset on Hyprland: each of the others only enables one feature):"
        cat <<'LIST'
    cava            the bass pulse and the equalizer
    playerctl       cover art
    awww            the wallpaper picker
    qt6-multimedia, qt6-multimedia-ffmpeg  a video behind the login screen (Settings > Greeter); without them it shows the video's first frame
    mpvpaper (AUR), ffmpeg  video wallpapers (mp4, webm, mov): mpvpaper plays them, ffmpeg takes the frame the rest of the shell reads; ffmpeg also reads the webcam
    yt-dlp          a video feed as the wallpaper (the link field under the wallpaper picker's cards): it finds the video in a page's link, for
                    ffmpeg's frame and for mpvpaper. A direct m3u8 or rtsp link needs only those two. Debian's package is often too old for
                    sites that change: install it with pipx (pipx install yt-dlp) or take the upstream binary
    iris            theming from the wallpaper (https://aur.archlinux.org/packages/iris-colors)
    imagemagick     wallpaper thumbnails, the launcher's picture previews, Snap's marked-up picture, and the pictures' own pictures in Files
    wl-clipboard    the launcher copying (wl-copy: results, snippets), and Capture copying a screenshot
    polkit, python-gobject  the authentication dialog (Vitreus asks for your password when something wants admin rights)
    SpaceMono Nerd Font              monospaced text: the terminal, the system page, the glass bar's figures
    fastfetch, python-pillow  vitfetch, the fetch (bin/vitfetch: fastfetch reads the system, Pillow draws the picture); View plays, cuts and lists pictures with Pillow too
    pipewire (pw-play), sound-theme-freedesktop  the sounds notifications make
    tesseract       reading the text of a screenshot (Copy text, Ask), on the screenshot card, and in Snap (Copy text, Blur private info)
    grim, slurp     Capture's screenshots (slurp picks the region for a recording; Snap picks a screenshot's)
    jq              Snap finding the focused monitor and its windows (from Hyprland's monitors and clients)
    wf-recorder     Capture's screen recording (slurp picks the region)
    power-profiles-daemon  the power profile in Power (powerprofilesctl)
    cliphist        the launcher's clipboard search (something must run: wl-paste --watch cliphist store)
    xdg-utils       the launcher opening a file or a web search (xdg-open), and Files opening a file
    glib2 (gio)     Files putting things in the Trash and emptying it; file  the kind of file Files shows in Properties
    curl            weather, remote cover art and the launcher's web answers
    NetworkManager  Wi-Fi (nmcli)
    BlueZ           Bluetooth (bluetoothctl)
    brightnessctl   the brightness slider
    hypridle        Caffeine
    hyprsunset      Night mode on Hyprland (REQUIRED there: https://github.com/hyprwm/hyprsunset)
    wlsunset        Night mode on niri, Umbriel and pleamar-wm (https://sr.ht/~kennylevinsen/wlsunset/)
    libnotify       calendar reminders (notify-send)
    xdg-desktop-portal-gtk  the permission prompts for apps' screenshots, screen sharing and camera, and their "choose a file" windows
                    (pleamar-wm hands the portal everything it does not answer itself; Hyprland's and niri's fall back to it too)
    xdg-user-dirs   finding your Pictures folder, and the places in Files' sidebar
    socat           sending the palette and other changes to the lock screen and the desktop widgets, and Hyprland's events
    wireplumber, pipewire-pulse (pactl)  sound itself, the volume slider and the output picker
    wlr-randr       Settings > Display changing the monitors on pleamar-wm and Umbriel
    udisks2         mounting and ejecting USB drives in Files
    gvfs (and its smb part)  network places in Files, Windows shares among them
    libarchive (bsdtar)  archives in Files
    poppler, poppler-glib, python-cairo  PDFs: their previews in Files, and reading and marking them in View
    mpv             videos in View
    libsecret (secret-tool)  keeping the passwords of Mail and of network places in the keyring
    gcc, pkgconf, and the headers of wayland and wayland-protocols  building Caffeine's idle inhibitor
    rust (cargo), and the headers of openssl, alsa-lib and udev  building Mail, the wallpaper reader, the watcher and Peek Run
    python-fonttools  the login screen's font weights
    git, fontconfig
    python (3.11 or newer)  reading the theme files, the font setup of each theme and the font picker (bin/vitreus-themes, bin/vitreus-fonts)
    Audiowide, Mochiy Pop One, Orbitron, Zen Kurenaido, Titan One, Fuzzy Bubbles, Kalam  the typefaces of the Retro, UwU, Cyber, Milkbox, Proxy, Paper and Doodle themes (Space Grotesk's neighbours, installed into ~/.local/share/fonts)
LIST
        }
    fi
    # On Hyprland hyprsunset is not optional: Night mode is driven by it. Without it the shell would have to fall back to a Hyprland
    # screen shader, which makes Hyprland rebuild its buffers on every change and flicker while a panel is open. Without Hyprland it
    # is not used at all, so nothing is said.
    if $on_hypr && ! $dry && ! have hyprsunset; then
        $refresh || fail "hyprsunset is required on Hyprland (it is what Night mode uses) and it is not installed. Install it and run this again: sudo pacman -S hyprsunset (Arch), or your distribution's package (https://github.com/hyprwm/hyprsunset)"
        warn "hyprsunset is not installed: Night mode on Hyprland will not work"
    fi
    # Without it, the portal has nothing to ask permission with: apps cannot take screenshots or share the screen through it, and some
    # (Flatpaks, Firefox set to use portals) open no file picker. The journal says "the screenshot portal requires an access impl".
    if ! $dry && ! [ -f /usr/share/xdg-desktop-portal/portals/gtk.portal ]; then
        warn "xdg-desktop-portal-gtk is not installed: apps' screenshots, screen sharing and file pickers need it (sudo pacman -S xdg-desktop-portal-gtk on Arch, sudo apt install xdg-desktop-portal-gtk on Debian)"
    fi
    # Sound: the packages being there is not the same as it playing. The user services are not always on after an install (a
    # minimal Arch install has PipeWire running and nothing else), so they are switched on here (no sudo), and then pactl is asked.
    if ! $dry && have pactl && ! pactl info > /dev/null 2>&1; then
        if ! $refresh && have systemctl; then
            for u in wireplumber pipewire-pulse; do
                systemctl --user cat "$u.service" > /dev/null 2>&1 && { run systemctl --user enable --now "$u.service" || warn "could not start $u: run  systemctl --user enable --now $u  yourself"; }
            done
            sleep 1
        fi
        pactl info > /dev/null 2>&1 || warn "no sound server answers (pactl info): sound, the volume slider and the output picker will not work. Install wireplumber and pipewire-pulse (sudo pacman -S wireplumber pipewire-pulse pipewire-alsa on Arch), then: systemctl --user enable --now wireplumber pipewire-pulse"
    elif ! $dry && ! have pactl; then
        warn "pactl is not installed: the volume slider and the output picker need it (it comes with pipewire-pulse on Arch, pulseaudio-utils on Debian)"
    fi
    $on_hypr || have niri || have pleamar-wm || have umbriel || warn "no compositor was found (Hyprland, niri, Umbriel or pleamar-wm). Vitreus needs a Wayland compositor with layer-shell, and does not install one"

    # ── 1b. a Vulkan driver for the graphics card ──
    # pleamar draws with Vulkan. Its own installer brings the loader (vulkan-icd-loader), but the driver is the card's own package, which a minimal install does not have: with none,
    # pleamar finds no graphics adapter and the shell does not start, with nothing on screen to say why. So each card found is looked up here, and only a missing driver is said or offered.
    stage "the graphics driver"
    if ! $refresh; then
        gpu_vendors=""
        for v in /sys/class/drm/card[0-9]*/device/vendor; do
            [ -r "$v" ] || continue
            case "$(cat "$v" 2> /dev/null)" in
                0x1002) g=amd ;;
                0x8086) g=intel ;;
                0x10de) g=nvidia ;;
                *) continue ;;
            esac
            case " $gpu_vendors " in *" $g "*) ;; *) gpu_vendors="$gpu_vendors $g" ;; esac
        done
        gpu_any_icd=false
        gpu_missing=""
        for g in $gpu_vendors; do
            case "$g" in
                amd) icd='radeon_icd*.json' ;;
                intel) icd='intel_icd*.json' ;;
                nvidia) icd='nvidia_icd*.json' ;;
            esac
            icd_found=false
            for f in /usr/share/vulkan/icd.d/$icd /etc/vulkan/icd.d/$icd; do
                if [ -e "$f" ]; then icd_found=true; break; fi
            done
            if $icd_found; then gpu_any_icd=true; else gpu_missing="$gpu_missing $g"; fi
        done
        [ -z "$gpu_vendors" ] || [ -n "$gpu_missing" ] || good "a Vulkan driver is there for:$gpu_vendors"
        for g in $gpu_missing; do
            case "$g" in
                amd|intel)
                    if [ "$g" = amd ]; then gpkg=vulkan-radeon; gname=AMD; else gpkg=vulkan-intel; gname=Intel; fi
                    if have pacman; then
                        warn "an $gname graphics card was found with no Vulkan driver ($gpkg): the shell cannot draw without one"
                        if ask "install $gpkg with sudo pacman?"; then
                            root_work "installing $gpkg" pacman -S --needed --noconfirm "$gpkg" || warn "could not install $gpkg: run  sudo pacman -S $gpkg  yourself, then start Vitreus again"
                        else
                            warn "skipped: without $gpkg the shell will not start. Install it with: sudo pacman -S $gpkg"
                        fi
                    elif have apt-get; then
                        warn "an $gname graphics card was found with no Vulkan driver (mesa-vulkan-drivers): the shell cannot draw without one"
                        if ask "install mesa-vulkan-drivers with sudo apt?"; then
                            root_work "installing mesa-vulkan-drivers" env DEBIAN_FRONTEND=noninteractive apt-get install -y mesa-vulkan-drivers || warn "could not install mesa-vulkan-drivers: run  sudo apt install mesa-vulkan-drivers  yourself, then start Vitreus again"
                        else
                            warn "skipped: without mesa-vulkan-drivers the shell will not start. Install it with: sudo apt install mesa-vulkan-drivers"
                        fi
                    else
                        warn "an $gname graphics card was found with no Vulkan driver: install your distribution's Mesa Vulkan driver (Debian, Ubuntu and Fedora: mesa-vulkan-drivers; openSUSE: libvulkan_radeon or libvulkan_intel). Without it the shell will not start."
                    fi
                    ;;
                nvidia)
                    if $gpu_any_icd; then
                        say "an NVIDIA card was found with no Vulkan driver; another card has one, so the shell will draw with that"
                    else
                        warn "an NVIDIA card was found with no Vulkan driver: install NVIDIA's driver for your kernel (Arch: nvidia or nvidia-open, with nvidia-utils). Without it the shell will not start."
                    fi
                    ;;
            esac
        done
    fi

    # ── 2. pleamar ──
    stage "pleamar"
    pleamar_version() { { pleamar --version 2> /dev/null || "$HOME/.local/bin/pleamar" --version 2> /dev/null; } | sed -n 's/^pleamar \([0-9][0-9.]*\).*/\1/p' | head -n 1; }
    # What pleamar is built with, installed before its installer looks for it: it would stop to ask, in the middle of the job. ($1: --alone, without the window manager)
    pleamar_needs() {
        if have pacman; then
            need="git base-devel pkgconf wayland libxkbcommon pam vulkan-icd-loader"
            [ "$1" = --alone ] || need="$need clang libinput seatd mesa xorg-xwayland pipewire openssl"
            have cargo || need="$need rust"
            need=$(pacman -T $need 2> /dev/null | tr '\n' ' ') || true
            [ -z "$need" ] || root_work "installing what pleamar is built with" pacman -S --needed --noconfirm $need || warn "pacman could not install what pleamar is built with: $need"
        elif have apt-get; then
            need="git build-essential pkg-config libwayland-dev libxkbcommon-dev libpam0g-dev libvulkan1"
            [ "$1" = --alone ] || need="$need clang libclang-dev libinput-dev libseat-dev libudev-dev libgbm-dev xwayland libpipewire-0.3-dev libssl-dev"
            have cargo || need="$need cargo"
            root_work "installing what pleamar is built with" env DEBIAN_FRONTEND=noninteractive apt-get install -y $need || warn "apt could not install what pleamar is built with: $need"
        fi
    }
    # pleamar's own installer (or updater), with Peek; on a system whose packages are not known here it has the terminal, to ask for them itself.
    pleamar_build() {
        l=$1; shift
        if have pacman || have apt-get; then work "$l" "$@"; else say "$l"; alone "$@"; fi
    }
    if $refresh; then :  # pleamar is not touched here
    elif have pleamar || [ -x "$HOME/.local/bin/pleamar" ]; then
        pv=$(pleamar_version)
        good "pleamar is installed${pv:+ ($pv)}"
        if $do_wm && ! have pleamar-wm && [ ! -x "$HOME/.local/bin/pleamar-wm" ] && have pleamar-update; then
            say "pleamar-wm, pleamar's window manager, is not installed"
            if ask "install it now? (built from source; Vitreus then also runs as a session at the login screen)"; then
                pleamar_needs ""
                pleamar_build "building pleamar and pleamar-wm" pleamar-update --all || warn "pleamar-update --all failed: run it yourself to get pleamar-wm"
            fi
        fi
        # 0.8.2 is where the video service exists (View plays videos with it); older pleamar stops at View's video element and View does not load.
        pleamar_min="0.8.2"
        if [ -n "$pv" ] && [ "$(printf '%s\n%s\n' "$pleamar_min" "$pv" | sort -V | head -1)" != "$pleamar_min" ]; then
            warn "Vitreus needs pleamar $pleamar_min or newer (this is $pv): older ones fail to load the scene with \"there is nothing called 'motion.reduced'\""
            if have pleamar-update; then
                if ask "update pleamar now? (built from source; a few minutes)"; then
                    if [ -f "$(dirname "$(command -v pleamar-update)")/.pleamar-alone" ]; then pleamar_needs --alone; else pleamar_needs ""; fi
                    if $dry; then would "run: pleamar-update"
                    else
                        pleamar_build "building the new pleamar" pleamar-update || fail "pleamar-update failed (see above); Vitreus needs pleamar $pleamar_min or newer. Run it yourself, then run this again"
                        # Read the version again: a build that ends well can still leave an older pleamar first on the PATH.
                        pv=$(pleamar_version)
                        if [ -z "$pv" ] || [ "$(printf '%s\n%s\n' "$pleamar_min" "$pv" | sort -V | head -1)" != "$pleamar_min" ]; then
                            fail "pleamar is still ${pv:-of an unknown version} after the update; Vitreus needs $pleamar_min or newer. Check which pleamar comes first in your PATH ($(command -v pleamar))"
                        fi
                        good "pleamar is now $pv"
                    fi
                elif ! $dry; then
                    fail "Vitreus needs pleamar $pleamar_min or newer and will not load on $pv. Run pleamar-update, then run this again"
                fi
            else
                fail "Vitreus needs pleamar $pleamar_min or newer (this is $pv) and pleamar-update was not found: reinstall pleamar from https://github.com/k4ditano/pleamar"
            fi
        fi
    else
        say "pleamar, the runtime Vitreus is written for, is not installed"
        if ask "install it now? (it is built from source; the first time takes a few minutes)"; then
            # pleamar's installer brings the window manager (pleamar-wm) and Marea too unless told --alone: ask first.
            pleamar_args=""
            if $do_wm && ! ask "install pleamar-wm, the window manager, as well? (otherwise only pleamar, for Hyprland and other compositors)"; then
                pleamar_args="--alone"
                do_wm=false
            fi
            if $dry; then
                would "fetch $pleamar_installer and run it: sh install.sh $pleamar_args"
            else
                have curl || fail "curl is needed to fetch pleamar's installer"
                # Fetched to a file, not piped into sh: on a pipe pleamar's installer cannot ask, where it has to.
                pleamar_sh="$tmpd/pleamar-install.sh"
                work "fetching pleamar's installer" curl -fsSL -m 120 "$pleamar_installer" -o "$pleamar_sh" || fail "pleamar's installer could not be fetched from $pleamar_installer"
                pleamar_needs "$pleamar_args"
                pleamar_rc=0
                pleamar_build "building pleamar (the first time takes a few minutes)" sh "$pleamar_sh" $pleamar_args || pleamar_rc=$?
                [ "$pleamar_rc" -eq 0 ] || fail "pleamar's installer failed (see above); Vitreus needs it"
                pv=$(pleamar_version)
                if [ -n "$pv" ]; then good "pleamar is installed now ($pv)"
                else warn "pleamar's installer ended, but no pleamar answers: check that ~/.local/bin is in your PATH"
                fi
            fi
        else
            warn "without pleamar Vitreus cannot run. Install it from https://github.com/k4ditano/pleamar"
        fi
    fi

    # niri and pleamar-wm have no night light of their own: Night mode there is wlsunset (it sets the gamma through the compositor).
    # It is in the package lists above; this is for when those were skipped, the release has none, or pleamar-wm came in only now.
    if ! $dry && { have niri || have pleamar-wm; } && ! have wlsunset; then
        if ! $refresh && have pacman && ask "install wlsunset, for Night mode on niri and pleamar-wm?" && root_work "installing wlsunset" pacman -S --needed --noconfirm wlsunset; then :
        else warn "wlsunset is not installed: Night mode on niri and pleamar-wm needs it (sudo pacman -S wlsunset on Arch, sudo apt install wlsunset on Debian)"; fi
    fi

    # ── 3. the fonts ──
    # Not asked for: they go into your home without sudo, and a theme without its typeface draws in the wrong one. (Settings > Update runs this too, with
    # --refresh: a theme added by an update has its typeface. --no-deps skips them.)
    stage "the fonts"
    fonts_known=$(fc-list : family 2> /dev/null) || fonts_known=""
    fonts_new=false
    # Each file into its own name first, and moved into place whole: a download cut short left half a font, which counted as installed from then on.
    font_get() {        # FOLDER FILE URL [FILE URL…]
        d=$1; shift; got=0
        mkdir -p "$d" || return 1
        while [ $# -gt 1 ]; do
            if [ ! -s "$d/$1" ]; then
                if curl -fsSL -m 120 "$2" -o "$d/.$1.part" && mv -f "$d/.$1.part" "$d/$1"; then :
                else rm -f "$d/.$1.part"; [ "$1" = OFL.txt ] || got=1; fi
            fi
            shift 2
        done
        return $got
    }
    font() {            # NAME WHAT-FOR FOLDER FILE URL [FILE URL…]
        fname=$1; ffor=$2; fdir=$3; shift 3
        # There already: from the system, or by an earlier run that got all of its files.
        if printf '%s\n' "$fonts_known" | grep -qi "$fname"; then
            whole=true
            if [ -d "$fdir" ]; then for f in "$@"; do case "$f" in *.ttf) case "$f" in http*) ;; *) [ -s "$fdir/$f" ] || whole=false ;; esac ;; esac; done; fi
            $whole && return 0
        fi
        fonts_new=true
        work "fetching $fname, for $ffor" font_get "$fdir" "$@" || warn "could not download all of $fname: $ffor will be drawn in another font until you run this again"
    }
    font "Space Grotesk" "the shell" "$fonts" "SpaceGrotesk[wght].ttf" "$font_url"
    # ("SpaceMono Nerd Font", from the packages, is a different name, so it is not taken for it)
    font "Space Mono" "the terminal" "$fonts_spacemono" SpaceMono-Regular.ttf "$spacemono_url/SpaceMono-Regular.ttf" SpaceMono-Bold.ttf "$spacemono_url/SpaceMono-Bold.ttf" \
        SpaceMono-Italic.ttf "$spacemono_url/SpaceMono-Italic.ttf" SpaceMono-BoldItalic.ttf "$spacemono_url/SpaceMono-BoldItalic.ttf" OFL.txt "$spacemono_url/OFL.txt"
    # What Settings > Theme draws the shell in on those themes (the font picker can choose any other).
    font "Audiowide" "the Retro theme" "$fonts_dot" Audiowide-Regular.ttf "$dot_url" OFL.txt "$dot_licence_url"
    font "Mochiy Pop One" "the UwU theme" "$fonts_mochiy" MochiyPopOne-Regular.ttf "$mochiy_url"
    font "Orbitron" "the Cyber theme" "$fonts_orbitron" "Orbitron[wght].ttf" "$orbitron_url" OFL.txt "$orbitron_licence_url"
    font "Zen Kurenaido" "the Milkbox theme" "$fonts_kurenaido" ZenKurenaido-Regular.ttf "$kurenaido_url" OFL.txt "$kurenaido_licence_url"
    font "Titan One" "the Proxy theme" "$fonts_titan" TitanOne-Regular.ttf "$titan_url" OFL.txt "$titan_licence_url"
    font "Fuzzy Bubbles" "the Paper theme" "$fonts_fuzzy" FuzzyBubbles-Regular.ttf "$fuzzy_url" FuzzyBubbles-Bold.ttf "$fuzzy_bold_url" OFL.txt "$fuzzy_licence_url"
    font "Kalam" "the Doodle theme" "$fonts_kalam" Kalam-Light.ttf "$kalam_url/Kalam-Light.ttf" Kalam-Regular.ttf "$kalam_url/Kalam-Regular.ttf" \
        Kalam-Bold.ttf "$kalam_url/Kalam-Bold.ttf" OFL.txt "$kalam_url/OFL.txt"
    if ! $fonts_new; then good "the fonts are all there"
    elif ! $dry && have fc-cache; then fc-cache -f "$data/fonts" > /dev/null 2>&1 || true; fi
fi

# ── 4. the shell itself ────────────────────────────────────────────────────
stage "the shell itself"
have git || fail "git is needed to fetch Vitreus"
if $refresh; then
    :  # Settings has pulled already
elif [ -d "$dest/.git" ]; then
    if $dry; then would "run: git -C $dest pull --ff-only (your changes, and the monitors Settings chose, carried across)"; else
        g() { git -C "$dest" -c user.name=vitreus -c user.email=vitreus@localhost "$@"; }
        before=$(g rev-parse HEAD)
        # Settings keeps which monitors show the bar and the lock in the scenes' own `screens:` lines. They are put back to the stock
        # ones for the pull, so that they never stand in its way, and the chosen ones are written again after it.
        bar_sed='/^    surface \{/{s/.*screens: ([^;]*);.*/\1/p;q;}'
        lock_sed='/^        screens: /{s/^        screens: (.*)$/\1/p;q;}'
        set_screens() {
            if [ -n "$1" ] && [ -f "$dest/vitreus.plm" ]; then sed -i -E "/^    surface \{/s/screens: [^;]*;/screens: $1;/" "$dest/vitreus.plm"; fi
            if [ -n "$2" ] && [ -f "$dest/lockscreen/lockscreen.plm" ]; then sed -i -E "/^        screens: /s/screens: .*/screens: $2/" "$dest/lockscreen/lockscreen.plm"; fi
        }
        lock_s=$(sed -n -E "$lock_sed" "$dest/lockscreen/lockscreen.plm" 2> /dev/null || true)
        set_screens "$(g show HEAD:vitreus.plm 2> /dev/null | sed -n -E "$bar_sed")" "$(g show HEAD:lockscreen/lockscreen.plm 2> /dev/null | sed -n -E "$lock_sed")"
        # wm-palette.plm was tracked once and is git-ignored now (Vitreus writes it): kept aside, so the pull that takes it out of git
        # does not take it off the disk, or trip over the colours Vitreus wrote into it.
        wmpal=""
        if g ls-files --error-unmatch wm-palette.plm > /dev/null 2>&1; then
            wmpal=$(mktemp)
            cp "$dest/wm-palette.plm" "$wmpal"
            g checkout --quiet -- wm-palette.plm
        fi
        # Anything else of yours (a tuned pleamar-wm scene or keys.conf, which are linked here, or your own edits) is set aside for
        # the pull and put back on top of it. If it no longer fits the new version, nothing is updated and your changes stay.
        # The add-ons that live in their own repositories were replaced by their newest release the last time: back to what git has, so
        # that they are not "your changes" and never stand in the pull's way (they are fetched again after it).
        "$dest/bin/vitreus-sync-addons" restore 2> /dev/null || true
        held=false
        if ! { g diff --quiet && g diff --cached --quiet; }; then
            g stash push --quiet -m "install.sh: your changes, set aside for an update" && stashed=true
        fi
        pulled=true
        work "fetching what is new" g pull --ff-only --quiet || { pulled=false; warn "could not bring $dest up to date: it is left as it was"; }
        popped=true
        if $stashed; then g stash pop --quiet > /dev/null 2>&1 || popped=false; stashed=false; fi
        if ! $popped; then
            warn "your changes in $dest do not fit the new version: it is left as it was, with your changes"
            held=true
            g reset --quiet --hard "$before"
            g stash pop --quiet || warn "your changes are kept in git's stash: git -C $dest stash list"
        fi
        # (Not the bar's: it runs one copy per monitor, `screens: each`, and the chosen monitor is in bar.json. A line from before that names
        # one monitor, written into the new file, leaves out the per-monitor `$screen` and the scene does not load.)
        set_screens "" "$lock_s"
        if [ -n "$wmpal" ]; then
            cp "$wmpal" "$dest/wm-palette.plm"
            rm -f "$wmpal"
        fi
        after=$(g rev-parse HEAD)
        if [ "$before" != "$after" ]; then
            say "new since last time:"
            g log --no-decorate --format="    ${c_acc}%h${c0} %s" "$before..$after" | head -20
        elif $pulled && ! $held; then
            good "Vitreus is up to date"
        fi
    fi
elif [ -e "$dest" ]; then
    fail "$dest exists and is not a copy of Vitreus: move it away and run this again"
else
    run mkdir -p "$(dirname "$dest")"
    work "fetching Vitreus" git clone --progress --depth 1 "$repo" "$dest" || fail "Vitreus could not be fetched from $repo: check the network, and run this again"
    good "Vitreus is in $dest"
fi
# A first install is shown the tour (tour/) at its first start: the note it reads, which it clears. An update never shows it. (Written here, so that an
# install stopped half way and run again still has it.)
if $first_install && ! $dry && ! $refresh; then
    mkdir -p "$data/pleamar/vitreus"
    printf '{"pending": true}\n' > "$data/pleamar/vitreus/tour.json"
fi

# ── 4b. the add-ons that live in their own repositories ────────────────────
# addons/bundled.toml pins each one, and the pin is what the copy in git holds. Here the newest release of each is fetched instead (BUNDLING.md),
# so a new install starts on what the author last published. Offline, or with no release, the pinned copy stays.
stage "bundled add-ons"
if $dry; then would "run: bin/vitreus-sync-addons latest (each bundled add-on's newest release)"
elif have python3 && [ -x "$dest/bin/vitreus-sync-addons" ]; then
    work "fetching the add-ons' newest releases" "$dest/bin/vitreus-sync-addons" latest || warn "some add-ons stayed on the release pinned in addons/bundled.toml"
else
    warn "python3 is needed to fetch the add-ons' newest releases: the pinned ones are used"
fi

# ── 5. the palettes ────────────────────────────────────────────────────────
# Vitreus rewrites both from your wallpaper, so git ignores them: the stock ones are the `.default` copies. palette.plm is the lock
# screen's, wm-palette.plm pleamar-wm's (its window borders).
stage "the palettes"
for pal in palette wm-palette; do
    if [ -f "$dest/$pal.plm" ]; then
        good "$pal.plm is there (Vitreus rewrites it from your wallpaper)"
    elif [ -f "$dest/$pal.default.plm" ] || $dry; then
        say "making $pal.plm from the stock colours"
        run cp "$dest/$pal.default.plm" "$dest/$pal.plm"
    fi
done

# ── the launcher's helper ──────────────────────────────────────────────────
# Clipboard pictures cannot go through the logic (its command output is text), so a small script does the piping.
# It is linked into ~/.local/bin, where pleamar looks for programs.
stage "the helpers"
if [ -x "$dest/bin/vitreus-clipimg" ] || $dry; then
    run mkdir -p "$HOME/.local/bin"
    #   clipimg       clipboard pictures, for the launcher               polkit-agent  the authentication dialog's agent, which the shell starts by itself (only one can
    #   sysmon        Settings > System monitor's numbers                              hold a session: if another is running it keeps answering, and this one says so and ends)
    #   xfer          the status panel: downloads, the system's updates  nettraf       Settings > Network: what is going through the connection
    #   battery       the battery card: health, charge mode, limits      greeter       Settings > Greeter: the login screen's picture or video, and its clock
    #   vpn-split     sites and apps that skip the VPN                   term          the Desk's terminal
    #   files, view   the two programs                                   keep          runs each scene of the autostart, and starts it again when it stops (a monitor's wake)
    #   themes, palettes  the shell reads those files through them       zen           Settings > Theme > Zen Browser
    #   wallhaven     Settings > Wallpaper > Wallhaven                   edit          opens a file in the person's editor (add-ons' settings gears)
    #   addons, sync-addons  the add-ons                                 feedfetch     the News & Weather add-on's feeds
    #   calsync       the calendars of Settings > Network > Calendars    ocr           the text in a picture, in the person's languages
    #   lyrics        the player's side B                                umbriel       Settings > Umbriel
    #   tvremote, eq  the TV Remote and Equalizer add-ons                report        one text file for a problem report, with the shell running or not
    #   btnwait       a desktop widget carried to another monitor hears the mouse button come up through it (the compositor stops telling it at the edge)
    #   vitfetch      the fetch: a pixel-art picture with the system's details over it
    linked=0
    for h in vitreus-clipimg vitreus-polkit-agent vitreus-sysmon vitreus-xfer vitreus-nettraf vitreus-battery vitreus-greeter vitreus-vpn-split vitreus-term \
        vitreus-files vitreus-view vitreus-keep vitreus-themes vitreus-palettes vitreus-zen vitreus-wallhaven vitreus-edit vitreus-addons vitreus-sync-addons \
        vitreus-feedfetch vitreus-calsync vitreus-ocr vitreus-lyrics vitreus-umbriel vitreus-tvremote vitreus-eq vitreus-report vitreus-btnwait vitfetch; do
        [ -x "$dest/bin/$h" ] || continue
        if $dry || ln -sf "$dest/bin/$h" "$HOME/.local/bin/$h"; then linked=$((linked + 1)); else warn "could not link $h into ~/.local/bin"; fi
    done
    if $dry; then would "link the programs in $dest/bin into $HOME/.local/bin"; else good "$linked helpers are in ~/.local/bin"; fi
    # Files among the desktop's programs: its icon and its entry always, and, when asked, the file manager (folders open in it, and «Show in folder» in other programs answer with it): files/integrate.sh
    # (--uninstall and `sh files/integrate.sh --remove` take it away and put the old folder opener back). Not on a trial next to another shell, and not on --refresh, which asks nothing.
    if [ -f "$dest/files/integrate.sh" ]; then
        files_flag=--no-set
        if ! $trial && ! $refresh && ask "make Files the file manager (folders open in it, and «Show in folder» in other programs)?"; then files_flag=--set; fi
        work_told "putting Files among your programs" sh "$dest/files/integrate.sh" $files_flag || warn "could not: run  sh $dest/files/integrate.sh  yourself"
    fi
    # View among the desktop's programs: its icon and its entry always («Open with» lists it), and, when asked, what opens pictures: view/integrate.sh (it keeps what
    # opened each kind of picture before; --uninstall and `sh view/integrate.sh --remove` put that back). Not on a trial next to another shell, and not on --refresh.
    if [ -f "$dest/view/integrate.sh" ]; then
        view_flag=--no-set
        if ! $trial && ! $refresh && ask "make View what opens pictures, videos and music?"; then view_flag=--set; fi
        if ! $trial && ! $refresh && ask "make View what opens PDFs?"; then view_flag="$view_flag --set-pdf"; fi
        work_told "putting View among your programs" sh "$dest/view/integrate.sh" $view_flag || warn "could not: run  sh $dest/view/integrate.sh  yourself"
    fi
    # Vetris, the game, among the desktop's programs: its icon and its entry, so the launcher lists it (vetris/integrate.sh; --uninstall takes them away).
    if [ -f "$dest/vetris/integrate.sh" ]; then
        work "putting Vetris among your programs" sh "$dest/vetris/integrate.sh" || warn "could not: run  sh $dest/vetris/integrate.sh  yourself"
    fi
    # and Peek Run, the other one: a program of its own (Rust), kept in its own repository ($peekrun_repo). Its newest release (the newest v* tag; its
    # main branch while it has none) is fetched into the cache and built there by its own install.sh, which puts the program in ~/.local/bin with its
    # icon and its entry among the desktop's programs. Nothing is built again while the release is the one already built; a build that fails leaves
    # the game that is there.
    peek_cache="${XDG_CACHE_HOME:-$HOME/.cache}/vitreus-peekrun"
    # (what an older Vitreus listed: the scene it came with)
    for f in "$data/applications/vitreus-peekrun.desktop" "$data/icons/hicolor/scalable/apps/vitreus-peekrun.svg"; do
        if [ -e "$f" ]; then run rm -f "$f"; fi
    done
    if $dry; then
        would "fetch Peek Run ($peekrun_repo) and build it into $HOME/.local/bin (with cargo)"
    elif ! cargo --version > /dev/null 2>&1; then
        if command -v rustup > /dev/null 2>&1; then
            warn "Peek Run not built: rustup has no Rust chosen (rustup default stable, then run this again)"
        else
            warn "Peek Run not built: it needs cargo (the rust package)"
        fi
    else
        mkdir -p "$peek_cache"
        peek_tag=$(git ls-remote --tags --refs --sort=-v:refname "$peekrun_repo" 'v*' 2> /dev/null | head -n 1 | sed 's|.*refs/tags/||')
        rm -rf "$peek_cache/src.new"
        if work "fetching Peek Run" git clone --quiet --depth 1 ${peek_tag:+--branch "$peek_tag"} "$peekrun_repo" "$peek_cache/src.new"; then
            peek_rev=$(git -C "$peek_cache/src.new" rev-parse HEAD 2> /dev/null)
            if [ -x "$HOME/.local/bin/peekrun" ] && [ -n "$peek_rev" ] && [ "$peek_rev" = "$(cat "$peek_cache/built" 2> /dev/null)" ]; then
                rm -rf "$peek_cache/src.new"
                good "Peek Run is up to date${peek_tag:+ ($peek_tag)}"
            else
                rm -rf "$peek_cache/src" && mv "$peek_cache/src.new" "$peek_cache/src"
                if work "building Peek Run${peek_tag:+ $peek_tag}" env CARGO_TARGET_DIR="$peek_cache/target" PREFIX="$HOME/.local" sh "$peek_cache/src/install.sh"; then
                    printf '%s\n' "$peek_rev" > "$peek_cache/built"
                else
                    warn "Peek Run did not build (see $installlog): the game is not installed, or stays as it was"
                fi
            fi
        else
            rm -rf "$peek_cache/src.new"
            warn "Peek Run could not be fetched from $peekrun_repo: the game is not installed, or stays as it was"
        fi
    fi
    # Caffeine's idle inhibitor (a few lines of C: the compositor's own idle timer, pleamar-wm's, only listens to a Wayland client). Built here.
    if [ -f "$dest/bin/vitreus-inhibit.c" ]; then
        if $dry; then
            would "build: vitreus-inhibit into $HOME/.local/bin"
        elif command -v gcc > /dev/null 2>&1 && command -v wayland-scanner > /dev/null 2>&1 && pkg-config --exists wayland-client 2> /dev/null; then
            inhibit_tmp="$tmpd/inhibit"
            inhibit_build() {
                proto=/usr/share/wayland-protocols/unstable/idle-inhibit/idle-inhibit-unstable-v1.xml
                mkdir -p "$inhibit_tmp" \
                    && wayland-scanner client-header "$proto" "$inhibit_tmp/idle-inhibit.h" \
                    && wayland-scanner private-code "$proto" "$inhibit_tmp/idle-inhibit.c" \
                    && gcc -O2 -I"$inhibit_tmp" -o "$inhibit_tmp/vitreus-inhibit" "$dest/bin/vitreus-inhibit.c" "$inhibit_tmp/idle-inhibit.c" $(pkg-config --cflags --libs wayland-client) \
                    && mv -f "$inhibit_tmp/vitreus-inhibit" "$HOME/.local/bin/vitreus-inhibit"      # (moved, not written over: gcc cannot write to one that is running)
            }
            work "building vitreus-inhibit" inhibit_build || warn "vitreus-inhibit did not build: Caffeine will not keep pleamar-wm's screens on"
        else
            warn "vitreus-inhibit not built (needs gcc, wayland-scanner and the wayland headers): Caffeine will not keep pleamar-wm's screens on"
        fi
    fi
    # The watcher (one file of Rust, nothing but its own library): it stays running and tells the shell what changed, instead of the shell
    # starting a command twice a second to ask. Built here, to a file beside it first so a running one is replaced whole. Without it the
    # shell asks on its timers, as it did before.
    if [ -f "$dest/bin/vitreus-watch.rs" ]; then
        if $dry; then
            would "build: vitreus-watch into $HOME/.local/bin"
        elif command -v rustc > /dev/null 2>&1; then
            if work "building vitreus-watch" rustc -O --edition 2021 -o "$HOME/.local/bin/vitreus-watch.new" "$dest/bin/vitreus-watch.rs" \
                && mv -f "$HOME/.local/bin/vitreus-watch.new" "$HOME/.local/bin/vitreus-watch"; then
                :
            else
                rm -f "$HOME/.local/bin/vitreus-watch.new"
                warn "vitreus-watch did not build: the shell asks about the workspaces and the cameras on a timer instead"
            fi
        else
            warn "vitreus-watch not built (needs rustc): the shell asks about the workspaces and the cameras on a timer instead"
        fi
    fi
    # The mail watcher (bin/vitreus-mail, a Cargo crate: IMAP, TLS and D-Bus are libraries): new mail as notifications in the Notifications tab,
    # with Open, Mark read, Archive and Delete. Built with cargo when it is there (its crates are fetched the first time), into the cache, then
    # put beside the others whole. Its user service is installed but only switched on once an account exists (`vitreus-mail add`, which says
    # how): with none it would have nothing to do. An update restarts a running one, so it runs the new build.
    if [ -f "$dest/bin/vitreus-mail/Cargo.toml" ]; then
        mail_build="${XDG_CACHE_HOME:-$HOME/.cache}/vitreus-mail-build"
        if $dry; then
            would "build: vitreus-mail into $HOME/.local/bin (with cargo), and its user service"
        elif cargo --version > /dev/null 2>&1; then
            if work "building vitreus-mail" cargo build --release --locked --manifest-path "$dest/bin/vitreus-mail/Cargo.toml" --target-dir "$mail_build" \
                && cp -f "$mail_build/release/vitreus-mail" "$HOME/.local/bin/vitreus-mail.new" \
                && mv -f "$HOME/.local/bin/vitreus-mail.new" "$HOME/.local/bin/vitreus-mail"; then
                if have systemctl; then
                    mkdir -p "$conf/systemd/user"
                    cp -f "$dest/bin/vitreus-mail/vitreus-mail.service" "$conf/systemd/user/vitreus-mail.service"
                    systemctl --user daemon-reload 2> /dev/null || true
                    if [ -f "$conf/vitreus-mail/accounts.toml" ]; then
                        systemctl --user enable vitreus-mail.service > /dev/null 2>&1 || true
                        systemctl --user try-restart vitreus-mail.service 2> /dev/null || systemctl --user start vitreus-mail.service 2> /dev/null || true
                    fi
                fi
            else
                rm -f "$HOME/.local/bin/vitreus-mail.new"
                warn "vitreus-mail did not build (see $installlog): new mail will not show in the Notifications tab"
            fi
        else
            if command -v rustup > /dev/null 2>&1; then
                warn "vitreus-mail not built: rustup has no Rust chosen (rustup default stable, then run this again); new mail will not show in the Notifications tab"
            else
                warn "vitreus-mail not built (needs cargo): new mail will not show in the Notifications tab"
            fi
        fi
    fi
    # The wallpapers' reader (bin/vitreus-wallscan, a Cargo crate: the decoders are libraries): the picker's hexagons and every wallpaper's colours
    # from one program, instead of two ImageMagicks a wallpaper. Built as the mail watcher is; without it the shell asks ImageMagick, as it did before.
    if [ -f "$dest/bin/vitreus-wallscan/Cargo.toml" ]; then
        scan_build="${XDG_CACHE_HOME:-$HOME/.cache}/vitreus-wallscan-build"
        if $dry; then
            would "build: vitreus-wallscan into $HOME/.local/bin (with cargo)"
        elif cargo --version > /dev/null 2>&1; then
            if work "building vitreus-wallscan" cargo build --release --locked --manifest-path "$dest/bin/vitreus-wallscan/Cargo.toml" --target-dir "$scan_build" \
                && cp -f "$scan_build/release/vitreus-wallscan" "$HOME/.local/bin/vitreus-wallscan.new" \
                && mv -f "$HOME/.local/bin/vitreus-wallscan.new" "$HOME/.local/bin/vitreus-wallscan"; then
                :
            else
                rm -f "$HOME/.local/bin/vitreus-wallscan.new"
                warn "vitreus-wallscan did not build (see $installlog): the wallpapers are read with ImageMagick, more slowly"
            fi
        else
            warn "vitreus-wallscan not built (needs cargo): the wallpapers are read with ImageMagick, more slowly"
        fi
    fi
    case ":$user_path:" in *":$HOME/.local/bin:"*) ;; *) warn "$HOME/.local/bin is not in your PATH: the commands (pleamar, vitreus-report, vitfetch) are only found there. Add it in your shell's start-up file" ;; esac
# Hyprland does not read ~/.bashrc: if ~/.local/bin is only added there, its binds and exec-once lines never find
# `pleamar`. hypr_vitreus.lua adds it to PATH itself; whatever you start from hyprland.lua has to do the same.
fi

# ── 6. Hyprland key binds ──────────────────────────────────────────────────
# hypr_vitreus.lua (SUPER + Space launcher, SUPER + SHIFT + Space Settings, SUPER + L lock...) is linked into ~/.config/hypr and loaded from hyprland.lua
# at its end. Settings > Display and > Hyprland keep what you choose in vitreus_monitors.lua and
# vitreus_hypr.lua, loaded the same way (they do not exist until something is kept, hence pcall); so does vitreus_colors.lua, the
# window border colours Iris sets.
stage "the key binds"
hyprdir="$conf/hypr"
hyprlua="$hyprdir/hyprland.lua"
# The line that starts the shell on Hyprland: pleamar runs ~/.config/pleamar/autostart (vitreus.plm and the daemons). Hyprland's PATH,
# from a display manager, has no ~/.local/bin, so it is put in front.
hypr_autostart='hl.on("hyprland.start", function () hl.exec_cmd("PATH=\"$HOME/.local/bin:$PATH\" pleamar --autostart") end)'
if $do_binds; then
    # A Hyprland that has never been logged in to has no hyprland.lua yet: it writes its stock one on the first login. Without one here,
    # the shell would never be started on Hyprland, so the stock one is put in place now (what Hyprland would have written) and the
    # lines go into it. A hyprland.conf of the person's own is left alone.
    if [ ! -f "$hyprlua" ] && [ ! -f "$hyprdir/hyprland.conf" ] && { have Hyprland || have hyprland; }; then
        stock=""
        for f in /usr/share/hypr/hyprland.lua /usr/local/share/hypr/hyprland.lua; do [ -f "$f" ] && { stock="$f"; break; }; done
        if [ -n "$stock" ]; then
            run mkdir -p "$hyprdir"
            run cp "$stock" "$hyprlua"
            $dry || say "no $hyprlua yet (Hyprland writes it on the first login): made it from the stock one, $stock"
        else
            warn "Hyprland is installed but there is no $hyprlua, and no stock one to start it from: log in to Hyprland once, then run this again, or Vitreus will not start on Hyprland"
        fi
    fi
    if [ ! -f "$hyprlua" ]; then
        if [ -f "$hyprdir/hyprland.conf" ]; then
            warn "Hyprland reads $hyprdir/hyprland.conf, which this does not edit: add  exec-once = ~/.local/bin/pleamar --autostart  to it, or Vitreus will not start on Hyprland"
        elif ! $dry; then
            say "no $hyprlua, so no key binds set up (hyprland.conf users: bind a key to  pleamar --say vitreus \"emit settings_toggle\" )"
        fi
    elif grep -q 'hypr_vitreus' "$hyprlua"; then
        good "hyprland.lua already loads hypr_vitreus.lua"
        run ln -sf "$dest/hypr_vitreus.lua" "$hyprdir/hypr_vitreus.lua"
        # An install from before a file existed never loaded it (vitreus_colors.lua keeps the room the left bar takes; without
        # it, every reload of the config gives the gaps back): add what is missing, inside the block if it is there.
        # An install from before the shell was started from here never started it at all on Hyprland: that line too.
        for mod in autostart vitreus_monitors vitreus_hypr vitreus_colors; do
            if [ "$mod" = autostart ]; then
                grep -q 'pleamar --autostart' "$hyprlua" && continue
                line="$hypr_autostart"
            else
                grep -q "$mod" "$hyprlua" && continue
                line="pcall(require, \"$mod\")"
            fi
            if $dry; then
                would "add $line to $hyprlua"
            else
                if grep -q '^-- <<< vitreus' "$hyprlua"; then
                    tmp=$(mktemp)
                    # through the environment, not -v: awk -v reads backslashes as escapes, and the autostart line has \" in it
                    l="$line" awk '/^-- <<< vitreus/ { print ENVIRON["l"] } { print }' "$hyprlua" > "$tmp" && cat "$tmp" > "$hyprlua"
                    rm -f "$tmp"
                else
                    printf '%s\n' "$line" >> "$hyprlua"
                fi
                say "added $line to $hyprlua"
            fi
        done
    # (the question named two keys, and the file takes about twenty, SUPER + C, Hyprland's own "close window", among them: all are listed first)
    elif say "Vitreus's key binds take these keys (each one's line is in $dest/hypr_vitreus.lua):" && \
         { sed -n 's/^hl\.bind("\([^"]*\)".*/\1/p' "$dest/hypr_vitreus.lua" 2> /dev/null | awk '{ s = (l == "" ? "" : l ", ") $0; if (length(s) > 90) { print "    " l ","; l = $0 } else l = s } END { if (l != "") print "    " l }'; true; } && \
         ask "load them from $hyprlua?"; then
        run ln -sf "$dest/hypr_vitreus.lua" "$hyprdir/hypr_vitreus.lua"
        if $dry; then
            would "back up $hyprlua and add the line that starts the shell and four pcall(require, ...) lines to its end"
        else
            cp "$hyprlua" "$hyprlua.before-vitreus"
            {
                echo ""
                echo "-- >>> vitreus (added by its installer; ./install.sh --uninstall takes it out)"
                grep -q 'pleamar --autostart' "$hyprlua" || printf '%s\n' "$hypr_autostart"
                echo 'pcall(require, "hypr_vitreus")'
                grep -q 'vitreus_monitors' "$hyprlua" || echo 'pcall(require, "vitreus_monitors")'
                grep -q 'vitreus_hypr' "$hyprlua" || echo 'pcall(require, "vitreus_hypr")'
                grep -q 'vitreus_colors' "$hyprlua" || echo 'pcall(require, "vitreus_colors")'
                echo "-- <<< vitreus"
            } >> "$hyprlua"
            if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
                say "added to $hyprlua (the old one is $hyprlua.before-vitreus); Hyprland reloads it by itself"
            else
                say "added to $hyprlua (the old one is $hyprlua.before-vitreus), for when you log in to Hyprland; this session is not Hyprland, so it changes nothing now"
            fi
        fi
    fi
fi

# ── 6c. niri ───────────────────────────────────────────────────────────────
# On niri the shell asks `hyprctl` (pleamar-wm/hyprctl, which hands over to hyprctl-niri) for the monitors, windows and workspaces, and keeps the room round the
# windows (the frame, the docks) and the focus ring in vitreus.kdl, which it writes next to config.kdl. So config.kdl includes that file and the key binds, and starts
# the shell with the desktop. It is the end of the file: a strut or a key set there is the shell's.
niridir="$conf/niri"
nirikdl="$niridir/config.kdl"
if have niri && $do_binds; then
    if [ ! -f "$nirikdl" ]; then
        say "niri is installed but there is no $nirikdl yet: run niri once (it writes one), then ./install.sh again to add Vitreus's lines"
    elif grep -q 'include "vitreus.kdl"' "$nirikdl"; then
        good "niri's config already includes vitreus.kdl"
        run ln -sf "$dest/niri_vitreus.kdl" "$niridir/niri_vitreus.kdl"
    elif ask "add Vitreus's lines to $nirikdl (start with niri, the room round the windows, its key binds)?"; then
        run mkdir -p "$HOME/.local/bin"
        if [ ! -e "$HOME/.local/bin/hyprctl" ] || [ -L "$HOME/.local/bin/hyprctl" ] || grep -q 'hyprctl. for a desktop that is not Hyprland' "$HOME/.local/bin/hyprctl" 2> /dev/null; then
            run ln -sf "$dest/pleamar-wm/hyprctl" "$HOME/.local/bin/hyprctl"
        fi
        run ln -sf "$dest/niri_vitreus.kdl" "$niridir/niri_vitreus.kdl"
        if $dry; then
            would "back up $nirikdl and add the include lines (and a spawn-at-startup for pleamar --autostart) to its end"
        else
            : >> "$niridir/vitreus.kdl"
            cp "$nirikdl" "$nirikdl.before-vitreus"
            {
                echo ""
                echo "// >>> vitreus (added by its installer; ./install.sh --uninstall takes it out)"
                grep -q 'pleamar.*--autostart' "$nirikdl" || echo 'spawn-at-startup "sh" "-c" "PATH=\"$HOME/.local/bin:$PATH\" exec pleamar --autostart"'   # (with ~/.local/bin on its PATH: niri'"'"'s own may not have it, and then nothing started)
                echo 'include "niri_vitreus.kdl"'
                echo 'include "vitreus.kdl"'
                echo "// <<< vitreus"
            } >> "$nirikdl"
            say "added to $nirikdl (the old one is $nirikdl.before-vitreus); niri reloads it by itself"
        fi
    fi
fi

# ── start with the desktop ─────────────────────────────────────────────────
# Each scene runs under bin/vitreus-keep, which starts it again if it stops while the session lasts.
stage "starting with the desktop"
$dry || mkdir -p "$data/pleamar/vitreus"
line="vitreus-keep $dest/vitreus.plm \"\$HOME/.local/share/pleamar/vitreus/vitreus.log\""
# PLEAMAR_SWAPCHAIN=1: pleamar 0.4's own frames let the lock commit its region before its first frame, and Hyprland kills a lock
# surface for that ("Null buffer attached"): the lock screen died the moment it showed. Take it out once pleamar fixes it.
lockline="PLEAMAR_SWAPCHAIN=1 vitreus-keep $dest/lockscreen/lockscreen.plm"
transline="vitreus-keep $dest/wptrans/wptrans.plm"
clockline="vitreus-keep $dest/desktopclock/desktopclock.plm"
sysmonline="vitreus-keep $dest/desktopsysmon/desktopsysmon.plm"
# Whether the shell starts with the desktop: the lock screen, the widgets and the daemons are added only then. (They were added after a "no" as
# well, and the next login had a glass clock and an idle lock with no shell, and on pleamar-wm a session with no bar.)
shell_auto=false
if $do_autostart; then
    # Lines from before the keeper started the scenes straight, once: they go through it now (with or without VAR=value words in front: a line that
    # keeps the shell outside the keeper is one that nothing starts again when Settings stops it to apply a theme's font).
    envp='([A-Za-z_][A-Za-z0-9_]*=[^ ]+ )*'
    if [ -f "$autostart" ] && grep -qE "^${envp}pleamar --scene $dest/.*\.plm --no-hud\$" "$autostart"; then
        if $dry; then would "put the scenes in $autostart under vitreus-keep"; else
            sedi -E "s|^(${envp})pleamar --scene ($dest/vitreus\.plm) --no-hud\$|\1vitreus-keep \3 \"\$HOME/.local/share/pleamar/vitreus/vitreus.log\"|; s|^(${envp})pleamar --scene ($dest/[^ ]*\.plm) --no-hud\$|\1vitreus-keep \3|" "$autostart"
            say "the scenes in $autostart now run under vitreus-keep, which starts them again if they stop"
        fi
    fi
    if [ -f "$autostart" ] && grep -q 'vitreus.plm' "$autostart"; then
        good "it is already in $autostart"
        shell_auto=true
    elif ask "start Vitreus with the desktop (add a line to $autostart)?"; then
        run mkdir -p "$(dirname "$autostart")"
        if $dry; then would "add to $autostart: $line"; else printf '%s\n' "$line" >> "$autostart"; fi
        shell_auto=true
    fi
  if ! $shell_auto; then
    say "nothing else is added to $autostart: the lock screen, the widgets and the daemons start with the shell"
  else
    # The lock screen is a scene of its own (a session lock has to be its own program, so that restarting the shell cannot unlock
    # the session), and the lock buttons and SUPER + L only work while it runs: it always starts with the desktop.
    if [ -f "$autostart" ] && grep -q "^vitreus-keep $dest/lockscreen/lockscreen\.plm" "$autostart"; then
        if $dry; then would "start the lock screen in $autostart with PLEAMAR_SWAPCHAIN=1"; else
            sedi "s|^vitreus-keep \($dest/lockscreen/lockscreen\.plm\)|PLEAMAR_SWAPCHAIN=1 vitreus-keep \1|" "$autostart"
            say "the lock screen in $autostart now starts with PLEAMAR_SWAPCHAIN=1 (pleamar 0.4 otherwise crashes it on lock)"
        fi
    elif [ -f "$autostart" ] && grep -q 'lockscreen/lockscreen.plm' "$autostart"; then
        good "the lock screen is already in $autostart"
    else
        run mkdir -p "$(dirname "$autostart")"
        if $dry; then would "add to $autostart: $lockline"; else printf '%s\n' "$lockline" >> "$autostart"; fi
        say "the lock screen starts with the desktop too (a line in $autostart): the lock buttons and SUPER + L need it"
    fi
    # The wallpaper picker's hexagon dissolve is a scene of its own as well; without it a pick uses awww's own transition.
    if [ -f "$autostart" ] && grep -q 'wptrans/wptrans.plm' "$autostart"; then
        good "the wallpaper transition is already in $autostart"
    else
        if $dry; then would "add to $autostart: $transline"; else printf '%s\n' "$transline" >> "$autostart"; fi
        say "the wallpaper picker's hexagon dissolve starts with the desktop too (a line in $autostart)"
    fi
    # The desktop clock (digits of glass on the bottom layer) is a scene of its own as well; it starts shown, and turns off from the launcher.
    if [ -f "$autostart" ] && grep -q 'desktopclock/desktopclock.plm' "$autostart"; then
        good "the desktop clock is already in $autostart"
    else
        if $dry; then would "add to $autostart: $clockline"; else printf '%s\n' "$clockline" >> "$autostart"; fi
        say "the desktop clock starts with the desktop too (a line in $autostart); \"Desktop clock: toggle\" in the launcher turns it off"
    fi
    # The desktop system monitor (a small glass card on the bottom layer) is a scene of its own too; it starts hidden, and "Desktop system monitor: toggle" in the launcher shows it.
    if [ -f "$autostart" ] && grep -q 'desktopsysmon/desktopsysmon.plm' "$autostart"; then
        good "the desktop system monitor is already in $autostart"
    else
        if $dry; then would "add to $autostart: $sysmonline"; else printf '%s\n' "$sysmonline" >> "$autostart"; fi
        say "the desktop system monitor starts with the desktop too, hidden (a line in $autostart); \"Desktop system monitor: toggle\" in the launcher shows it"
    fi
  fi
    # The UwU cursor trail: a scene of its own that only draws while the theme is UwU. The shell starts it when UwU is chosen and stops it on any
    # other theme (see push_look in vitreus.luau), so it no longer starts with the desktop: a line from before is taken out.
    if [ -f "$autostart" ] && grep -q 'cursortrail/cursortrail.plm' "$autostart"; then
        if $dry; then would "take the UwU cursor trail's line out of $autostart"; else sedi '/cursortrail\/cursortrail\.plm/d' "$autostart"; fi
        say "the UwU cursor trail no longer starts with the desktop: Vitreus starts it while the theme is UwU"
    fi
    # (The audio visualiser is part of the shell itself now, the bottom edge rising into the music: no scene of its own, no line here.)
    # The desktop stickers and the desktop's right-click menu are scenes of their own too, but Vitreus starts them itself (see vitreus.luau), so they have no line here.
fi

# ── the daemons Vitreus talks to ───────────────────────────────────────────
# awww (the wallpaper picker drives it), hypridle (Caffeine, and the idle lock) and the clipboard history (the launcher's clipboard
# search has nothing without it). No `wm:` prefix: pleamar runs these lines on Hyprland (`pleamar --autostart`) and in pleamar-wm
# alike. Each is guarded, so one that is already running (yours, or one from hyprland.lua) is not started twice; the guard
# matches on the process name, because pgrep -f would find the very `sh -c` that runs the line. hypridle and wl-paste are looked for after
# two seconds: one of the person's own (hyprland.lua, hypridle.service) starts at the same moment of the login, and looked for at once it was not
# there yet, so two ran. (Each line is run on its own: the wait holds nothing else up.)
if $do_autostart && $shell_auto; then
    if [ -f "$autostart" ] && grep -q '^# >>> vitreus (session)' "$autostart"; then
        # (from before the two seconds: only the lines as this script wrote them, one the person changed is theirs)
        if grep -qxE 'pgrep -x (hypridle > /dev/null \|\| hypridle|wl-paste > /dev/null \|\| wl-paste --watch cliphist store)' "$autostart"; then
            if $dry; then would "make hypridle and the clipboard history in $autostart wait two seconds for one of yours"; else
                sedi -E 's/^pgrep -x (hypridle > \/dev\/null \|\| hypridle|wl-paste > \/dev\/null \|\| wl-paste --watch cliphist store)$/sleep 2; &/' "$autostart"
                say "hypridle and the clipboard history now wait two seconds, so one you start yourself is not joined by a second"
            fi
        else
            good "the daemon lines are already in $autostart"
        fi
    else
        if $dry; then would "add to $autostart: awww-daemon, awww restore, hypridle, wl-paste --watch cliphist store"; else
            mkdir -p "$(dirname "$autostart")"
            # older versions wrote these as `wm:` lines, which Hyprland never ran: replace them
            if [ -f "$autostart" ] && grep -q '^# >>> vitreus (pleamar-wm)' "$autostart"; then
                sedi '/^# >>> vitreus (pleamar-wm)/,/^# <<< vitreus/d' "$autostart"
            fi
            {
                echo "# >>> vitreus (session) (added by its installer; ./install.sh --uninstall takes it out)"
                for l in "pgrep -x awww-daemon > /dev/null || awww-daemon" \
                         "sleep 1; awww restore" \
                         "sleep 2; pgrep -x hypridle > /dev/null || hypridle" \
                         "sleep 2; pgrep -x wl-paste > /dev/null || wl-paste --watch cliphist store"; do
                    echo "$l"
                done
                echo "# <<< vitreus"
            } >> "$autostart"
            say "added the daemons (wallpaper, idle lock, clipboard history) to $autostart"
        fi
    fi
fi

# ── the idle config (Settings > Idle) ──────────────────────────────────────
# The Idle page only writes idle.conf in the data folder; hypridle waits for those times only if ~/.config/hypr/hypridle.conf `source`s it.
# Without that line the sliders do nothing (an old hard-coded lock still fires, Never or not). So: no file, or the stock one of an earlier
# version, gets Vitreus's (kept in a backup); a file of the user's own is left alone, but the line it needs is said out loud.
if $do_autostart && $shell_auto && [ -f "$dest/pleamar-wm/hypridle.conf" ]; then
    idle_src="$dest/pleamar-wm/hypridle.conf"
    idle_dst="$conf/hypr/hypridle.conf"
    if [ -L "$idle_dst" ] && [ "$(readlink -f "$idle_dst")" = "$(readlink -f "$idle_src")" ]; then
        good "hypridle already reads Settings > Idle"
    elif [ -f "$idle_dst" ] && grep -q 'vitreus/idle\.conf' "$idle_dst"; then
        good "hypridle.conf already reads Settings > Idle"
    elif [ ! -e "$idle_dst" ]; then
        run mkdir -p "$conf/hypr"
        run ln -sf "$idle_src" "$idle_dst"
        say "hypridle reads Settings > Idle now ($idle_dst)"
    elif grep -q 'lockscreen' "$idle_dst" && [ "$(grep -c '^[[:space:]]*listener' "$idle_dst")" -le 2 ]; then
        # the stock file of an earlier version: a lock at 5 minutes and the screen off, hard-coded, which would ignore the Idle page
        run cp -p "$idle_dst" "$idle_dst.before-vitreus-idle"
        run ln -sf "$idle_src" "$idle_dst"
        say "hypridle reads Settings > Idle now; your old $idle_dst is kept as $idle_dst.before-vitreus-idle"
    else
        warn "$idle_dst has listeners of yours, so Settings > Idle does nothing yet: add  source = ~/.local/share/pleamar/vitreus/idle.conf  to it and remove your own lock, screen-off and suspend listeners"
    fi
fi

# ── 7. pleamar-wm ──────────────────────────────────────────────────────────
# Vitreus runs on pleamar-wm (a session chosen at the login screen) as well as on Hyprland. Everything below is skipped when
# pleamar-wm is not installed, and each file of yours is only replaced when it is still the stock one.
stage "pleamar-wm"
wmdir="$dest/pleamar-wm"
# hyprctl for a desktop that is not Hyprland (ahead of /usr/bin; on Hyprland it hands over to the real one). Always, not only with
# pleamar-wm's step: Umbriel's bar learns how many monitors there are with it, and so does niri's.
# (An older copy of this file, from before it was linked, is replaced by the link: it would never learn the desktops added since, such as niri.)
# Only when the file it points at is there: a link to a payload that was not staged is a dangling hyprctl on the PATH, which hides the
# system one on every desktop (`-e` is false for it, so the old guard would have made it again at every run). A dangling link of ours
# from such a run is taken away instead.
if [ -f "$wmdir/hyprctl" ]; then
    if [ ! -e "$HOME/.local/bin/hyprctl" ] || [ -L "$HOME/.local/bin/hyprctl" ] || grep -q 'hyprctl. for a desktop that is not Hyprland' "$HOME/.local/bin/hyprctl" 2> /dev/null; then
        run mkdir -p "$HOME/.local/bin"
        run ln -sf "$wmdir/hyprctl" "$HOME/.local/bin/hyprctl"
    fi
elif [ -L "$HOME/.local/bin/hyprctl" ] && [ "$(readlink "$HOME/.local/bin/hyprctl")" = "$wmdir/hyprctl" ]; then
    run rm -f "$HOME/.local/bin/hyprctl"
    warn "$wmdir/hyprctl is not there, so the hyprctl link that pointed at it is gone (the system hyprctl is the one in use again)"
fi
if $do_wm && [ -d "$wmdir" ] && { have pleamar-wm || [ -x "$HOME/.local/bin/pleamar-wm" ]; }; then
    # `wm:` lines are read by pleamar-wm's session only. Marea is the shell pleamar-wm comes with: with Vitreus as the bar,
    # she and swaybg (which needs a wallpaper file that is not there) are turned off, not deleted.
    # (The daemons Vitreus needs are started for every compositor, in the section above.)
    # (only with Vitreus starting in its place: after a "no" it turned the other bar off as well, and pleamar-wm had none at all)
    if $do_autostart && $shell_auto && [ -f "$autostart" ] && ! $dry; then
        sedi -e 's/^marea start\([[:space:]].*\)\{0,1\}$/# \0  (turned off by Vitreus: it is the bar now)/' \
               -e 's/^wm: swaybg\(.*\)$/# wm: swaybg\1  (turned off by Vitreus: it is the bar now)/' "$autostart"
    fi
    # keys: Vitreus's launcher, Settings, lock, wallpaper picker, capture, volume. Only over the stock file (just `defaults` and comments).
    keys="$conf/pleamar/keys.conf"
    if [ -L "$keys" ] && [ "$(readlink -f "$keys")" = "$(readlink -f "$wmdir/keys.conf")" ]; then
        good "pleamar-wm's keys are already Vitreus's"
    elif [ ! -e "$keys" ] || ! grep -qvE '^[[:space:]]*(#|$|defaults[[:space:]]*$)' "$keys"; then
        run mkdir -p "$conf/pleamar"
        run ln -sf "$wmdir/keys.conf" "$keys"
        say "pleamar-wm's keys are Vitreus's now ($keys)"
    else
        warn "$keys has bindings of yours: left alone (Vitreus's are in $wmdir/keys.conf)"
    fi
    # the window manager's scene (slim glass title bars): only where there is none of yours.
    wmscene="$conf/pleamar/wm"
    if [ -L "$wmscene" ] && [ "$(readlink -f "$wmscene")" = "$(readlink -f "$wmdir/wm")" ]; then
        good "pleamar-wm's window scene is Vitreus's"
    elif [ ! -e "$wmscene" ] || { [ -d "$wmscene" ] && [ -z "$(ls -A "$wmscene" 2> /dev/null)" ]; }; then
        run rm -rf "$wmscene"
        run ln -sfn "$wmdir/wm" "$wmscene"
        say "pleamar-wm's window scene is Vitreus's now ($wmscene)"
    else
        warn "$wmscene has a scene of yours: left alone (Vitreus's is in $wmdir/wm)"
    fi
    # Files floats rather than tiling (on Hyprland, hypr_vitreus.lua has the same rule).
    wmconf="$conf/pleamar/session.conf"
    if [ -f "$wmconf" ] && grep -q '^window app=vitreus\.files ' "$wmconf"; then
        good "pleamar-wm already floats Files"
    else
        run mkdir -p "$conf/pleamar"
        if $dry; then would "add to $wmconf: window app=vitreus.files float"; else
            printf '\n# Vitreus Files floats rather than tiling (added by its installer; ./install.sh --uninstall takes it out)\nwindow app=vitreus.files float\n' >> "$wmconf"
            say "pleamar-wm floats Files now (a line in $wmconf)"
        fi
    fi
    # and so does Vetris, the game
    if [ -f "$wmconf" ] && ! grep -q '^window app=vitreus\.vetris ' "$wmconf"; then
        if $dry; then would "add to $wmconf: window app=vitreus.vetris float"; else
            printf 'window app=vitreus.vetris float\n' >> "$wmconf"
        fi
    fi
    # and Peek Run, the other game
    if [ -f "$wmconf" ] && ! grep -q '^window app=peekrun ' "$wmconf"; then
        if $dry; then would "add to $wmconf: window app=peekrun float"; else
            printf 'window app=peekrun float\n' >> "$wmconf"
        fi
    fi
    # the login-screen entry: needs root, so it is asked for. It installs the session wrapper (/usr/local/bin/pleamar-wm-session), the
    # entry in /usr/share/wayland-sessions and pleamar-wm's portals. The wrapper starts `pleamar-wm session` with the desktop's names and PATH.
    if [ -x /usr/local/bin/pleamar-wm-session ] && grep -q '^Exec=pleamar-wm-session' /usr/share/wayland-sessions/pleamar-wm.desktop 2> /dev/null; then
        good "pleamar-wm is in the login screen's list of sessions"
    elif ask "put pleamar-wm in the login screen's list of sessions (needs sudo)?"; then
        root_work "adding pleamar-wm to the login screen" sh "$wmdir/install-session.sh" || warn "could not: run  sudo sh $wmdir/install-session.sh  yourself"
    fi
elif $do_wm && [ -d "$wmdir" ]; then
    say "pleamar-wm is not installed, so no session for it (pleamar's installer has it: https://github.com/k4ditano/pleamar)"
fi

# ── the login screen ───────────────────────────────────────────────────────
# An SDDM theme in the lock screen's look. It needs root (the theme goes in /usr/share/sddm/themes), so it is asked for, and --refresh leaves it alone. Where SDDM already has
# a theme, its own installer asks before replacing it (--yes says yes); with no keyboard it only installs it.
stage "the login screen"
# (VITREUS_QUIET: it asks nothing by itself, since nobody would see the question. What it prints, how to try the theme, goes in the log.)
login_install() { with_sudo "installing the login screen" env VITREUS_QUIET=1 sh "$dest/sddm/install.sh" "$@"; }
if $do_login && ! $refresh && [ -x "$dest/sddm/install.sh" ] && { have sddm || [ -d /usr/share/sddm/themes ]; }; then
    if [ -d /usr/share/sddm/themes/vitreus ] && cmp -s "$dest/sddm/vitreus/Main.qml" /usr/share/sddm/themes/vitreus/Main.qml; then
        say "the Vitreus login screen is installed (sh $dest/sddm/install.sh [IMAGE] makes it again, with another picture)"
    elif [ -d /usr/share/sddm/themes/vitreus ]; then
        # An older copy: install it again (with the picture or video it already shows; pass another to sddm/install.sh to change it)
        if ask "update the Vitreus login screen, the SDDM theme (needs sudo)?"; then
            login_install --no-set || warn "could not: run  sh $dest/sddm/install.sh  yourself"
        fi
    elif ask "install the Vitreus login screen, an SDDM theme (needs sudo)?"; then
        login_flags=--set
        login_now=$(sh "$dest/sddm/install.sh" --current 2> /dev/null) || login_now=""
        case "$login_now" in
            ""|vitreus) ;;
            *) ask_no "SDDM already uses the theme «$login_now»: use the Vitreus login screen instead?" || login_flags=--no-set ;;
        esac
        login_install "$login_flags" || warn "could not: run  sh $dest/sddm/install.sh  yourself"
    fi
fi
# SDDM is turned on for the next boot where no display manager is (it is not started now: that would take the screen from this session).
# Another one that is enabled is left as it is.
if $do_login && ! $refresh && have sddm && have systemctl; then
    if systemctl is-enabled --quiet sddm 2> /dev/null; then
        good "SDDM is enabled: the machine starts at the login screen"
    elif [ -e /etc/systemd/system/display-manager.service ] || [ -L /etc/systemd/system/display-manager.service ]; then
        say "another display manager is enabled ($(basename "$(readlink /etc/systemd/system/display-manager.service 2> /dev/null)" .service)), so SDDM is left off: sudo systemctl enable --force sddm  switches to it"
    elif ask "enable SDDM, so the machine starts at the login screen (needs sudo)?"; then
        root_work "enabling SDDM" systemctl enable sddm && { $dry || say "SDDM is enabled: it shows from the next boot"; } || warn "could not: run  sudo systemctl enable sddm  yourself"
    fi
elif $want_sddm && ! have sddm && ! $dry; then
    warn "SDDM was not installed, so there is no login screen: install the sddm package, then run this again"
fi

# ── the terminal ───────────────────────────────────────────────────────────
# Ghostty in the Vitreus look (terminal/ghostty.conf: Space Mono, frosted, a cursor trail), by one `config-file` line at the top of the person's own
# config: Ghostty reads an included file last, so its settings replace the same ones there, and taking the line out undoes it. And vitfetch
# (bin/vitfetch) each time Ghostty or kitty opens a shell: a marked line in the rc file of the person's shell, asked when either is installed (both show
# its picture). Both asked; --refresh (an update from Settings) and --test (a trial changes no config of yours) leave them alone.
stage "the terminal"
if ! $refresh && ! $trial; then
    if have ghostty; then
        if [ -f "$ghostty_conf" ] && grep -q 'vitreus/terminal/ghostty.conf' "$ghostty_conf"; then
            good "Ghostty has the Vitreus look ($dest/terminal/ghostty.conf, included from $ghostty_conf)"
        elif ask "give Ghostty the Vitreus look: Space Mono, frosted glass and a cursor trail (it replaces those settings in $ghostty_conf; the rest stays)?"; then
            if $dry; then
                would "add  config-file = ?$dest/terminal/ghostty.conf  to the top of $ghostty_conf"
            else
                mkdir -p "$(dirname "$ghostty_conf")"
                [ -f "$ghostty_conf" ] && cp "$ghostty_conf" "$ghostty_conf.before-vitreus"
                { printf '# Vitreus: the terminal look (./install.sh --uninstall takes these two lines out)\nconfig-file = ?%s\n\n' "$dest/terminal/ghostty.conf"
                  if [ -f "$ghostty_conf" ]; then cat "$ghostty_conf"; fi; } > "$ghostty_conf.new" && mv "$ghostty_conf.new" "$ghostty_conf"   # (`if`: with no config yet the group ended in 1 and the `mv` never ran)
                say "Ghostty has the Vitreus look: it shows in a new window (your config as it was: $ghostty_conf.before-vitreus)"
            fi
        fi
    fi
    if have ghostty || have kitty; then
        case "$(basename "${SHELL:-sh}")" in
            bash) rc="$HOME/.bashrc"; vf_line='case "$TERM" in xterm-ghostty|xterm-kitty) [ -x "$HOME/.local/bin/vitfetch" ] && "$HOME/.local/bin/vitfetch" ;; esac  # vitreus: vitfetch' ;;
            zsh)  rc="$HOME/.zshrc";  vf_line='case "$TERM" in xterm-ghostty|xterm-kitty) [ -x "$HOME/.local/bin/vitfetch" ] && "$HOME/.local/bin/vitfetch" ;; esac  # vitreus: vitfetch' ;;
            fish) rc="$conf/fish/config.fish"; vf_line='status is-interactive; and contains -- "$TERM" xterm-ghostty xterm-kitty; and test -x ~/.local/bin/vitfetch; and ~/.local/bin/vitfetch  # vitreus: vitfetch' ;;
            *)    rc="" ;;
        esac
        if [ -z "$rc" ]; then
            say "vitfetch is in ~/.local/bin: add it to your shell's start-up file to see it in each new terminal"
        elif [ -f "$rc" ] && grep -q '# vitreus: vitfetch' "$rc"; then
            good "vitfetch shows when a terminal opens ($rc)"
        elif ask "show vitfetch, the Vitreus fetch, each time a terminal opens (one line in $rc)?"; then
            if $dry; then would "add to $rc:  $vf_line"; else
                mkdir -p "$(dirname "$rc")"
                printf '\n%s\n' "$vf_line" >> "$rc"
                say "vitfetch shows in each new Ghostty or kitty window (vitfetch --from IMAGE makes it your own picture)"
            fi
        fi
    fi
    have ghostty || say "Ghostty is not installed: with it (pacman -S ghostty), run this again for the Vitreus terminal look"
fi

# ── services it talks to ───────────────────────────────────────────────────
stage "the services"
if have systemctl; then
    services_ok=true
    systemctl is-active --quiet bluetooth 2> /dev/null || { services_ok=false; say "Bluetooth is off: sudo systemctl enable --now bluetooth"; }
    systemctl is-active --quiet NetworkManager 2> /dev/null || { services_ok=false; say "NetworkManager is not running: Wi-Fi needs it (sudo systemctl enable --now NetworkManager)"; }
    have powerprofilesctl && { systemctl is-active --quiet power-profiles-daemon 2> /dev/null || { services_ok=false; say "power-profiles-daemon is not running: the power profile in Power needs it (sudo systemctl enable --now power-profiles-daemon)"; }; }
    if $services_ok; then good "Bluetooth, the network and the power profiles are running"; fi
fi

ui_done
$refresh && exit 0
if $dry && ! $trial; then ui_notes; exit 0; fi
# ── --test: run Vitreus now, in place of the other shell, and nothing else changed ──
if $trial; then
    if $dry; then
        say "(--dry-run: --test would stop Quickshell, if it is running, and start Vitreus)"
    else
        [ -n "${WAYLAND_DISPLAY:-}" ] || fail "--test starts Vitreus on the screen: run it from inside your Wayland session"
        mkdir -p "$data/pleamar/vitreus"
        # (kept if a --test before this one already wrote it: started again with Quickshell stopped, it was emptied, and --stop had nothing to bring back)
        [ -s "$trial_file" ] || : > "$trial_file"
        # Remember how each running Quickshell was started (qs -c name ...), so --stop can start it again.
        for pid in $(pgrep -x qs; pgrep -x quickshell); do
            args=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2> /dev/null | sed 's/ $//')
            case "$args" in *" ipc "*|*" kill"*|*" list"*|"") continue ;; esac
            grep -qxF "$args" "$trial_file" || echo "$args" >> "$trial_file"
        done
        if [ -s "$trial_file" ]; then
            say "stopping your Quickshell (./install.sh --stop starts it again)"
            pkill -x qs || true; pkill -x quickshell || true   # (one of the two names is never running, and under `set -e` that ended the script here)
            sleep 1
        fi
        export PATH="$HOME/.local/bin:$PATH"
        setsid vitreus-keep "$dest/vitreus.plm" "$data/pleamar/vitreus/vitreus.log" > /dev/null 2>&1 < /dev/null 9>&- &
        say "Vitreus is starting. Nothing starts at login and no key binds were added."
        say "To go back to your shell: ./install.sh --stop     To keep Vitreus: ./install.sh"
    fi
    exit 0
fi

heading "Start it"
# (only when hyprland.lua does not start it already: followed anyway, the autostart ran twice, and its guards raced into a second hypridle)
if [ -f "${hyprlua:-}" ] && grep -q 'pleamar --autostart' "$hyprlua"; then
    row "on Hyprland" "log out and in again: hyprland.lua starts it (pleamar --autostart)"
elif $on_hypr; then
    row "on Hyprland" "run \`pleamar --autostart\` from its config:"
    row "" "hyprland.lua:   hl.on(\"hyprland.start\", function () hl.exec_cmd(\"PATH=\\\"\$HOME/.local/bin:\$PATH\\\" pleamar --autostart\") end)"
    row "" "hyprland.conf:  exec-once = ~/.local/bin/pleamar --autostart   (Hyprland's PATH may lack ~/.local/bin)"
fi
if have niri && [ -f "$nirikdl" ] && grep -q 'pleamar.*--autostart' "$nirikdl"; then row "on niri" "log out and in again: config.kdl starts it"; fi
if have pleamar-wm; then row "on pleamar-wm" "log out and choose «pleamar-wm» in the login screen (SDDM: click the session name under the password field)"; fi
row "now, from a terminal" "$HOME/.local/bin/$line"
heading "Good to know"
row "keys (with the binds)" "SUPER + Space launcher, SUPER + SHIFT + Space settings, SUPER + B wallpaper picker, SUPER + L lock (see lockscreen/README.md)"
row "notifications" "it becomes the desktop's notification server when it starts, and gives that back when it exits"
row "its settings" "$data/pleamar/vitreus"
row "update later" "Settings > Update, or run this script again"
row "if something is wrong" "vitreus-report writes one file to read and send; this run's log is $installlog"
ui_notes
echo
exit 0
}
