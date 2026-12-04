#!/usr/bin/env bash
# Lucid installer — Arch Linux + Hyprland
#
# installs dependencies, places the shell at ~/.config/quickshell, and sets up
# the full bundle: the Hyprland config (binds, window rules, blur, autostart),
# the theming layer, the Lucid look, and what the dock pins.
# safe to re-run: existing config and personal state are backed up, never
# overwritten in place.

set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# the VERSION file ships inside the shell tree, so the installed copy can tell
# the update check which version it is. bump it to cut a release
VERSION="unknown"
if [[ -f "$SRC/VERSION" ]]; then
    VERSION="$(tr -d '[:space:]' < "$SRC/VERSION")"
fi
SHELL_DIR="$HOME/.config/quickshell"
LUCID_DIR="$HOME/.config/lucid"
MATUGEN_DIR="$HOME/.config/matugen"
WALL_SCRIPT_DIR="$HOME/.config/hypr/scripts/wallpaper"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP=""
# how things stood before Lucid first changed them, for uninstall.sh to put
# back. the first value of a key wins: a re-run would only record Lucid's own
BEFORE="${XDG_STATE_HOME:-$HOME/.local/state}/lucid/before-install"

WITH_THEMING=1
WITH_LOOK=1
WITH_HYPR=1
WITH_APPS=1
WITH_WALLPAPERS=1
WITH_SDDM=1
SDDM_CURRENT=0
HYPR_FORCE=0
HYPR_LUA_INSTALLED=0
ASSUME_YES=0
SKIP_DEPS=0
LIST=0
APPS_GIVEN=""
LOOK_GIVEN=""
# app picker choices. PICK_DEFAULT is keyed by binding id (browser, terminal,
# editor) and holds the app picked as that section's default
PICK_SELECTED=()
declare -A PICK_DEFAULT=()
# the look checklist's ticks, keyed by item (fastfetch, foot, kitty)
declare -A LOOK_SELECTED=()
# "" lets the checks below pick the window or the terminal
WITH_GUI=""

b=$'\e[1m'; dim=$'\e[2m'; red=$'\e[31m'; grn=$'\e[32m'; ylw=$'\e[33m'; r=$'\e[0m'
say()  { printf '%s\n' "$*"; }
step() { printf '\n%s==>%s %s%s\n' "$grn" "$r" "$b" "$*$r"; }
warn() { printf '%s warning:%s %s\n' "$ylw" "$r" "$*" >&2; }
die()  { printf '%s error:%s %s\n' "$red" "$r" "$*" >&2; exit 1; }

# a package already covered by an equivalent one the user chose themselves.
# without this a re-run keeps trying to install Lucid's pick over theirs
declare -A PKG_ALTS=(
    [ttf-jetbrains-mono-nerd]="nerd-fonts ttf-jetbrains-mono"
    [vscodium-bin]="vscodium vscodium-git visual-studio-code-bin code"
    [zen-browser-bin]="zen-browser zen-browser-avx2-bin"
    [vesktop]="vesktop-bin discord"
    [spotify]="spotify-launcher"
    [adw-gtk-theme]="adw-gtk3 adw-gtk3-git"
    [qt6ct]="qt6ct-kde"
    [xdg-desktop-portal-gtk]="xdg-desktop-portal-gnome xdg-desktop-portal-kde"
    [kimageformats]="qt6-avif-image-plugin"
    [spicetify-cli]="spicetify-cli-git"
)

# true when the package, or anything standing in for it, is installed
have_pkg() {
    pacman -Qq "$1" &>/dev/null && return 0
    local alt
    for alt in ${PKG_ALTS[$1]:-}; do
        pacman -Qq "$alt" &>/dev/null && return 0
    done
    return 1
}

# a look item is offered when the tool it styles is here. spicetify is the
# exception: the theme only needs Spotify, and spicetify comes with it
look_present() {
    command -v "$1" &>/dev/null && return 0
    [[ $1 == spicetify ]] && have_pkg spotify
}

# the optional apps, and what each one opens. every row is
# section|binding id|label|package|command, and the binding id is the key in
# keybinds.json the picker's default rewrites. files is not here: SUPER+E opens
# lumen, which part of the shell (lucidlumen/), so there is nothing to choose
APP_ROWS=(
    "Browser|browser|Zen|zen-browser-bin|zen-browser"
    "Browser|browser|Helium|helium-browser-bin|helium"
    "Browser|browser|Firefox|firefox|firefox"
    "Browser|browser|LibreWolf|librewolf|librewolf"
    "Browser|browser|Chromium|chromium|chromium"
    "Terminal|terminal|foot|foot|foot"
    "Terminal|terminal|kitty|kitty|kitty"
    "Terminal|terminal|Alacritty|alacritty|alacritty"
    "Terminal|terminal|WezTerm|wezterm|wezterm"
    "Terminal|terminal|Ghostty|ghostty|ghostty"
    "Editor|editor|Zed|zed|zeditor"
    "Editor|editor|VSCodium|vscodium-bin|codium"
    "Editor|editor|VS Code|code|code"
    "Editor|design|FigCraft|figcraft|figcraft"
    "Editor|design|CADCraft|cadcraft|cadcraft"
    "Editor|design|Craft Anything|craft-anything-bin|craft-anything"
    "Office|office|LibreOffice|libreoffice-fresh|libreoffice"
    "Office|office|ONLYOFFICE|onlyoffice-bin|onlyoffice-desktopeditors"
    "Office|office|PdfCraft|pdfcraft|pdfcraft"
    "Office|office|WordCraft|wordcraft|wordcraft"
    "Office|office|DeckCraft|deckcraft|deckcraft"
    "Office|office|GridCraft|gridcraft|gridcraft"
    "Office|office|DesignCraft|designcraft|designcraft"
    "Notes|notes|Obsidian|obsidian-bin|obsidian"
    "Notes|notes|Notion|notion-app-electron|notion-app-electron"
    "Notes|notes|Logseq|logseq-desktop-bin|logseq"
    "Notes|notes|Joplin|joplin-desktop|joplin-desktop"
    "Media|media|Spotify|spotify|spotify"
    "Media|media|PhotoCraft|photocraft|photocraft"
    "Media|media|VectorCraft|vectorcraft|vectorcraft"
    "Media|media|FilmCraft|filmcraft|filmcraft"
    "Media|media|LightCraft|lightcraft|lightcraft"
    "Media|media|EffectCraft|effectcraft|effectcraft"
    "Media|media|AniCraft|anicraft|anicraft"
    "Media|media|TextureCraft|texturecraft|texturecraft"
    "Media|media|MaterialCraft|materialcraft|materialcraft"
    "Media|media|SoundCraft|soundcraft|soundcraft"
)
# the look checklist, in the same shape: section|key|label|key|note. a key is
# also the command the item needs, so an absent one is never offered
LOOK_ROWS=(
    "Look|look|Fastfetch|fastfetch|support/look/fastfetch.jsonc"
    "Look|look|foot|foot|palette include"
    "Look|look|kitty|kitty|config, matugen include, glass include, shell fish"
    "Look|look|Spotify|spicetify|Lucid Spotify theme, launcher flags"
)
# the same two lists, for anything that cannot draw in a terminal: the installer
# window reads this to build its own pickers, so there is one list, not two.
# a seventh field says whether it is already there (1) or not (0): the package
# for an app, the command for a look item
list_catalog() {
    local rec pkg key inst
    for rec in "${APP_ROWS[@]}"; do
        IFS='|' read -r _ _ _ pkg _ <<< "$rec"
        inst=0
        if have_pkg "$pkg"; then inst=1; fi
        printf 'app|%s|%s\n' "$rec" "$inst"
    done
    for rec in "${LOOK_ROWS[@]}"; do
        IFS='|' read -r _ _ _ key _ <<< "$rec"
        inst=0
        if look_present "$key"; then inst=1; fi
        printf 'look|%s|%s\n' "$rec" "$inst"
    done
}

usage() {
    cat <<EOF
${b}Lucid $VERSION installer${r}

  ./install.sh [options]

  --no-theming   skip the palette layer; leave ~/.config/lucid
                 and ~/.config/matugen untouched
  --no-look      don't touch fastfetch, foot or kitty configs
  --no-hypr      keep your Hyprland config; Lucid's binds, window
                 rules and blur are not installed
  --no-apps      skip the app picker: no apps are installed and
                 the dock is left unpinned
  --no-wallpapers
                 don't copy the bundled wallpapers to
                 ~/Pictures/wallpapers
  --with-hypr    reinstall Lucid's Hyprland config even when one
                 is already in place
  --apps LIST    install these apps instead of asking, one or more
                 package names from --list, comma-separated
  --look LIST    apply these look items instead of asking: any of
                 fastfetch, foot, kitty, spicetify
  --list         print the apps and look items --apps and --look
                 take, one per line, then exit
  --no-sddm      don't install the login screen theme
  --login-screen make Lucid's theme the one the login screen shows
                 (Current=lucid in /etc/sddm.conf, backed up first),
                 and offer to make SDDM the login screen when it is not
  --skip-deps    don't install packages, only check for them
  -y, --yes      don't prompt, accept every default (the pickers are
                 skipped, so no apps or look items are applied)
  --gui          do all of this from a window: pick what to install
                 there, and answer its questions with buttons. the
                 default when run with no options in a Wayland session;
                 options given with it start switched that way
  --terminal     stay in the terminal
  -h, --help     this message

  ${b}Apps${r}
  during the dependencies step a numbered list offers an optional
  browser, terminal, editor, office, notes and media apps; installed
  ones are marked and kept. type the numbers to install (1,3,5), all
  for everything, enter to install none, q to stop. Only browser,
  terminal and editor have a bind, and a section whose one installed
  app is picked keeps it as the default. Files is Lumen, which ships
  with the shell, so SUPER + E always opens it.

  ${b}Look${r}
  a second numbered list offers fastfetch, the foot palette include
  and the kitty config. type the numbers you want, or all; nothing
  is applied otherwise. --no-look skips it whole.
EOF
    exit 0
}

# the window gets the same options, minus its own, to start its switches from
GUI_ARGS=()
for a in "$@"; do
    [[ $a == --gui || $a == --terminal ]] || GUI_ARGS+=("$a")
done
if [[ -z "$WITH_GUI" ]]; then
    WITH_GUI=0
    # any option means a script or a chosen terminal; the updater (LUCID_UPDATER) never asks
    if [[ $# -eq 0 && -t 0 && -t 1 && -n "${WAYLAND_DISPLAY:-}" && -z "${LUCID_UPDATER:-}" ]]; then
        WITH_GUI=1
    fi
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-theming) WITH_THEMING=0 ;;
        --no-look)    WITH_LOOK=0 ;;
        --no-hypr)    WITH_HYPR=0 ;;
        --no-apps)    WITH_APPS=0 ;;
        --no-wallpapers) WITH_WALLPAPERS=0 ;;
        --with-hypr)  WITH_HYPR=1; HYPR_FORCE=1 ;;
        --apps)       APPS_GIVEN="${2:-}"; shift ;;
        --look)       LOOK_GIVEN="${2:-}"; shift ;;
        --list)       LIST=1 ;;
        --skip-deps)  SKIP_DEPS=1 ;;
        -y|--yes)     ASSUME_YES=1 ;;
        --no-sddm)    WITH_SDDM=0 ;;
        --login-screen) SDDM_CURRENT=1 ;;
        --gui)        WITH_GUI=1 ;;
        --terminal)   WITH_GUI=0 ;;
        -h|--help)    usage ;;
        *) die "unknown option: $1 (try --help)" ;;
    esac
    shift
done

# the installer window's pickers are answered there, so its choices arrive as
# the same list the terminal picker would have drawn
if [[ $LIST -eq 1 ]]; then
    list_catalog
    exit 0
fi

ask() {
    [[ $ASSUME_YES -eq 1 ]] && return 0
    local reply
    read -rp "$1 [Y/n] " reply
    [[ -z "$reply" || "$reply" =~ ^[Yy] ]]
}

remember() {
    mkdir -p "${BEFORE%/*}"
    grep -qs "^$1=" "$BEFORE" || printf '%s=%s\n' "$1" "$2" >> "$BEFORE"
}

# ---------------------------------------------------------------------- gui

# the window (installer.qml) runs this same script through lucidupdate/updater.py,
# its switches as flags; only what the window itself needs is installed here
if [[ $WITH_GUI -eq 1 ]]; then
    if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
        warn "no Wayland session here, so the install carries on in the terminal"
    else
        [[ -f /etc/arch-release ]] || die "this installer is Arch-only. see the README for a manual install."
        [[ $EUID -ne 0 ]] || die "don't run this as root — it installs into your home directory"
        GUI_PKGS=(quickshell qt6-5compat qt6-declarative qt6-multimedia qt6-imageformats python)
        missing=()
        for p in "${GUI_PKGS[@]}"; do
            pacman -Q "$p" &>/dev/null || missing+=("$p")
        done
        if [[ ${#missing[@]} -gt 0 ]]; then
            step "Installing what the installer window needs"
            say "  ${missing[*]}"
            sudo pacman -S --needed "${missing[@]}" || die "could not install ${missing[*]}"
        fi
        say "  opening the installer window (./install.sh --terminal stays here)"
        LUCID_INSTALL_ARGS="${GUI_ARGS[*]}" exec qs -p "$SRC/installer.qml"
    fi
fi

# ---------------------------------------------------------------- preflight

step "Checking the system"

[[ -f /etc/arch-release ]] || die "this installer is Arch-only. see the README for a manual install."
command -v pacman &>/dev/null || die "pacman not found"
[[ $EUID -ne 0 ]] || die "don't run this as root — it installs into your home directory"
[[ -f "$SRC/shell.qml" ]] || die "run this from inside the Lucid repo (no shell.qml next to install.sh)"

AUR=""
for helper in paru yay; do
    command -v "$helper" &>/dev/null && { AUR="$helper"; break; }
done

say "  arch linux      ${grn}ok${r}"
say "  aur helper      ${AUR:-${ylw}none${r}}"
say "  install target  $SHELL_DIR"
say "  theming layer   $([[ $WITH_THEMING -eq 1 ]] && echo yes || echo 'no (--no-theming)')"
say "  hyprland config $([[ $WITH_HYPR   -eq 1 ]] && echo yes || echo 'no (--no-hypr)')"
say "  dock pins       $([[ $WITH_APPS   -eq 1 ]] && echo yes || echo 'no (--no-apps)')"
say "  wallpapers      $([[ $WITH_WALLPAPERS -eq 1 ]] && echo yes || echo 'no (--no-wallpapers)')"

# ------------------------------------------------------------- dependencies

# required — the shell will not start or will visibly break without these.
# qt6-webengine is here for the qt pdf module it carries: lumen's preview pane
# imports it, and a window with an import it can't resolve doesn't load at all,
# which would take SUPER+E and every app's file dialog with it
PKG_REQUIRED=(hyprland quickshell qt6-5compat qt6-declarative qt6-multimedia qt6-webengine)
# each of these backs one feature; missing ones degrade that feature only
PKG_FEATURES=(
    matugen jq imagemagick
    # importing a colour scheme from a git url clones it (add-theme.py)
    git
    networkmanager qrencode bluez bluez-utils bluez-obex
    python-gobject
    libpulse wireplumber brightnessctl upower hypridle hyprsunset
    grim wf-recorder ffmpeg wl-clipboard wtype cliphist
    tesseract tesseract-data-eng hyprpicker
    python-pillow python-numpy python-fonttools
    cava songrec curl libnotify awww
    noto-fonts-emoji
    # subscribed calendars: the repeats and time zones inside .ics files
    python-dateutil
    # the shell is the session's own polkit agent; polkitd and its setuid
    # helper are the backend it drives
    xdg-utils polkit
    # the accounts page reads and writes users through this, and asks the
    # shell's polkit dialog whenever a change needs an administrator
    accountsservice
    # the environment page writes the desktop's appearance through these, and
    # the file chooser apps pick files with comes from the gtk portal.
    # librsvg renders a cursor theme again when its shadow is turned off, and
    # draws lucid's own pointer (bibata modern in the palette) through python-cairo
    gsettings-desktop-schemas xdg-desktop-portal-gtk librsvg python-cairo
    # sharing the screen (browsers, Discord, OBS) goes through Hyprland's own portal
    xdg-desktop-portal-hyprland
    # the launcher's $ mode runs a command in the user's terminal through this
    xdg-terminal-exec
    # the camera on/off toast hears /dev/video* opened and closed through this
    inotify-tools
    # the Storage page: a drive's health, and mounting or ejecting one
    smartmontools udisks2
    # the desktop icons: video and music thumbnails, and the drives and trash they show
    ffmpegthumbnailer gvfs
    # lumen's network drives past sftp and ftp, which gvfs reaches alone: windows
    # shares and most nas drives, nfs, webdav and the computers nearby (through
    # avahi), and windows computers nearby
    gvfs-smb gvfs-nfs gvfs-dnssd gvfs-wsdd
    # pictures: qt draws webp, tiff, tga and icns through its image plugins and
    # avif through kde's, in lens, the photo widget and the what's new sheet.
    # jpegtran and exiv2 let lens turn a jpeg without encoding it again
    qt6-imageformats kimageformats libjpeg-turbo exiv2
)
# invoked by the shipped Hyprland binds and the Lucid look. without these the
# config installs fine but its keys do nothing and the prompt renders as boxes.
# the file manager is not among them: SUPER+E opens lumen, which is part of the
# shell (lucidlumen/), and lumen is every app's file dialog too
PKG_HYPR=(
    playerctl starship fish ttf-jetbrains-mono-nerd
)
# why each package is wanted, in plain words - this list is read by people who
# have never seen Lucid before, so say what stops working without it
declare -A PKG_WHY=(
    [hyprland]="the compositor lucid runs on"
    [quickshell]="the shell itself - nothing starts without it"
    [qt6-5compat]="Qt 5 modules the shell imports"
    [qt6-declarative]="Qt Quick runtime the panels are drawn with"
    [qt6-multimedia]="media playback in the media panel"
    [qt6-webengine]="the qt pdf module lumen's preview pane imports"
    [matugen]="colours pulled from the wallpaper"
    [jq]="reads and writes the shell's json state"
    [imagemagick]="screenshot crops, rounded window corners"
    [networkmanager]="the Wi-Fi panel"
    [qrencode]="the QR code when sharing a saved Wi-Fi"
    [bluez]="Bluetooth backend for the Bluetooth panel"
    [bluez-utils]="bluetoothctl, which that panel drives"
    [bluez-obex]="sending and receiving files over Bluetooth"
    [python-gobject]="the desktop icons and their thumbnails"
    [libpulse]="volume and audio devices"
    [wireplumber]="the audio session the panel talks to"
    [brightnessctl]="the brightness keys"
    [upower]="the battery in the bar"
    [hypridle]="idle: dim, lock and suspend when you walk away"
    [hyprsunset]="night light"
    [grim]="screenshots"
    [wf-recorder]="screen recording"
    [ffmpeg]="recording encode and media thumbnails"
    [wl-clipboard]="copy and paste"
    [wtype]="typing an emoji or GIF into the focused app"
    [cliphist]="clipboard history"
    [tesseract]="copying text off the screen (OCR)"
    [tesseract-data-eng]="English data for that"
    [hyprpicker]="picking a colour off the screen"
    [python-pillow]="emoji drawn in copied text"
    [python-numpy]="the emoji glyph atlas"
    [python-fonttools]="the emoji glyph atlas"
    [cava]="the audio visualiser strips"
    [songrec]="naming the song that is playing"
    [curl]="the update check and downloads"
    [libnotify]="desktop notifications"
    [awww]="wallpapers"
    [noto-fonts-emoji]="emoji glyphs"
    [xdg-utils]="opening links and files in the right app"
    [polkit]="the permission dialog when an action needs root"
    [accountsservice]="Settings -> Accounts"
    [gsettings-desktop-schemas]="GTK apps following the dark theme"
    [xdg-desktop-portal-gtk]="file pickers inside sandboxed apps"
    [librsvg]="drawing a cursor theme's shadows"
    [python-cairo]="drawing lucid's own pointer"
    [xdg-desktop-portal-hyprland]="sharing a screen from a browser, Discord or OBS"
    [xdg-terminal-exec]="the launcher's $ mode, in your terminal"
    [inotify-tools]="the camera-in-use toast"
    [smartmontools]="drive health in Settings -> Storage"
    [udisks2]="mounting and ejecting drives"
    [ffmpegthumbnailer]="video and music thumbnails"
    [gvfs]="the drives and trash the desktop icons show"
    [gvfs-smb]="windows shares and nas drives in lumen"
    [gvfs-nfs]="nfs drives in lumen"
    [gvfs-dnssd]="webdav, and the computers nearby"
    [gvfs-wsdd]="windows computers nearby"
    [qt6-imageformats]="webp, tiff, tga and icns in lens"
    [kimageformats]="avif in lens and the photo widget"
    [libjpeg-turbo]="turning a jpeg without encoding it again"
    [exiv2]="reading and writing a photo's tags"
    [playerctl]="the media keys and the media panel"
    [starship]="the prompt in the terminal"
    [fish]="the shell the terminal opens"
    [ttf-jetbrains-mono-nerd]="the glyphs the prompt and fastfetch draw"
    [spicetify-cli]="Spotify's Lucid theme"
)

# one package per line with its reason; anything unnamed still reads fine
why_lines() {
    local p
    for p in "$@"; do
        printf '    %-26s %s\n' "$p" "${PKG_WHY[$p]:-picked from the app list}"
    done
}

# optional apps: a numbered list, installed ones marked and kept.
# empty or "s" installs none, "all" installs every row, "1,3,5" picks rows,
# "q" stops. The choice goes through select_apps, so --apps shares one path.
pick_apps() {
    PICK_SELECTED=()
    PICK_DEFAULT=()
    [[ $ASSUME_YES -eq 1 ]] && return 0

    local rec s i l p e n=0 got
    local -a num=() want=()
    for rec in "${APP_ROWS[@]}"; do
        IFS='|' read -r s i l p e <<< "$rec"
        n=$((n + 1))
        num[$n]=$p
        if have_pkg "$p"; then
            want+=("$p")
            printf ' %2d) %-9s %-18s (installed)\n' "$n" "$s" "$l"
        else
            printf ' %2d) %-9s %-18s\n' "$n" "$s" "$l"
        fi
    done

    read -rp "apps to install (1,3,5 · all · enter to skip · q to stop): " got
    if [[ $got == q ]]; then
        printf 'stopped.\n'
        exit 1
    fi
    if [[ -z $got || $got == s ]]; then
        printf '  apps skipped\n'
        return 0
    fi
    if [[ $got == all ]]; then
        want=()
        for rec in "${APP_ROWS[@]}"; do
            IFS='|' read -r _ _ _ p _ <<< "$rec"
            want+=("$p")
        done
    else
        for n in ${got//,/ }; do
            [[ $n =~ ^[0-9]+$ && -n ${num[$n]:-} ]] || die "no such app number: $n"
            want+=("${num[$n]}")
        done
    fi
    select_apps "${want[*]}"

    # a section with exactly one installed app keeps it as that bind's default,
    # as the old checkbox picker did
    local c only
    for s in browser terminal editor; do
        c=0
        only=""
        for rec in "${APP_ROWS[@]}"; do
            IFS='|' read -r _ i _ p e <<< "$rec"
            [[ $i == "$s" ]] || continue
            have_pkg "$p" || continue
            c=$((c + 1))
            only=$p
        done
        if (( c == 1 )) && [[ -z ${PICK_DEFAULT[$s]:-} ]] && [[ " ${PICK_SELECTED[*]} " == *" $only "* ]]; then
            for rec in "${APP_ROWS[@]}"; do
                IFS='|' read -r _ i _ p e <<< "$rec"
                if [[ $p == "$only" ]]; then PICK_DEFAULT[$s]=$e; break; fi
            done
        fi
    done
}

# --apps: the same choice, named on the command line, for the installer window
# and for scripted runs. a section with exactly one app picked becomes that
# binding's default, as pressing d on it would
select_apps() {
    local want=${1//,/ } rec i p e s one
    local -A known=() exe_of=() sid_of=() picks=()
    PICK_SELECTED=()
    PICK_DEFAULT=()
    for rec in "${APP_ROWS[@]}"; do
        IFS='|' read -r s i _ p e <<< "$rec"
        known[$p]=1; exe_of[$p]=$e; sid_of[$p]=$i
    done
    for p in $want; do
        [[ -n ${known[$p]:-} ]] || die "unknown app: $p (./install.sh --list names them)"
        PICK_SELECTED+=("$p")
        picks[${sid_of[$p]}]+=" $p"
    done
    for s in browser terminal editor; do
        one=${picks[$s]:-}
        one=${one# }
        # no space left means one app, and a lone app is that bind's default
        if [[ -n $one && $one != *" "* ]]; then PICK_DEFAULT[$s]=${exe_of[$one]}; fi
    done
    (( ${#PICK_SELECTED[@]} )) && say "  apps: ${PICK_SELECTED[*]}" || true
}

# --look: the look checklist's ticks, named on the command line
select_look() {
    local want=${1//,/ } rec k
    local -A known=()
    LOOK_SELECTED=()
    for rec in "${LOOK_ROWS[@]}"; do
        IFS='|' read -r _ _ _ k _ <<< "$rec"
        known[$k]=1
    done
    for k in $want; do
        [[ -n ${known[$k]:-} ]] || die "unknown look item: $k (fastfetch, foot, kitty, spicetify)"
        LOOK_SELECTED[$k]=1
    done
    (( ${#LOOK_SELECTED[@]} )) && say "  look: ${!LOOK_SELECTED[*]}" || true
}

# rewrite the shipped app binds to the picker's defaults. only the line carrying
# the binding's unique id is edited; nothing else is reformatted. files is not
# here: it is lumen, part of the shell, and no pick installs it
apply_app_binds() {
    local f="$LUCID_DIR/keybinds.json" exec id
    [[ -f "$f" ]] || return 0

    exec=${PICK_DEFAULT[browser]:-}
    if [[ -n "$exec" ]]; then
        sed -i "/\"id\": \"browser\"/ s|\"lua\": \".*\"|\"lua\": \"specials.launch(\\\\\"special\\\\\", \\\\\"$exec\\\\\")\"|" "$f"
    fi

    for id in terminal editor; do
        exec=${PICK_DEFAULT[$id]:-}
        if [[ -n "$exec" ]]; then
            sed -i "/\"id\": \"$id\"/ s|\"cmd\": \"[^\"]*\"|\"cmd\": \"$exec\"|" "$f"
        fi
    done
}

missing=()
DEPS_OK=1

step "Resolving dependencies"

# a never-synced pacman database makes every -Si lookup fail, so real repo
# packages get misread as AUR and nothing installs. check against a package
# that is guaranteed present rather than trusting the db exists.
if ! pacman -Si bash &>/dev/null; then
    warn "your pacman database is empty or stale — package lookups will fail."
    warn "run this first, then re-run the installer:"
    warn "    sudo pacman -Syu"
    if ! ask "  Continue anyway (dependencies will likely be skipped)?"; then
        die "stopped. run 'sudo pacman -Syu' and try again."
    fi
fi

WANTED=("${PKG_REQUIRED[@]}" "${PKG_FEATURES[@]}")
[[ $WITH_HYPR -eq 1 || $WITH_LOOK -eq 1 ]] && WANTED+=("${PKG_HYPR[@]}")

# optional apps are chosen here and then join the same repo/AUR flow below.
# a fixed list on the command line makes the choice; otherwise the picker draws
# it, which needs a terminal and nobody else asking (the window and the in-shell
# updater answer their own questions, and a picker they cannot draw hangs them)
if [[ $WITH_APPS -eq 1 ]]; then
    if [[ -n "$APPS_GIVEN" ]]; then
        select_apps "$APPS_GIVEN"
    elif [[ $ASSUME_YES -eq 0 && -t 0 && -z "${LUCID_UPDATER:-}" ]]; then
        pick_apps
    fi
    if (( ${#PICK_SELECTED[@]} )); then
        WANTED+=("${PICK_SELECTED[@]}")
    fi
fi

# the whole want list: every package, installed or not, with why it is wanted.
# WANTED repeats a name when a picked app is one Lucid already needs, so each
# is shown once. missing is filled here, in the same pass, for the steps below
want_lines() {
    local p
    local -A shown=()
    local have=()
    missing=()
    for p in "${WANTED[@]}"; do
        [[ -n ${shown[$p]:-} ]] && continue
        shown[$p]=1
        if have_pkg "$p"; then
            have+=("$p")
        else
            missing+=("$p")
        fi
    done
    if (( ${#have[@]} )); then
        say "  already installed:"
        why_lines "${have[@]}"
    fi
    if (( ${#missing[@]} )); then
        say "  to install:"
        why_lines "${missing[@]}"
    fi
}

# lucid's spotify theme is a spicetify one, and the look puts it on: with
# spotify coming or already here, spicetify comes with it. one installed by its
# own script (into ~/.spicetify) counts
if [[ $WITH_LOOK -eq 1 ]] && ! command -v spicetify &>/dev/null && [[ ! -x "$HOME/.spicetify/spicetify" ]] \
    && { [[ " ${WANTED[*]} " == *" spotify "* ]] || have_pkg spotify; }; then
    WANTED+=(spicetify-cli)
fi

want_lines

if [[ ${#missing[@]} -eq 0 ]]; then
    say "  everything is already installed"
elif [[ $SKIP_DEPS -eq 1 ]]; then
    DEPS_OK=0
    say "  ${ylw}missing (--skip-deps, not installing):${r}"
else
    # split by what the configured repos actually carry, so one unresolvable
    # name can never take the whole batch down with it
    from_repo=(); from_aur=()
    for p in "${missing[@]}"; do
        if pacman -Si "$p" &>/dev/null; then from_repo+=("$p"); else from_aur+=("$p"); fi
    done

    [[ ${#from_repo[@]} -gt 0 ]] && say "  from the repos: ${from_repo[*]}"
    if (( ${#from_aur[@]} )); then
        say "  not in your repos, will come from the aur:"
        why_lines "${from_aur[@]}"
    fi

    if ask "  install these now?"; then
        if [[ ${#from_repo[@]} -gt 0 ]]; then
            if sudo pacman -S --needed --noconfirm "${from_repo[@]}"; then
                say "  repo packages installed"
            else
                DEPS_OK=0
                warn "some repo packages failed to install — continuing anyway"
            fi
        fi
        if [[ ${#from_aur[@]} -gt 0 ]]; then
            if [[ -n "$AUR" ]]; then
                # one at a time: a single bad name shouldn't block the rest
                for p in "${from_aur[@]}"; do
                    "$AUR" -S --needed --noconfirm "$p" || {
                        DEPS_OK=0; warn "could not install $p"
                    }
                done
            else
                DEPS_OK=0
                warn "no AUR helper (paru/yay) — install manually:"
                why_lines "${from_aur[@]}"
            fi
        fi
    else
        DEPS_OK=0
        warn "skipping. features backed by the missing packages will not work."
    fi
fi

# --------------------------------------------------------------- the shell

step "Installing the shell"

# the desktop to send you back to. under Hyprland it says Hyprland was all
[[ -z "${XDG_CURRENT_DESKTOP:-}" ]] || remember desktop "${XDG_CURRENT_DESKTOP##*:}"

if [[ "$SRC" == "$SHELL_DIR" ]]; then
    say "  already at $SHELL_DIR, installing in place"
else
    if [[ -e "$SHELL_DIR" ]]; then
        BACKUP="$SHELL_DIR.backup-$STAMP"
        say "  existing config found, moving it to ${dim}$BACKUP${r}"
        mv "$SHELL_DIR" "$BACKUP"
    fi
    mkdir -p "$SHELL_DIR"
    # everything but the repo's own scaffolding. runtime state is excluded
    # too, so the copy can never carry another machine's settings, pins or
    # api keys — those come from defaults/ in the seed step below
    tar -C "$SRC" -cf - \
        --exclude='.git' --exclude='.github' --exclude='.claude' \
        --exclude='support' --exclude='defaults' --exclude='__pycache__' \
        --exclude='wallpapers' --exclude='*.orig' --exclude='*.rej' \
        --exclude='install.sh' --exclude='uninstall.sh' --exclude='installer.qml' \
        --exclude='README.md' --exclude='LICENSE' --exclude='.gitignore' \
        --exclude='./lucidprefs/prefs.json' \
        --exclude='./lucidbar/blur.json' \
        --exclude='./lucidbar/chrono.json' \
        --exclude='./lucidbar/alarms.json' \
        --exclude='./lucidbar/clock_reminders.json' \
        --exclude='./lucidbar/mpris_shazam.json' \
        --exclude='./luciddocks/pinned.json' \
        --exclude='./luciddocks/usage.json' \
        --exclude='./luciddocks/wallpaper.json' \
        --exclude='./lucidmoji/config.json' \
        --exclude='./lucidmoji/state.json' \
        --exclude='./lucidkeys/state.json' \
        --exclude='./lucidwidgets/widgets.json' \
        --exclude='./luciddesktop/icons.json' \
        . | tar -C "$SHELL_DIR" -xf -
    say "  shell files -> $SHELL_DIR"
fi

# a git checkout knows its commit, so the in-shell updater can tell whether a
# beta build is newer than this one. the updater records its own installs
if [[ -z "${LUCID_UPDATER:-}" ]] && SHA="$(git -C "$SRC" rev-parse HEAD 2>/dev/null)"; then
    mkdir -p "$HOME/.cache/quickshell/lucid-update"
    printf '{"channel": "git", "ref": "%s", "sha": "%s", "version": "%s", "at": %s000}\n' \
        "$SHA" "$SHA" "$VERSION" "$(date +%s)" > "$HOME/.cache/quickshell/lucid-update/installed.json"
fi

# lumen, lucid's file manager, runs as a quickshell of its own. its desktop
# entry puts it in the app launcher and gives the dock its icon; it opens
# folders, and every app's open and save dialog comes to it through the
# portal. one still running holds the old files, so it goes first, unless it
# is in the middle of a copy: the portal restart starts the new one, and an old
# one still answering would leave the portal with no file dialogs at all
if [[ -x "$SHELL_DIR/lucidlumen/lumen" ]]; then
    "$SHELL_DIR/lucidlumen/lumen" --quit-if-idle || true
    "$SHELL_DIR/lucidlumen/lumen" --default && say "  lumen -> app launcher, opens folders"
    "$SHELL_DIR/lucidlumen/lumen" --portal && say "  lumen -> every app's file dialog"
fi

# lens, lucid's picture viewer, is a quickshell of its own as well. its desktop
# entry puts it in the app launcher and makes it what opens pictures. one left
# running with no window holds the old files, so it goes first
if [[ -x "$SHELL_DIR/lucidlens/lens" ]]; then
    "$SHELL_DIR/lucidlens/lens" --quit-if-idle || true
    "$SHELL_DIR/lucidlens/lens" --default && say "  lens -> app launcher, opens pictures"
fi

# clock, lucid's clock app, is a quickshell of its own too. alarms, timers and
# reminders ring from the shell, so it can stay closed; its desktop entry puts it
# in the app launcher with its pages as actions. one left running with no window
# holds the old files, so it goes first
if [[ -x "$SHELL_DIR/lucidclock/clock" ]]; then
    "$SHELL_DIR/lucidclock/clock" --quit-if-idle || true
    "$SHELL_DIR/lucidclock/clock" --install && say "  clock -> app launcher"
fi

# print, the printers app, the same way
if [[ -x "$SHELL_DIR/lucidprint/print" ]]; then
    "$SHELL_DIR/lucidprint/print" --quit-if-idle || true
    "$SHELL_DIR/lucidprint/print" --install && say "  print -> app launcher"
fi

# the settings window is part of the shell's own process, so it carries
# quickshell's app id and can't have one of its own. a desktop entry is found by
# that id and yours wins over the system's, so this one is what names it and gives
# it its icon in the dock, the launcher, the window switcher and the bar
if [[ -f "$SHELL_DIR/lucidprefs/settings.svg" ]]; then
    APPS_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
    mkdir -p "$APPS_DIR"
    cat > "$APPS_DIR/org.quickshell.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Lucid Settings
Comment=Change how Lucid looks and works
Exec=qs ipc call settings open
Icon=$SHELL_DIR/lucidprefs/settings.svg
Terminal=false
Categories=Settings;DesktopSettings;
Keywords=settings;preferences;options;configure;
EOF
    say "  lucid settings -> app launcher, its own icon"
fi

# the shell loads its bundled font itself, but the apps the environment page
# dresses (and its font picker) only see what fontconfig knows. google sans
# flex is the OFL release, so it may ship; the proprietary google sans may not
if [[ -f "$SRC/assets/fonts/GoogleSansFlex.ttf" ]]; then
    FONT_DIR="$HOME/.local/share/fonts/lucid"
    mkdir -p "$FONT_DIR"
    install -m644 "$SRC/assets/fonts/GoogleSansFlex.ttf" "$FONT_DIR/GoogleSansFlex.ttf"
    install -m644 "$SRC/assets/fonts/OFL-GoogleSansFlex.txt" "$FONT_DIR/OFL-GoogleSansFlex.txt"
    fc-cache -f "$FONT_DIR" &>/dev/null || true
    say "  google sans flex -> $FONT_DIR"
fi

# the launcher sits outside the shell tree so autostart can reach it whether or
# not the Hyprland config was installed. it picks the Qt scene graph backend
# before exec'ing quickshell — see support/lucid/launch-shell.sh
if [[ -f "$SRC/support/lucid/launch-shell.sh" ]]; then
    mkdir -p "$LUCID_DIR"
    install -m755 "$SRC/support/lucid/launch-shell.sh" "$LUCID_DIR/launch-shell.sh"
    say "  shell launcher -> $LUCID_DIR/launch-shell.sh"
else
    warn "support/lucid/launch-shell.sh missing, autostart will run quickshell directly"
fi

# state files. a re-run keeps your settings: anything already in place wins,
# then whatever the previous install left in the backup, and only failing both
# does the shipped default get written
seed() {
    local src="$SRC/defaults/$1" dest="$SHELL_DIR/$2"
    mkdir -p "$(dirname "$dest")"
    if [[ -s "$dest" ]]; then
        say "  ${dim}keeping existing $2${r}"
    elif [[ -n "$BACKUP" && -s "$BACKUP/$2" ]]; then
        cp "$BACKUP/$2" "$dest"
        say "  carried over $2"
    else
        cp "$src" "$dest"
        say "  seeded $2"
    fi
}

# pinned dock apps are detected rather than shipped: a fixed list pins apps the
# machine does not have, and the dock can only draw a letter tile for those
detect_pinned() {
    local dirs=(
        /usr/share/applications
        "$HOME/.local/share/applications"
        /var/lib/flatpak/exports/share/applications
        "$HOME/.local/share/flatpak/exports/share/applications"
    )
    # the shipped dock lineup, in dock order. one entry per slot and first
    # match wins, so a machine without Lucid's default app still gets that
    # slot filled by whatever equivalent it does have
    local slots=(
        "zen zen-browser app.zen_browser.zen firefox librewolf chromium brave-browser google-chrome-stable"
        "vscodium codium code code-oss com.visualstudio.code zed dev.zed.Zed"
        "spotify com.spotify.Client spotify-launcher"
        "vesktop dev.vencord.Vesktop discord com.discordapp.Discord webcord"
        "lucid.lumen"
        "steam com.valvesoftware.Steam"
        "proton.vpn.app.gtk protonvpn-app"
        "kitty alacritty foot org.wezfurlong.wezterm Alacritty com.mitchellh.ghostty"
    )
    local out="" found=0
    for slot in "${slots[@]}"; do
        for cand in $slot; do
            local f=""
            for d in "${dirs[@]}"; do
                [[ -f "$d/$cand.desktop" ]] && { f="$d/$cand.desktop"; break; }
            done
            [[ -n "$f" ]] || continue

            local name icon exec wm
            name=$(sed -n 's/^Name=//p'           "$f" | head -n1)
            icon=$(sed -n 's/^Icon=//p'           "$f" | head -n1)
            # strip desktop field codes, then drop any option left holding
            # nothing (Exec=spotify --uri=%u would otherwise pin "--uri=")
            exec=$(sed -n 's/^Exec=//p' "$f" | head -n1 \
                | sed -E 's/%[fFuUdDnNickvm]//g; s/ +-[^ ]*=( |$)/\1/g; s/  +/ /g; s/ +$//')
            wm=$(  sed -n 's/^StartupWMClass=//p' "$f" | head -n1)
            [[ -n "$name" && -n "$exec" ]] || continue
            # StartupWMClass is an X11 hint. a wayland-native app reports its
            # application-id instead, which is the reverse-dns desktop name -
            # trusting the hint there pins an id no window ever matches
            if [[ "$cand" == *.*.* ]]; then
                wm="$cand"
            else
                [[ -n "$wm" ]] || wm="$cand"
            fi
            [[ -n "$icon" ]] || icon="$cand"
            # escape for json
            esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
            [[ $found -eq 1 ]] && out+=","
            out+=$(printf '\n        {\n            "appId": "%s",\n            "appKey": "%s",\n            "command": "%s",\n            "iconName": "%s",\n            "name": "%s"\n        }' \
                "$(esc "$wm")" "$(esc "$cand")" "$(esc "$exec")" "$(esc "$icon")" "$(esc "$name")")
            found=1
            break
        done
    done
    [[ $found -eq 1 ]] || return 1
    printf '{\n    "pinnedApps": [%s\n    ]\n}\n' "$out"
}

seed_pinned() {
    local dest="$SHELL_DIR/luciddocks/pinned.json"
    mkdir -p "$(dirname "$dest")"
    if [[ -s "$dest" ]]; then
        say "  ${dim}keeping existing luciddocks/pinned.json${r}"
    elif [[ -n "$BACKUP" && -s "$BACKUP/luciddocks/pinned.json" ]]; then
        cp "$BACKUP/luciddocks/pinned.json" "$dest"
        say "  carried over luciddocks/pinned.json"
    elif [[ $WITH_APPS -eq 0 ]]; then
        rm -f "$dest.tmp"
        printf '{\n    "pinnedApps": []\n}\n' > "$dest"
        say "  dock left unpinned (--no-apps)"
    elif detect_pinned > "$dest.tmp" 2>/dev/null && [[ -s "$dest.tmp" ]]; then
        mv "$dest.tmp" "$dest"
        say "  pinned $(grep -c '"appId"' "$dest") installed apps to the dock"
    else
        rm -f "$dest.tmp"
        cp "$SRC/defaults/pinned.json" "$dest"
        say "  seeded luciddocks/pinned.json (defaults)"
    fi
    # SUPER+E opened thunar before lumen; a pin still on thunar is the old
    # default rather than a choice, so it becomes lumen
    if grep -qE '"appId"[[:space:]]*:[[:space:]]*"thunar"' "$dest" 2>/dev/null; then
        if python3 - "$dest" <<'PY'
import json, sys
path = sys.argv[1]
lumen = {"appId": "lucid.lumen", "appKey": "lucid.lumen",
         "command": '"$HOME/.config/quickshell/lucidlumen/lumen"',
         "iconName": "system-file-manager", "name": "Lumen"}
data = json.load(open(path, encoding="utf-8"))
apps = data.get("pinnedApps", []) if isinstance(data, dict) else data
hits = [i for i, a in enumerate(apps) if isinstance(a, dict) and a.get("appId") == "thunar"]
if not hits:
    sys.exit(1)
for i in hits:
    apps[i] = lumen
open(path, "w", encoding="utf-8").write(json.dumps(data, indent=4) + "\n")
PY
        then
            say "  the thunar dock pin is lumen now"
        fi
    fi
}

seed prefs.json            lucidprefs/prefs.json
seed blur.json             lucidbar/blur.json
seed clock_reminders.json  lucidbar/clock_reminders.json
seed mpris_shazam.json     lucidbar/mpris_shazam.json
seed_pinned
seed usage.json            luciddocks/usage.json
seed wallpaper.json        luciddocks/wallpaper.json
seed moji-config.json      lucidmoji/config.json
seed moji-state.json       lucidmoji/state.json
seed keys-state.json       lucidkeys/state.json
seed widgets.json          lucidwidgets/widgets.json
# where the desktop icons sit, the timers and stopwatch that are running, and
# the clock app's alarms have no shipped default: they are only carried over.
# left behind in the backup, an update would silence every alarm you had set
for state in luciddesktop/icons.json lucidbar/chrono.json lucidbar/alarms.json; do
    if [[ ! -s "$SHELL_DIR/$state" && -n "$BACKUP" && -s "$BACKUP/$state" ]]; then
        mkdir -p "$(dirname "$SHELL_DIR/$state")"
        cp "$BACKUP/$state" "$SHELL_DIR/$state"
        say "  carried over $state"
    fi
done

# the media visualiser runs `cava -p ~/.config/cava/quickshell.conf`. without
# that file cava falls back to its own defaults, which emit ncurses output
# instead of the raw ascii frames the bar strip parses - the strip then reads
# one enormous bar and draws it as a circle across the whole popup. not part of
# --no-look: this backs a shell feature, it is not a taste preference.
CAVA_CFG="$HOME/.config/cava/quickshell.conf"
mkdir -p "$(dirname "$CAVA_CFG")"
if [[ ! -f "$CAVA_CFG" ]]; then
    cp "$SRC/support/cava/quickshell.conf" "$CAVA_CFG"
    say "  cava visualiser config -> ~/.config/cava/quickshell.conf"
elif cmp -s "$SRC/support/cava/quickshell.conf" "$CAVA_CFG"; then
    say "  ${dim}keeping cava/quickshell.conf${r}"
else
    cp "$CAVA_CFG" "$CAVA_CFG.backup-$STAMP"
    cp "$SRC/support/cava/quickshell.conf" "$CAVA_CFG"
    say "  cava/quickshell.conf refreshed (yours -> quickshell.conf.backup-$STAMP)"
fi

# the Environment page writes the Qt half of the appearance - style, icon theme
# and fonts - into qt6ct.conf, and the shipped modules/env.lua exports
# QT_QPA_PLATFORMTHEME=qt6ct so Qt apps read it. envtool.py deliberately never
# creates that file: it refuses to conjure a config for a toolkit the machine
# does not use. so on a fresh machine the page's Qt switch is a silent no-op
# until something writes one. minimal on purpose - the page fills in the style,
# icons and fonts itself on the first apply. its file dialogs are lumen's,
# through the portal, like every other app's (lucidlumen/lumen --portal).
QT6CT_CFG="$HOME/.config/qt6ct/qt6ct.conf"
if ! command -v qt6ct &>/dev/null; then
    say "  ${dim}qt6ct is not installed - the Environment page will skip Qt${r}"
elif [[ -f "$QT6CT_CFG" ]]; then
    say "  ${dim}keeping qt6ct/qt6ct.conf${r}"
else
    mkdir -p "$(dirname "$QT6CT_CFG")"
    printf '[Appearance]\nstyle=Fusion\nstandard_dialogs=xdgdesktopportal\n' > "$QT6CT_CFG"
    say "  qt6ct.conf -> ~/.config/qt6ct/qt6ct.conf"
fi

# --------------------------------------------------- notification ownership

# org.freedesktop.Notifications is a single-owner D-Bus name and Lucid's bar
# serves it. Any other notification daemon that is merely *installed* can be
# D-Bus-activated the moment something posts a notification - it does not have
# to be autostarted - and whoever claims the name first keeps it for the whole
# session. Lose that race and Lucid's toasts silently never appear: you get the
# other daemon's notification instead, while the bar looks perfectly fine.

step "Checking who serves notifications"

NOTIFY_RIVALS=()
for f in /usr/share/dbus-1/services/*.service "$HOME/.local/share/dbus-1/services/"*.service; do
    [[ -f "$f" ]] || continue
    grep -q '^Name=org.freedesktop.Notifications' "$f" || continue
    grep -qi 'quickshell' "$f" && continue
    NOTIFY_RIVALS+=("$f")
done

if [[ ${#NOTIFY_RIVALS[@]} -eq 0 ]]; then
    say "  ${dim}nothing else claims the name — Lucid's notifications win${r}"
else
    for f in "${NOTIFY_RIVALS[@]}"; do
        unit=$(sed -n 's/^SystemdService=//p' "$f" | head -n1)
        exe=$(sed -n 's/^Exec=//p' "$f" | head -n1 | awk '{print $1}')
        say "  ${ylw}$(basename "$exe")${r} also claims org.freedesktop.Notifications"
        say "  ${dim}($f)${r}"
    done
    say "  D-Bus starts it on the first notification, and it then keeps the"
    say "  name for the session — Lucid's own notifications never show."

    if ask "  Stop it taking over?"; then
        for f in "${NOTIFY_RIVALS[@]}"; do
            unit=$(sed -n 's/^SystemdService=//p' "$f" | head -n1)
            exe=$(sed -n 's/^Exec=//p' "$f" | head -n1 | awk '{print $1}')
            base=$(basename "$exe")
            if [[ -n "$unit" ]] && command -v systemctl &>/dev/null; then
                systemctl --user mask "$unit" &>/dev/null \
                    && say "  masked $unit (undo: systemctl --user unmask $unit)" \
                    || warn "  could not mask $unit — uninstall $base instead"
            else
                warn "  $base has no systemd unit to mask — uninstall it to be rid of it"
            fi
            # it may already hold the name in this session; the mask only
            # stops the next activation, so drop the running one too
            if pgrep -x "$base" &>/dev/null; then
                pkill -x "$base" &>/dev/null || true
                say "  stopped the running $base"
            fi
        done
        say "  ${dim}restart Lucid (or log back in) so it claims the name${r}"
    else
        warn "  left alone — expect its notifications instead of Lucid's"
    fi
fi

# ------------------------------------------------------------------ hyprland

# binds, window rules, blur, animations and autostart. this is a whole session
# config, so an existing one is always backed up first and replacing it is a
# question - except when it is Lucid's own from an earlier run, which is just
# refreshed. kept out of the theming step: the modules read no palette, so
# --no-theming should not cost you the binds.
HYPR_DIR="$HOME/.config/hypr"
HYPR_LUA_INSTALLED=0

# one of Lucid's modules into a hyprland.lua that is not Lucid's own: the file,
# and its require line once, the config backed up before its first change
add_hypr_module() {
    local name=$1 from=$2
    mkdir -p "$HYPR_DIR/modules"
    cp "$from" "$HYPR_DIR/modules/$name.lua"
    if grep -qF "require(\"modules.$name\")" "$HYPR_DIR/hyprland.lua"; then
        say "  ${dim}hyprland.lua already requires modules.$name${r}"
    else
        [[ -f "$HYPR_DIR/hyprland.lua.backup-$STAMP" ]] \
            || cp "$HYPR_DIR/hyprland.lua" "$HYPR_DIR/hyprland.lua.backup-$STAMP"
        printf '\nrequire("modules.%s")\n' "$name" >> "$HYPR_DIR/hyprland.lua"
        say "  hyprland.lua now requires modules.$name"
    fi
}

# what each module was when Lucid installed it, so a refresh can tell a module
# you changed from one an older release shipped
HYPR_SHIPPED="$HYPR_DIR/modules/.lucid-shipped"

if [[ $WITH_HYPR -eq 1 ]]; then
    step "Setting up Hyprland"

    HAS_HYPR_CFG=0
    [[ -f "$HYPR_DIR/hyprland.lua" || -f "$HYPR_DIR/hyprland.conf" ]] && HAS_HYPR_CFG=1

    # a config we installed on an earlier run is not "someone else's config":
    # without telling them apart, a re-run asks to replace Lucid's own setup and
    # then tells you to add binds you already have
    HYPR_IS_LUCID=0
    if [[ -f "$HYPR_DIR/modules/binds.lua" ]] && grep -q 'qs ipc call' "$HYPR_DIR/modules/binds.lua" 2>/dev/null; then
        HYPR_IS_LUCID=1
    fi

    DO_HYPR=1
    if [[ $HYPR_IS_LUCID -eq 1 ]]; then
        say "  ${dim}already Lucid's — refreshing it${r}"
    elif [[ $HAS_HYPR_CFG -eq 1 && $HYPR_FORCE -eq 0 ]]; then
        say "  you already have a Hyprland config. Lucid's brings the binds,"
        say "  window rules, blur and animations, and yours is backed up first."
        if ! ask "  Replace it with Lucid's?"; then
            DO_HYPR=0
            say "  ${dim}left alone — re-run with --with-hypr to change your mind${r}"
        fi
    fi

    # the lua config only exists from Hyprland 0.55. an older one reads
    # hyprland.conf and ignores hyprland.lua, so replacing the config would
    # leave it with nothing but its own defaults - worth asking first.
    # `hyprctl version` prints "Hyprland 0.54.0 built from ..." with no v,
    # so the number is taken bare and compared as a number
    if [[ $DO_HYPR -eq 1 ]] && command -v hyprctl &>/dev/null; then
        HYPR_VER=$(hyprctl version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
        if [[ -n "$HYPR_VER" ]]; then
            IFS=. read -r hv_major hv_minor _ <<< "$HYPR_VER"
            if (( hv_major == 0 && hv_minor < 55 )); then
                warn "  Hyprland $HYPR_VER predates the lua config (0.55+) — it will ignore hyprland.lua"
                if ! ask "  Install it anyway?"; then
                    DO_HYPR=0
                    say "  ${dim}left alone — update Hyprland, then re-run with --with-hypr${r}"
                fi
            fi
        fi
    fi

    # a config of your own still gets the one module lumen's file dialogs need
    # (modules/lumen.lua): every app's open and save dialog is lumen either way,
    # and without it they tile and gtk 3 apps keep their own
    if [[ $DO_HYPR -eq 0 && -f "$HYPR_DIR/hyprland.lua" ]]; then
        add_hypr_module lumen "$SRC/support/hypr/modules/lumen.lua"
    fi

    if [[ $DO_HYPR -eq 1 ]]; then
        if [[ $HAS_HYPR_CFG -eq 1 ]]; then
            cp -r "$HYPR_DIR" "$HYPR_DIR.backup-$STAMP"
            say "  your hypr config -> $HYPR_DIR.backup-$STAMP"
        fi
        # none: Hyprland writes its own default once Lucid's is moved aside
        if [[ $HYPR_IS_LUCID -eq 0 ]]; then
            if [[ $HAS_HYPR_CFG -eq 1 ]]; then remember hypr "$HYPR_DIR.backup-$STAMP"; else remember hypr none; fi
        fi
        mkdir -p "$HYPR_DIR/modules" "$HYPR_DIR/scripts"
        # on a refresh every module is checked against the one in place, so it
        # can say what it changed: a module new in this release, one a release
        # changed, and one you edited yourself, which is replaced as well but
        # named, its edit kept in the backup. the modules Settings writes
        # (lucid-*.lua) are not Lucid's to ship and are never touched
        hypr_new=(); hypr_changed=(); hypr_edited=(); hypr_same=0
        if [[ $HYPR_IS_LUCID -eq 1 ]]; then
            for f in "$SRC/support/hypr/modules/"*.lua; do
                m=$(basename "$f")
                if [[ ! -f "$HYPR_DIR/modules/$m" ]]; then
                    hypr_new+=("$m")
                elif cmp -s "$f" "$HYPR_DIR/modules/$m"; then
                    hypr_same=$((hypr_same + 1))
                elif [[ -f "$HYPR_SHIPPED" ]] \
                     && ! grep -qxF "$(sha256sum < "$HYPR_DIR/modules/$m" | cut -d' ' -f1)  $m" "$HYPR_SHIPPED"; then
                    hypr_edited+=("$m")
                else
                    hypr_changed+=("$m")
                fi
            done
        fi
        cp "$SRC/support/hypr/hyprland.lua" "$HYPR_DIR/hyprland.lua"
        cp "$SRC/support/hypr/modules/"*.lua "$HYPR_DIR/modules/"
        (cd "$SRC/support/hypr/modules" && sha256sum -- *.lua) > "$HYPR_SHIPPED"
        install -m755 "$SRC/support/hypr/scripts/reload.sh" "$HYPR_DIR/scripts/reload.sh"
        # the keyboard already typed on, so Hyprland does not start in US:
        # GNOME's input sources, else KDE's, else the system's. Settings > Input still wins
        KB_LAYOUT=""; KB_VARIANT=""
        kb_gnome=$(gsettings get org.gnome.desktop.input-sources sources 2>/dev/null | grep -o "'xkb', '[^']*'" | cut -d"'" -f4 || true)
        if [[ -n "$kb_gnome" ]]; then
            # us+intl is layout us, variant intl
            while read -r e; do
                KB_LAYOUT+=",${e%%+*}"
                if [[ $e == *+* ]]; then KB_VARIANT+=",${e#*+}"; else KB_VARIANT+=","; fi
            done <<< "$kb_gnome"
            KB_LAYOUT=${KB_LAYOUT#,}; KB_VARIANT=${KB_VARIANT#,}
        elif grep -qs '^LayoutList=.' "$HOME/.config/kxkbrc"; then
            KB_LAYOUT=$(sed -n 's/^LayoutList=//p' "$HOME/.config/kxkbrc" | head -1)
            KB_VARIANT=$(sed -n 's/^VariantList=//p' "$HOME/.config/kxkbrc" | head -1)
        else
            KB_LAYOUT=$(localectl status 2>/dev/null | sed -n 's/^ *X11 Layout: //p' || true)
            KB_VARIANT=$(localectl status 2>/dev/null | sed -n 's/^ *X11 Variant: //p' || true)
        fi
        # xkb names only, since they go into a sed and a lua string
        if [[ $KB_LAYOUT =~ ^[A-Za-z0-9_,-]+$ && $KB_VARIANT =~ ^[A-Za-z0-9_,-]*$ && "$KB_LAYOUT/$KB_VARIANT" != "us/" ]]; then
            sed -i -E "s/^([[:space:]]*kb_layout  = )\"[^\"]*\"/\1\"$KB_LAYOUT\"/; s/^([[:space:]]*kb_variant = )\"[^\"]*\"/\1\"$KB_VARIANT\"/" "$HYPR_DIR/modules/input.lua"
            say "  keyboard        $KB_LAYOUT, as on this system"
        fi
        # a hyprland.conf left beside hyprland.lua is ambiguous - Hyprland
        # reads one of them and you cannot tell which, so the install looks
        # like it did nothing. the full directory is already backed up above
        if [[ -f "$HYPR_DIR/hyprland.conf" ]]; then
            mv "$HYPR_DIR/hyprland.conf" "$HYPR_DIR/hyprland.conf.replaced-$STAMP"
            say "  hyprland.conf -> hyprland.conf.replaced-$STAMP (lua config wins now)"
            # a lua config cannot source a .conf, so whatever the old config
            # pulled in - hyprmod's hyprland-gui.conf, a file of your own -
            # stops being read here. name them, so the settings that vanish
            # with them are not a mystery: each needs a lua module in its
            # place (hyprmod adds require("hyprland-gui") when re-run)
            sourced=()
            while IFS= read -r f; do
                [[ -n "$f" ]] && sourced+=("$f")
            done < <(sed -nE 's/^[[:space:]]*source[[:space:]]*=[[:space:]]*//p' \
                        "$HYPR_DIR/hyprland.conf.replaced-$STAMP" \
                     | sed -E 's/[[:space:]]*#.*$//; s/[[:space:]]+$//' || true)
            if (( ${#sourced[@]} )); then
                warn "  it sourced ${#sourced[@]} file(s) that hyprland.lua will not read:"
                for f in "${sourced[@]}"; do
                    say "    $f"
                done
                say "  ${dim}a lua config cannot source .conf files. whatever wrote those needs a lua module instead — hyprmod: re-run it and accept its require(\"hyprland-gui\") line${r}"
            fi
        fi
        HYPR_LUA_INSTALLED=1
        if [[ $HYPR_IS_LUCID -eq 1 ]]; then
            say "  checked all $(ls "$SRC/support/hypr/modules/"*.lua | wc -l) modules: $hypr_same already current"
            (( ${#hypr_new[@]} )) && say "  new:     ${hypr_new[*]}"
            (( ${#hypr_changed[@]} )) && say "  updated: ${hypr_changed[*]}"
            if (( ${#hypr_edited[@]} )); then
                warn "  you had edited ${hypr_edited[*]} — now Lucid's again"
                say "  ${dim}your versions are in $HYPR_DIR.backup-$STAMP/modules${r}"
            fi
        else
            say "  hyprland.lua + $(ls "$SRC/support/hypr/modules/"*.lua | wc -l) modules -> $HYPR_DIR"
        fi
        say "  ${dim}binds, window rules, blur, animations and autostart come with it${r}"
        # a refresh replaces hyprland.lua whole, but a require added to it
        # since the last run - hyprmod's require("hyprland-gui"), a module
        # of your own - is not Lucid's to drop. those lines go back in,
        # after Lucid's, so what they set still wins. only on a refresh:
        # a config replaced on request was meant to go
        if [[ $HYPR_IS_LUCID -eq 1 && -f "$HYPR_DIR.backup-$STAMP/hyprland.lua" ]]; then
            carried=()
            while IFS= read -r line; do
                grep -qxF -- "$line" "$HYPR_DIR/hyprland.lua" && continue
                printf '%s\n' "${carried[@]:-}" | grep -qxF -- "$line" && continue
                carried+=("$line")
            done < <(grep -E '^[[:space:]]*(pcall[[:space:]]*\([[:space:]]*)?(require|dofile)[[:space:]]*[(,]' \
                        "$HYPR_DIR.backup-$STAMP/hyprland.lua" || true)
            if (( ${#carried[@]} )); then
                {
                    printf '\n-- kept by the Lucid installer: these were added to hyprland.lua after it was installed\n'
                    printf '%s\n' "${carried[@]}"
                } >> "$HYPR_DIR/hyprland.lua"
                say "  kept ${#carried[@]} require line(s) added to hyprland.lua since the last install"
            fi
        fi

        # modules/binds.lua binds from this list, which Settings -> Keybinds
        # edits. an existing one is yours and survives the refresh
        mkdir -p "$LUCID_DIR"
        if [[ -s "$LUCID_DIR/keybinds.json" ]]; then
            say "  ${dim}keeping existing $LUCID_DIR/keybinds.json${r}"
            # SUPER+E ran nautilus (and, before that, thunar) before lumen. still
            # set to one of those it is the old default rather than a choice, so
            # it opens lumen now; a file manager you picked yourself stays
            if grep -qE '"cmd"[[:space:]]*:[[:space:]]*"(nautilus( --new-window)?|thunar)"' "$LUCID_DIR/keybinds.json"; then
                # the file is one bind a line, as Settings writes it, so only that
                # line changes and the rest of the file stays exactly as it was
                if python3 - "$LUCID_DIR/keybinds.json" <<'PY'
import json, re, sys
path = sys.argv[1]
lumen = "$HOME/.config/quickshell/lucidlumen/lumen"
lines = open(path, encoding="utf-8").read().split("\n")
cmd = re.compile(r'("cmd"\s*:\s*)"(nautilus( --new-window)?|thunar)"')
hits = [i for i, l in enumerate(lines) if re.search(r'"id"\s*:\s*"files"', l) and cmd.search(l)]
if len(hits) != 1:
    sys.exit(1)
lines[hits[0]] = cmd.sub(lambda m: m.group(1) + json.dumps(lumen), lines[hits[0]], count=1)
text = "\n".join(lines)
data = json.loads(text)
binds = data.get("binds", []) if isinstance(data, dict) else data
if not any(isinstance(b, dict) and b.get("id") == "files" and b.get("cmd") == lumen for b in binds):
    sys.exit(1)
open(path, "w", encoding="utf-8").write(text)
PY
                then
                    say "  SUPER+E opens lumen now (it opened nautilus or thunar)"
                else
                    say "  ${dim}SUPER+E still opens nautilus or thunar; Settings > Keybinds can point it at lumen${r}"
                fi
            fi
            # SUPER+V only toggled floating before it gave a window a size. still
            # that plain toggle it is the old default rather than a choice, so it
            # takes the shipped one; a float bind you changed yourself stays
            if python3 - "$LUCID_DIR/keybinds.json" "$SRC/support/hypr/keybinds.json" <<'PY'
import json, re, sys
path, shipped = sys.argv[1:3]
old = json.dumps('hl.dsp.window.float({ action = "toggle" })')
new = next(b["lua"] for b in json.load(open(shipped, encoding="utf-8"))["binds"] if b.get("id") == "float")
lines = open(path, encoding="utf-8").read().split("\n")
hits = [i for i, l in enumerate(lines) if re.search(r'"id"\s*:\s*"float"', l) and old in l]
if len(hits) != 1:
    sys.exit(1)
lines[hits[0]] = lines[hits[0]].replace(old, json.dumps(new), 1)
text = "\n".join(lines)
json.loads(text)
open(path, "w", encoding="utf-8").write(text)
PY
            then
                say "  floating a window now sets it to 1366x768, centred"
            fi
            # Media keys used bare playerctl, whose implicit player is just the
            # first MPRIS name. With a paused browser before Spotify, play/pause
            # went to the browser even while Lucid showed Spotify. Still on those
            # exact shipped commands they follow Lucid's selected player now; a
            # media command the user changed themselves stays untouched.
            if python3 - "$LUCID_DIR/keybinds.json" "$SRC/support/hypr/keybinds.json" <<'PY'
import json, re, sys
path, shipped = sys.argv[1:3]
old = {
    "xf86-next": "playerctl next",
    "xf86-pause": "playerctl play-pause",
    "xf86-play": "playerctl play-pause",
    "xf86-prev": "playerctl previous",
}
new = {b["id"]: b["cmd"] for b in json.load(open(shipped, encoding="utf-8"))["binds"] if b.get("id") in old}
text = open(path, encoding="utf-8").read()
data = json.loads(text)
binds = data.get("binds", []) if isinstance(data, dict) else data
changed = [bind_id for bind_id, old_cmd in old.items()
           if any(isinstance(b, dict) and b.get("id") == bind_id and b.get("cmd") == old_cmd for b in binds)]
if not changed:
    sys.exit(1)
for bind_id in changed:
    # Stop before another entry's id, so formatting and every other field stay
    # byte-for-byte as they were even when an object spans several lines.
    pattern = re.compile(r'("id"\s*:\s*' + re.escape(json.dumps(bind_id))
                         + r'(?:(?!"id"\s*:).)*?"cmd"\s*:\s*)'
                         + re.escape(json.dumps(old[bind_id])), re.S)
    text, count = pattern.subn(lambda m: m.group(1) + json.dumps(new[bind_id]), text, count=1)
    if count != 1:
        sys.exit(1)
data = json.loads(text)
binds = data.get("binds", []) if isinstance(data, dict) else data
for bind_id in changed:
    if not any(isinstance(b, dict) and b.get("id") == bind_id and b.get("cmd") == new[bind_id] for b in binds):
        sys.exit(1)
open(path, "w", encoding="utf-8").write(text)
PY
            then
                say "  media keys follow Lucid's active player now"
            fi
            # Region capture used SUPER+SHIFT+S before the scratchpad took that
            # combination. If it is still the exact old capture default, move it
            # to Print as the shipped list does; either bind changed by hand stays.
            if python3 - "$LUCID_DIR/keybinds.json" "$SRC/support/hypr/keybinds.json" <<'PY'
import json, re, sys
path, shipped = sys.argv[1:3]
text = open(path, encoding="utf-8").read()
data = json.loads(text)
binds = data.get("binds", []) if isinstance(data, dict) else data
old_keys = "SUPER + SHIFT + S"
old_cmd = "qs ipc call snap toggle"
target = next(b for b in json.load(open(shipped, encoding="utf-8"))["binds"] if b.get("id") == "snap-region")
old = next((b for b in binds if isinstance(b, dict) and b.get("id") == "snap-region"
            and b.get("keys") == old_keys and b.get("cmd") == old_cmd), None)
if old is None or not any(isinstance(b, dict) and b.get("id") == "scratchpad"
                          and b.get("keys") == old_keys and b.get("enabled", True) for b in binds):
    sys.exit(1)
pattern = re.compile(r'("id"\s*:\s*"snap-region"(?:(?!"id"\s*:).)*?"keys"\s*:\s*)'
                     + re.escape(json.dumps(old_keys)), re.S)
text, count = pattern.subn(lambda m: m.group(1) + json.dumps(target["keys"]), text, count=1)
if count != 1:
    sys.exit(1)
check = json.loads(text)
check_binds = check.get("binds", []) if isinstance(check, dict) else check
if not any(isinstance(b, dict) and b.get("id") == "snap-region"
           and b.get("keys") == target["keys"] and b.get("cmd") == old_cmd for b in check_binds):
    sys.exit(1)
open(path, "w", encoding="utf-8").write(text)
PY
            then
                say "  region capture moved from SUPER+SHIFT+S to Print; the scratchpad keeps SUPER+SHIFT+S"
            fi
        else
            cp "$SRC/support/hypr/keybinds.json" "$LUCID_DIR/keybinds.json"
            say "  keybinds -> $LUCID_DIR/keybinds.json"
        fi

        # the binds shell out to these, so a missing one is a dead key rather
        # than a visible error. worth saying now, not after the first F-key.
        # the terminal is whichever the picker chose, or the shipped foot
        for c in "${PICK_DEFAULT[terminal]:-foot}" playerctl wpctl brightnessctl swappy grim; do
            command -v "$c" &>/dev/null || warn "  $c is missing — the binds that use it will do nothing"
        done

    fi
else
    step "Skipping the Hyprland config (--no-hypr)"
    say "  ${dim}the Lucid binds and window rules are not installed${r}"
fi

# the picker's defaults go on top of the binds just installed. with no
# keybinds.json (for example --no-hypr on a fresh machine) there is nothing
# to rewrite, and this returns silently
apply_app_binds

# ------------------------------------------------------------------ theming

if [[ $WITH_THEMING -eq 1 ]]; then
    step "Installing the theming layer"

    mkdir -p "$LUCID_DIR/themes" "$MATUGEN_DIR/templates" "$WALL_SCRIPT_DIR" "$HOME/.cache/quickshell"

    cp -r "$SRC/support/lucid/themes/." "$LUCID_DIR/themes/"
    install -m755 "$SRC/support/lucid/apply-theme.sh"      "$LUCID_DIR/apply-theme.sh"
    install -m755 "$SRC/support/lucid/render-templates.sh" "$LUCID_DIR/render-templates.sh"
    install -m755 "$SRC/support/lucid/templates.py"       "$LUCID_DIR/templates.py"
    install -m755 "$SRC/support/lucid/apply-colour.sh"    "$LUCID_DIR/apply-colour.sh"
    install -m755 "$SRC/support/lucid/wallpaper-colours.sh" "$LUCID_DIR/wallpaper-colours.sh"
    install -m755 "$SRC/support/lucid/wallpaper-mode.sh"  "$LUCID_DIR/wallpaper-mode.sh"
    install -m644 "$SRC/support/lucid/matugen-options.sh" "$LUCID_DIR/matugen-options.sh"
    install -m755 "$SRC/support/lucid/gen-pywal-palette.py" "$LUCID_DIR/gen-pywal-palette.py"
    install -m755 "$SRC/support/lucid/add-theme.py"        "$LUCID_DIR/add-theme.py"
    install -m755 "$SRC/support/lucid/scheme-gallery.py"   "$LUCID_DIR/scheme-gallery.py"
    install -m755 "$SRC/support/lucid/palette-edit.py"     "$LUCID_DIR/palette-edit.py"
    install -m755 "$SRC/support/lucid/gen-light-palette.py" "$LUCID_DIR/gen-light-palette.py"
    install -m755 "$SRC/support/lucid/app-palette.py"      "$LUCID_DIR/app-palette.py"
    install -m755 "$SRC/support/lucid/set-mode.sh"         "$LUCID_DIR/set-mode.sh"
    install -m755 "$SRC/support/lucid/terminal-sequences.sh" "$LUCID_DIR/terminal-sequences.sh"
    install -m755 "$SRC/support/lucid/sync-sddm.sh"        "$LUCID_DIR/sync-sddm.sh"
    install -m755 "$SRC/support/lucid/sync-starship.sh"    "$LUCID_DIR/sync-starship.sh"
    install -m755 "$SRC/support/lucid/setup-zen.sh"        "$LUCID_DIR/setup-zen.sh"
    mkdir -p "$LUCID_DIR/zen" && cp -r "$SRC/support/zen/." "$LUCID_DIR/zen/"
    install -m644 "$SRC/support/lucid/lucid_palette.py"    "$LUCID_DIR/lucid_palette.py"
    install -m755 "$SRC/support/wallpaper/set-wallpaper.sh" "$WALL_SCRIPT_DIR/set-wallpaper.sh"
    # rules you wrote are yours: only ever placed when there are none
    [[ -f "$LUCID_DIR/wallpaper-outputs.conf" ]] || install -m644 "$SRC/support/lucid/wallpaper-outputs.conf" "$LUCID_DIR/wallpaper-outputs.conf"

    # a running foot only repaints if something tells it to; fish does at each
    # prompt, the way a new window would. tmux eats the OSC, so panes are left
    # to the terminal's own startup palette
    FISH_CFG="$HOME/.config/fish/config.fish"
    if [[ -f "$FISH_CFG" ]] && ! grep -q '>>> lucid: terminal colours' "$FISH_CFG"; then
        cp "$FISH_CFG" "$FISH_CFG.backup-$STAMP"
        printf '\n# >>> lucid: terminal colours\nfunction __lucid_terminal_colours --on-event fish_prompt\n    if not set -q TMUX\n        test -f ~/.cache/lucid/terminal.osc; and cat ~/.cache/lucid/terminal.osc\n    end\nend\n# <<< lucid: terminal colours\n' >> "$FISH_CFG"
        say "  fish repaints the terminal palette at each prompt"
    fi
    # the sddm theme lives outside $HOME, so it is the one thing here that
    # needs root. root keeps the theme; every account paints its own corner
    # of it without a password
    # sddm installed is not sddm in use, so the display manager that starts is
    # what counts. moving off another one is always asked: -y alone keeps it,
    # -y with --login-screen is the yes
    DM_UNIT=$(readlink /etc/systemd/system/display-manager.service 2>/dev/null || true)
    DM_UNIT=${DM_UNIT##*/}; CUR_DM=${DM_UNIT%.service}
    # ly and xdm start without that alias, so enable -f would not replace them
    EXTRA_DM=()
    for u in /etc/systemd/system/multi-user.target.wants/ly@*.service /etc/systemd/system/graphical.target.wants/xdm.service; do
        [[ -L "$u" ]] && EXTRA_DM+=("${u##*/}")
    done
    if [[ -z "$CUR_DM" && ${#EXTRA_DM[@]} -gt 0 ]]; then
        CUR_DM=${EXTRA_DM[0]%%@*}; CUR_DM=${CUR_DM%.service}
    fi
    case $CUR_DM in
        gdm|lxdm|xdm) DM_NAME=${CUR_DM^^} ;;
        lightdm)      DM_NAME=LightDM ;;
        plasmalogin)  DM_NAME="Plasma Login" ;;
        ly)           DM_NAME=Ly ;;
        *)            DM_NAME=$CUR_DM ;;
    esac
    SDDM_SWITCH=0
    if [[ $WITH_SDDM -eq 1 && $CUR_DM != sddm ]]; then
        if [[ $SDDM_CURRENT -eq 1 || $ASSUME_YES -eq 0 ]] \
            && ask "  Make SDDM your login screen${DM_NAME:+ instead of $DM_NAME}, with Lucid's theme? (from the next restart)"; then
            # enable -f takes over the display-manager alias; the running one is left alone
            if sudo pacman -S --needed --noconfirm sddm && sudo systemctl enable -f sddm.service \
                && { [[ ${#EXTRA_DM[@]} -eq 0 ]] || sudo systemctl disable "${EXTRA_DM[@]}"; }; then
                SDDM_SWITCH=1
                SDDM_CURRENT=1
                # the units uninstall.sh enables again; none = nothing started at boot
                DM_BEFORE=$(echo $DM_UNIT "${EXTRA_DM[@]}")
                remember dm "${DM_BEFORE:-none}"
            else
                warn "could not switch the login screen to sddm; skipping its theme"
                WITH_SDDM=0
            fi
        else
            WITH_SDDM=0
            say "  ${dim}login screen left as it is${DM_NAME:+ ($DM_NAME)}, without Lucid's theme${r}"
        fi
    fi
    if [[ $WITH_SDDM -eq 1 ]]; then
        SDDM_THEME_DIR=/usr/share/sddm/themes/lucid
        # a fingerprint at the login screen needs two lines in sddm's pam
        # service, so it is asked for once and then kept on every re-run
        SDDM_FINGER=()
        if [[ -e /usr/lib/security/pam_fprintd.so ]]; then
            if grep -q '^# >>> lucid: fingerprint login' /etc/pam.d/sddm 2>/dev/null; then
                SDDM_FINGER=(--fingerprint)
            elif ask "  Let the login screen take a fingerprint too? (two lines in /etc/pam.d/sddm, backed up first)"; then
                SDDM_FINGER=(--fingerprint)
            fi
        fi
        SDDM_SET=()
        [[ $SDDM_CURRENT -eq 0 ]] || SDDM_SET=(--current)
        if sudo bash "$SRC/support/sddm/install-theme.sh" "$SDDM_THEME_DIR" "${SDDM_FINGER[@]}" "${SDDM_SET[@]}"; then
            say "  sddm theme      -> $SDDM_THEME_DIR"
            # the theme no longer carries a shared wallpaper, so paint this
            # account's corner now rather than at its next login. it reads
            # the palette through qs, which needs the session's display
            if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
                "$LUCID_DIR/sync-sddm.sh" --missing &>/dev/null || true
            fi
            # /etc/sddm.conf outranks /etc/sddm.conf.d, so point at the file
            # that actually wins rather than at the tidier-looking drop-in
            if [[ $SDDM_SWITCH -eq 1 ]]; then
                say "    sddm is your login screen from the next restart, with this theme"
            elif [[ $SDDM_CURRENT -eq 1 ]]; then
                say "    the login screen shows it from the next login"
            else
                say "    enable it with: Current=lucid under [Theme] in /etc/sddm.conf (or --login-screen)"
            fi
        else
            warn "could not install the sddm theme (needs sudo); skipping"
        fi
    fi

    say "  theme palettes  -> $LUCID_DIR/themes"
    say "  theme scripts   -> $LUCID_DIR"
    say "  wallpaper hook  -> $WALL_SCRIPT_DIR/set-wallpaper.sh"

    cp -r "$SRC/support/matugen/templates/." "$MATUGEN_DIR/templates/"
    say "  matugen templates -> $MATUGEN_DIR/templates/"

    MATUGEN_CFG="$MATUGEN_DIR/config.toml"
    [[ -f "$MATUGEN_CFG" ]] && cp "$MATUGEN_CFG" "$MATUGEN_CFG.backup-$STAMP"
    [[ -f "$MATUGEN_CFG" ]] || printf '[config]\n' > "$MATUGEN_CFG"

    TPL='~/.config/matugen/templates'
    MG_ADDED=(); MG_KEPT=(); MG_SKIPPED=()

    # older installs gave starship a matugen template, which wrote the whole
    # starship.toml and so replaced any prompt the user had made. only its
    # palette is repainted now (sync-starship.sh), so Lucid's own block goes;
    # a starship block pointing anywhere else is the user's and stays
    if grep -q '^\[templates\.starship\]' "$MATUGEN_CFG"; then
        awk '
            function flush() { if (!(inblk && lucid)) printf "%s", blk; blk = ""; inblk = 0; lucid = 0 }
            /^\[/ { flush(); if ($0 ~ /^\[templates\.starship\]/) inblk = 1 }
            { blk = blk $0 "\n"; if (inblk && $0 ~ /starship-colors\.toml/) lucid = 1 }
            END { flush() }
        ' "$MATUGEN_CFG" > "$MATUGEN_CFG.lucid-tmp" && cat "$MATUGEN_CFG.lucid-tmp" > "$MATUGEN_CFG"
        rm -f "$MATUGEN_CFG.lucid-tmp"
    fi

    # firefox keeps its chrome css inside a generated profile dir, so the path
    # has to be discovered rather than assumed
    FF_PROFILE=$(find "$HOME/.mozilla/firefox" -maxdepth 1 -type d -name '*.default-release' 2>/dev/null | head -1 || true)

    # zen's colours used to be rendered straight into userChrome.css, which
    # replaced anything the user kept there. a block an older install added is
    # pointed at lucid-zen.css instead; Settings wires zen from now on
    if grep -q '^\[templates\.zen\]' "$MATUGEN_CFG"; then
        awk '
            function flush() {
                if (inblk && lucid)
                    sub(/\/chrome\/userChrome\.css/, "/chrome/lucid-zen.css", blk)
                printf "%s", blk; blk = ""; inblk = 0; lucid = 0
            }
            /^\[/ { flush(); if ($0 ~ /^\[templates\.zen\]/) inblk = 1 }
            { blk = blk $0 "\n"; if (inblk && $0 ~ /zen-userchrome\.css/) lucid = 1 }
            END { flush() }
        ' "$MATUGEN_CFG" > "$MATUGEN_CFG.lucid-tmp" && cat "$MATUGEN_CFG.lucid-tmp" > "$MATUGEN_CFG"
        rm -f "$MATUGEN_CFG.lucid-tmp"
    fi

    # a block is only added when the app it themes is actually present, so
    # matugen never writes colours into a config directory that isn't there.
    # an existing block is always left alone - this config is the user's.
    add_template() {
        local name=$1 input=$2 output=$3 guard=${4:-always} hook=${5:-}
        case "$guard" in
            always) ;;
            dir:*)  [[ -d "${guard#dir:}" ]] || { MG_SKIPPED+=("$name"); return 0; } ;;
            file:*) [[ -f "${guard#file:}" ]] || { MG_SKIPPED+=("$name"); return 0; } ;;
            cmd:*)  command -v "${guard#cmd:}" &>/dev/null || { MG_SKIPPED+=("$name"); return 0; } ;;
        esac
        if grep -q "^\[templates\.$name\]" "$MATUGEN_CFG"; then
            MG_KEPT+=("$name"); return 0
        fi
        mkdir -p "$(dirname "${output/#\~/$HOME}")"
        {
            printf '\n[templates.%s]\n' "$name"
            printf "input_path = '%s'\n" "$input"
            printf "output_path = '%s'\n" "$output"
            [[ -n "$hook" ]] && printf "post_hook = '%s'\n" "$hook" || true
        } >> "$MATUGEN_CFG"
        MG_ADDED+=("$name")
    }

    add_template quickshell     "$TPL/quickshell-colors.json"  '~/.cache/quickshell/matugen.json'
    add_template hyprland       "$TPL/hyprland-colors.lua"     '~/.config/hypr/colors.conf'    "dir:$HOME/.config/hypr"
    add_template kitty          "$TPL/kitty.conf"              '~/.config/kitty/matugen-colors.conf' "cmd:kitty" 'killall -SIGUSR1 kitty 2>/dev/null || true'
    add_template foot           "$TPL/foot.ini"                '~/.config/foot/lucid-colors.ini' "cmd:foot"
    add_template tmux           "$TPL/tmux.tmuxtheme"          '~/.config/tmux/plugins/catppuccin-tmux/catppuccin-caelestia.tmuxtheme' "dir:$HOME/.config/tmux/plugins/catppuccin-tmux" 'tmux source-file ~/.config/tmux/tmux.conf 2>/dev/null || true'
    add_template opencode       "$TPL/opencode.json"           '~/.config/opencode/themes/lucid.json' "cmd:opencode"
    # no dir: guard on these two. gtk only creates ~/.config/gtk-{3,4}.0 once
    # an app writes a setting there, so on a fresh machine the guard skipped
    # both templates, matugen never wrote colors.css, and gtk apps kept their
    # stock colours forever. add_template creates the directory itself.
    add_template gtk3           "$TPL/gtk-colors.css"          '~/.config/gtk-3.0/colors.css'
    add_template gtk4           "$TPL/gtk-colors.css"          '~/.config/gtk-4.0/colors.css'
    add_template rofi           "$TPL/rofi-colors.rasi"        '~/.config/rofi/colors.rasi'    "dir:$HOME/.config/rofi"
    add_template waybar         "$TPL/colors.css"              '~/.config/waybar/colors.css'   "dir:$HOME/.config/waybar"
    add_template swaync         "$TPL/colors.css"              '~/.config/swaync/colors.css'   "dir:$HOME/.config/swaync"
    add_template wlogout        "$TPL/colors.css"              '~/.config/wlogout/colors.css'  "dir:$HOME/.config/wlogout"
    add_template ags            "$TPL/ags-colors.scss"         '~/.config/ags/style/_colors.scss' "dir:$HOME/.config/ags"
    add_template vesktop        "$TPL/midnight-discord.css"    '~/.config/vesktop/themes/midnight-discord.css' "dir:$HOME/.config/vesktop"
    add_template pywalfox       "$TPL/pywalfox-colors.json"    '~/.cache/wal/colors.json'      "cmd:pywalfox" 'pywalfox update'
    add_template steam-material "$TPL/steam-material.css"      '~/.local/share/Steam/millennium/themes/Material-Theme/css/main/colors/matugen.css' \
                                "dir:$HOME/.local/share/Steam/millennium/themes/Material-Theme"
    # Qt widget apps take their palette from qt6ct, the platform theme
    # modules/env.lua sets. KDE apps then lay a KDE colour scheme over it, so
    # they get one too - both are pointed at below. qt6ct watches its own
    # folder but not colors/, so the hook touches qt6ct.conf for open apps
    add_template qt6ct          "$TPL/qt6ct-colors.conf"       '~/.config/qt6ct/colors/lucid.conf' "cmd:qt6ct" \
                                'touch -c ~/.config/qt6ct/qt6ct.conf'
    add_template kde            "$TPL/kde-colors.colors"       '~/.local/share/color-schemes/Lucid.colors' "cmd:qt6ct"

    # spotify - Lucid's own spicetify theme. its colours are a template like any
    # other: the hook has spicetify rewrite colors.css in Spotify's folder, and
    # the theme's script swaps that into the running client. the folder is only
    # replaced while it is still the one Lucid put there (.lucid), and its
    # colours are kept, the template rewrites them on every theme change
    if command -v spicetify &>/dev/null; then
        SPICE_THEME="$HOME/.config/spicetify/Themes/Lucid"
        if [[ ! -e "$SPICE_THEME" || -f "$SPICE_THEME/.lucid" ]]; then
            mkdir -p "$SPICE_THEME"
            for f in user.css theme.js .lucid; do
                install -m644 "$SRC/support/spicetify/Lucid/$f" "$SPICE_THEME/$f"
            done
            [[ -f "$SPICE_THEME/color.ini" ]] || install -m644 "$SRC/support/spicetify/Lucid/color.ini" "$SPICE_THEME/color.ini"
            say "  spotify theme   -> $SPICE_THEME"
        else
            warn "  $SPICE_THEME is another theme of that name; Lucid's stays in support/spicetify/Lucid"
        fi
    fi
    add_template spicetify-lucid "$TPL/spicetify-colors.ini"   '~/.config/spicetify/Themes/Lucid/color.ini' "dir:$HOME/.config/spicetify/Themes/Lucid" \
                                '[ "$(spicetify config current_theme 2>/dev/null)" = Lucid ] && spicetify -q -n refresh >/dev/null 2>&1; true'

    if [[ -n "$FF_PROFILE" ]]; then
        add_template firefox-website-colors "$TPL/firefox-colors.css" "$FF_PROFILE/chrome/colors.css"
    else
        MG_SKIPPED+=(firefox-website-colors)
    fi

    (( ${#MG_ADDED[@]} ))   && say "  matugen added:   ${MG_ADDED[*]}"                                || true
    (( ${#MG_KEPT[@]} ))    && say "  ${dim}matugen kept:    ${MG_KEPT[*]}${r}"                       || true
    (( ${#MG_SKIPPED[@]} )) && say "  ${dim}matugen skipped: ${MG_SKIPPED[*]} (not installed)${r}"    || true

    # templates are replaced on every install; render them again with the
    # colours the last change used, or an app keeps the palette an older
    # template wrote (foot 1.28 rejects a [colors] section outright). a fresh
    # install has no colours yet and renders on the first theme change
    if [[ -x "$LUCID_DIR/render-templates.sh" && -s "$HOME/.cache/lucid/colours.json" ]]; then
        "$LUCID_DIR/render-templates.sh" --again >/dev/null 2>&1 \
            || warn "could not re-render the matugen templates; Settings > Theme has Render all"
    fi

    # put keys under [section] of an ini file, creating the section - or the
    # file - when it isn't there
    ini_add_keys() {
        local file=$1 section=$2 keys=$3
        mkdir -p "$(dirname "$file")"
        if [[ ! -f "$file" ]]; then
            printf '[%s]\n%s\n' "$section" "$keys" > "$file"
        elif grep -qxF "[$section]" "$file"; then
            awk -v s="[$section]" -v k="$keys" '{ print } $0 == s { print k }' "$file" > "$file.lucid-tmp" \
                && cat "$file.lucid-tmp" > "$file"
            rm -f "$file.lucid-tmp"
        else
            printf '\n[%s]\n%s\n' "$section" "$keys" >> "$file"
        fi
    }

    # with no palette chosen in qt6ct, Qt apps (Prism Launcher, qt6ct itself...)
    # get Qt's stock light one whatever the theme. a palette already picked
    # there is the user's and stays
    QT6CT_CFG="$HOME/.config/qt6ct/qt6ct.conf"
    if command -v qt6ct &>/dev/null && grep -q '^\[templates\.qt6ct\]' "$MATUGEN_CFG"; then
        if grep -qE '^(custom_palette|color_scheme_path)=' "$QT6CT_CFG" 2>/dev/null; then
            say "  ${dim}qt6ct already has a palette${r}"
        else
            ini_add_keys "$QT6CT_CFG" Appearance \
                "color_scheme_path=$HOME/.config/qt6ct/colors/lucid.conf"$'\n'"custom_palette=true"
            say "  qt6ct now uses the theme's palette"
        fi
    fi

    # outside Plasma, a KDE app (Dolphin, Kate, Okular...) with no colour scheme
    # named in kdeglobals swaps the qt6ct palette for Breeze Light or Dark as it
    # starts, so name Lucid's. one already named - by Plasma under [General] or
    # by the user - stays
    KDEGLOBALS="$HOME/.config/kdeglobals"
    if command -v qt6ct &>/dev/null && grep -q '^\[templates\.kde\]' "$MATUGEN_CFG"; then
        if grep -q '^ColorScheme=' "$KDEGLOBALS" 2>/dev/null; then
            say "  ${dim}kdeglobals already names a colour scheme${r}"
        else
            ini_add_keys "$KDEGLOBALS" UiSettings "ColorScheme=Lucid"
            say "  KDE apps now use the theme's colour scheme"
        fi
    fi

    # GTK apps only read colors.css if gtk.css imports it
    for gtkver in 3.0 4.0; do
        gtkdir="$HOME/.config/gtk-$gtkver"
        mkdir -p "$gtkdir"
        if [[ -f "$gtkdir/gtk.css" ]] && grep -q "colors.css" "$gtkdir/gtk.css"; then
            say "  ${dim}gtk-$gtkver already imports colors.css${r}"
        else
            [[ -f "$gtkdir/gtk.css" ]] && cp "$gtkdir/gtk.css" "$gtkdir/gtk.css.backup-$STAMP"
            printf "@import url('colors.css');\n" >> "$gtkdir/gtk.css"
            say "  gtk-$gtkver now imports colors.css"
        fi
    done

    # --- the look: fastfetch, foot and kitty ------------------------------
    # a checklist rather than one blanket question: each item only touches the
    # file it names, and is backed up first because the user owns it
    if [[ $WITH_LOOK -eq 1 ]]; then
        # the look checklist, numbered: only an installed tool gets a row
        pick_look() {
            LOOK_SELECTED=()
            [[ $ASSUME_YES -eq 1 ]] && return 0

            local rec l k note n=0 got
            local -a num=() item=()
            for rec in "${LOOK_ROWS[@]}"; do
                IFS='|' read -r _ _ l k note <<< "$rec"
                look_present "$k" || continue
                n=$((n + 1))
                num[$n]=$k
                printf ' %2d) %-9s %s\n' "$n" "$l" "$note"
            done
            if (( n == 0 )); then
                printf '  look: nothing installed to style\n'
                return 0
            fi

            read -rp "look items to apply (numbers · all · enter to skip · q to stop): " got
            if [[ $got == q ]]; then
                printf 'stopped.\n'
                exit 1
            fi
            if [[ -z $got || $got == s ]]; then
                printf '  look: skipped\n'
                return 0
            fi
            if [[ $got == all ]]; then
                item=("${num[@]}")
            else
                for n in ${got//,/ }; do
                    [[ $n =~ ^[0-9]+$ && -n ${num[$n]:-} ]] || die "no such look number: $n"
                    item+=("${num[$n]}")
                done
            fi
            select_look "${item[*]}"
        }

        LOOK_SELECTED=()
        if [[ -n "$LOOK_GIVEN" ]]; then
            select_look "$LOOK_GIVEN"
        elif [[ $ASSUME_YES -eq 0 && -t 0 && -z "${LUCID_UPDATER:-}" ]]; then
            pick_look
        fi
        # a tick for something not installed has nothing to style, as in the
        # picker, which never offers one
        if (( ${#LOOK_SELECTED[@]} )); then
            for i in "${!LOOK_SELECTED[@]}"; do
                if ! look_present "$i"; then
                    unset "LOOK_SELECTED[$i]"
                    say "  ${dim}$i is not installed, so the look skips it${r}"
                fi
            done
        fi

        # fastfetch - its keys, title and logo are ANSI 32 (color2), which
        # every Lucid theme paints the primary, so it follows the theme. a
        # config of your own stays as it is
        if [[ -n ${LOOK_SELECTED[fastfetch]:-} ]]; then
            FASTFETCH_CFG="$HOME/.config/fastfetch/config.jsonc"
            if [[ ! -f "$FASTFETCH_CFG" ]]; then
                mkdir -p "$(dirname "$FASTFETCH_CFG")"
                cp "$SRC/support/look/fastfetch.jsonc" "$FASTFETCH_CFG"
                say "  fastfetch config -> ~/.config/fastfetch/config.jsonc"
            elif cmp -s "$FASTFETCH_CFG" "$SRC/support/look/fastfetch.jsonc"; then
                say "  ${dim}fastfetch config is already Lucid's${r}"
            else
                say "  ${dim}keeping your fastfetch config; Lucid's is support/look/fastfetch.jsonc${r}"
            fi
        fi

        # foot - only the include; the palette itself is a matugen template
        if [[ -n ${LOOK_SELECTED[foot]:-} ]]; then
            FOOT_INI="$HOME/.config/foot/foot.ini"
            if [[ ! -f "$FOOT_INI" ]]; then
                mkdir -p "$(dirname "$FOOT_INI")"
                printf '# Lucid — foot\n' > "$FOOT_INI"
                say "  foot.ini -> ~/.config/foot/foot.ini"
            else
                cp "$FOOT_INI" "$FOOT_INI.backup-$STAMP"
                say "  your foot.ini -> foot.ini.backup-$STAMP"
            fi

            # foot only honours include= before the first [section], and it wants
            # a real path - so ours is absolute and goes above that first section
            FOOT_INCLUDE="include=$HOME/.config/foot/lucid-colors.ini"
            foot_include_ok() {
                local sec inc
                sec=$(grep -n '^\[' "$1" | cut -d: -f1 | head -n1 || true)
                inc=$(grep -nxF "$FOOT_INCLUDE" "$1" | cut -d: -f1 | head -n1 || true)
                [[ -n $inc ]] && { [[ -z $sec ]] || (( inc < sec )); }
            }

            if foot_include_ok "$FOOT_INI"; then
                say "  ${dim}foot.ini already includes lucid-colors.ini${r}"
            else
                # an older Lucid appended this after the sections, where foot
                # ignores it: drop any Lucid include line, then place it once,
                # right before the first section
                FOOT_TMP=$(mktemp)
                grep -vxF -e 'include=~/.config/foot/lucid-colors.ini' \
                    -e "$FOOT_INCLUDE" \
                    -e '# added by Lucid — colours follow the active theme' \
                    "$FOOT_INI" > "$FOOT_TMP" || true
                awk -v inc="$FOOT_INCLUDE" '
                    !placed && /^\[/ {
                        print "# added by Lucid — colours follow the active theme"
                        print inc
                        print ""
                        placed = 1
                    }
                    { print }
                    END {
                        if (!placed) {
                            print "# added by Lucid — colours follow the active theme"
                            print inc
                        }
                    }
                ' "$FOOT_TMP" > "$FOOT_INI"
                rm -f "$FOOT_TMP"
                say "  foot.ini now includes lucid-colors.ini"
                if foot_include_ok "$FOOT_INI"; then
                    say "  ${dim}include sits above the first section${r}"
                else
                    say "  ${red}include is not above the first section - check foot.ini${r}"
                fi
            fi
        fi

        if [[ -n ${LOOK_SELECTED[kitty]:-} ]]; then
            # kitty - the include is what makes matugen's colours apply at all
            KITTY_CFG="$HOME/.config/kitty/kitty.conf"
            KITTY_EXISTED=0; [[ -f "$KITTY_CFG" ]] && KITTY_EXISTED=1

            # a kitty.conf an earlier install shipped, with nothing of the user's
            # in it: every setting is one Lucid wrote, then or now. that copy is
            # swapped for the current one; any other is theirs and only gets the
            # includes below
            kitty_is_lucids() {
                [[ $(head -n1 "$1") == "# Lucid — kitty" ]] || return 1
                local ours extra
                ours=$(grep -vE '^[[:space:]]*(#|$)' "$SRC/support/look/kitty.conf"; printf '%s\n' "background_opacity 0.7")
                extra=$(grep -vE '^[[:space:]]*(#|$)' "$1" | grep -vxF -e "$ours" || true)
                [[ -z $extra ]]
            }
            if [[ -f "$KITTY_CFG" ]] && ! cmp -s "$KITTY_CFG" "$SRC/support/look/kitty.conf" && kitty_is_lucids "$KITTY_CFG"; then
                cp "$KITTY_CFG" "$KITTY_CFG.backup-$STAMP"
                cp "$SRC/support/look/kitty.conf" "$KITTY_CFG"
                say "  kitty.conf -> the current Lucid one (the old copy: kitty.conf.backup-$STAMP)"
            fi

            if [[ -f "$HOME/.config/kitty/kitty.conf" ]]; then
                if grep -q "matugen-colors.conf" "$HOME/.config/kitty/kitty.conf"; then
                    say "  ${dim}kitty.conf already includes matugen-colors.conf${r}"
                else
                    cp "$HOME/.config/kitty/kitty.conf" "$HOME/.config/kitty/kitty.conf.backup-$STAMP"
                    printf '\n# added by Lucid — colours follow the active theme\ninclude ./matugen-colors.conf\n' \
                        >> "$HOME/.config/kitty/kitty.conf"
                    say "  kitty.conf now includes matugen-colors.conf"
                fi
            else
                mkdir -p "$HOME/.config/kitty"
                cp "$SRC/support/look/kitty.conf" "$HOME/.config/kitty/kitty.conf"
                say "  kitty.conf -> ~/.config/kitty/kitty.conf"
            fi

            # background_opacity follows the Glass slider, out of a file the shell
            # rewrites. seed it first: kitty warns about an include it cannot find,
            # and the shell only writes once the value differs from what is there
            if [[ ! -f "$HOME/.config/kitty/lucid-glass.conf" ]]; then
                printf '# generated by lucid settings\ndynamic_background_opacity yes\nbackground_opacity 1.00\n' \
                    > "$HOME/.config/kitty/lucid-glass.conf"
                say "  lucid-glass.conf -> ~/.config/kitty/lucid-glass.conf"
            fi
            if grep -q "lucid-glass.conf" "$KITTY_CFG"; then
                say "  ${dim}kitty.conf already includes lucid-glass.conf${r}"
            else
                [[ $KITTY_EXISTED -eq 1 && ! -f "$KITTY_CFG.backup-$STAMP" ]] \
                    && cp "$KITTY_CFG" "$KITTY_CFG.backup-$STAMP"
                printf '\n# added by Lucid — opacity follows the Glass slider\ninclude ./lucid-glass.conf\n' \
                    >> "$KITTY_CFG"
                say "  kitty.conf now follows the Glass slider"
            fi

            # kitty opens fish rather than the login shell. only wired when fish is
            # really there: kitty fails to open a window at all on a shell it cannot
            # exec, and that reads as "the terminal keybind is broken"
            if command -v fish &>/dev/null; then
                if grep -qE '^[[:space:]]*shell[[:space:]]+' "$KITTY_CFG"; then
                    say "  ${dim}kitty.conf already sets a shell${r}"
                else
                    [[ $KITTY_EXISTED -eq 1 && ! -f "$KITTY_CFG.backup-$STAMP" ]] \
                        && cp "$KITTY_CFG" "$KITTY_CFG.backup-$STAMP"
                    printf '\n# added by Lucid\nshell fish\n' >> "$KITTY_CFG"
                    say "  kitty.conf now opens fish"
                fi
            else
                sed -i '/^# kitty opens fish rather than the login shell$/d; /^shell fish$/d' "$KITTY_CFG"
                warn "  fish is not installed — kitty will use your login shell"
            fi
        fi

        # spotify - spicetify switches to Lucid's theme, but only over its own
        # default: a theme someone picked stays theirs. patching needs Spotify's
        # app folder writable, which a packaged Spotify only is after a sudo,
        # and a Spotify update puts the stock one back until the next apply
        if [[ -n ${LOOK_SELECTED[spicetify]:-} ]] && [[ -f "$HOME/.config/spicetify/Themes/Lucid/.lucid" ]]; then
            spice_theme=$(spicetify config current_theme 2>/dev/null || true)
            if [[ -z "$spice_theme" || "$spice_theme" == SpicetifyDefault || "$spice_theme" == Lucid ]]; then
                spicetify -q config current_theme Lucid color_scheme lucid inject_css 1 replace_colors 1 inject_theme_js 1 || true
                spice_app=$(spicetify config spotify_path 2>/dev/null || true)
                spice_app="${spice_app%/}"
                spice_prefs=$(spicetify config prefs_path 2>/dev/null || true)
                if [[ -n "$spice_app" && -d "$spice_app/Apps" && ( -z "$spice_prefs" || ! -f "$spice_prefs" ) ]]; then
                    # spicetify reads the prefs file spotify writes on its first
                    # start, and patches nothing before it: a spotify installed a
                    # minute ago has none yet
                    say "  ${dim}spotify takes Lucid's theme after its first start: open it once, close it, then${r}"
                    if [[ -w "$spice_app/Apps" ]]; then
                        say "  ${dim}  spicetify backup apply${r}"
                    else
                        say "  ${dim}  sudo chown -R \$USER $spice_app/Apps && spicetify backup apply${r}"
                    fi
                elif [[ -n "$spice_app" && -d "$spice_app/Apps" ]]; then
                    if [[ ! -w "$spice_app/Apps" ]] \
                        && ask "  Let Spicetify theme Spotify? (makes you the owner of $spice_app/Apps, needs sudo)"; then
                        sudo chown -R "$USER" "$spice_app/Apps" || warn "  could not take $spice_app/Apps"
                    fi
                    if [[ -w "$spice_app/Apps" ]]; then
                        # a patched Spotify takes the theme with apply; a
                        # stock one needs its backup made first
                        if spicetify -q -n apply &>/dev/null || spicetify -q -n backup apply &>/dev/null; then
                            say "  spotify -> Lucid's theme (it shows once Spotify restarts)"
                        else
                            warn "  spicetify could not patch Spotify; run: spicetify backup apply"
                        fi
                    else
                        warn "  Spotify's folder isn't yours, so it keeps its own look; for Lucid's: sudo chown -R \$USER $spice_app/Apps && spicetify backup apply"
                    fi
                fi
            else
                say "  ${dim}spicetify uses $spice_theme; Lucid's: spicetify config current_theme Lucid color_scheme lucid && spicetify apply${r}"
            fi
        elif [[ -n ${LOOK_SELECTED[spicetify]:-} ]]; then
            warn "spicetify is not installed, so the Spotify theme was skipped (install spicetify-cli and run the look again)"
        fi

        # spotify's own launcher (the aur package's /usr/bin/spotify) takes its
        # flags from spotify-flags.conf: native wayland, so Hyprland draws its
        # pointer from the shell's theme (under xwayland Spotify keeps the
        # colours it started with), and smooth wheel scrolling, which chromium
        # keeps off on linux. a flag of that name already there stays as it is
        if grep -qs 'spotify-flags.conf' /usr/bin/spotify; then
            spotify_flags="${XDG_CONFIG_HOME:-$HOME/.config}/spotify-flags.conf"
            spotify_added=()
            # a last line without its newline would run into what is added
            [[ -s "$spotify_flags" && -n "$(tail -c1 "$spotify_flags")" ]] && printf '\n' >> "$spotify_flags"
            if ! grep -qs -- '^--enable-smooth-scrolling' "$spotify_flags"; then
                printf '%s\n' "# added by Lucid: smooth wheel scrolling (Chromium keeps it off on Linux)" \
                    "--enable-smooth-scrolling" >> "$spotify_flags"
                spotify_added+=(smooth-scrolling)
            fi
            if ! grep -qs -- '^--ozone-platform' "$spotify_flags"; then
                printf '%s\n' "# added by Lucid: native Wayland, so Hyprland draws the pointer from the shell's own theme" \
                    "# (under XWayland Spotify keeps the cursor colours it loaded at start)" \
                    "--ozone-platform=wayland" >> "$spotify_flags"
                spotify_added+=(wayland)
            fi
            (( ${#spotify_added[@]} )) && say "  spotify flags   -> $spotify_flags (${spotify_added[*]})"
        fi

        # fastfetch's logo and kitty.conf are drawn with nerd font glyphs;
        # without the font they render as replacement boxes
        if [[ -n ${LOOK_SELECTED[fastfetch]:-}${LOOK_SELECTED[kitty]:-} ]]; then
            fc-list 2>/dev/null | grep -i 'JetBrainsMono Nerd Font' >/dev/null \
                || warn "  JetBrainsMono Nerd Font is missing — the look will show boxes"
        fi

        # hyprland blur - skipped when the lua config went in above, since its
        # decorations module already carries the same blur
        if [[ $HYPR_LUA_INSTALLED -eq 1 ]]; then
            say "  ${dim}blur comes from modules/decorations.lua${r}"
        elif [[ -f "$HYPR_DIR/hyprland.lua" ]]; then
            add_hypr_module lucid-look "$SRC/support/look/lucid-look.lua"
            # per-app glass rides along: Settings > Glass writes lucid-glass.lua
            # and this is the module that reads it
            add_hypr_module glass "$SRC/support/hypr/modules/glass.lua"
            # and so do the options Settings > Windows sets, in lucid-settings.lua
            add_hypr_module settings "$SRC/support/hypr/modules/settings.lua"
            # and the apps and variables Settings > Startup keeps, in lucid-startup.lua
            add_hypr_module startup "$SRC/support/hypr/modules/startup.lua"
        elif [[ -f "$HYPR_DIR/hyprland.conf" ]]; then
            cp "$SRC/support/look/lucid-look.conf" "$HYPR_DIR/lucid-look.conf"
            if grep -q "lucid-look.conf" "$HYPR_DIR/hyprland.conf"; then
                say "  ${dim}hyprland.conf already sources lucid-look.conf${r}"
            else
                cp "$HYPR_DIR/hyprland.conf" "$HYPR_DIR/hyprland.conf.backup-$STAMP"
                printf '\nsource = ~/.config/hypr/lucid-look.conf\n' >> "$HYPR_DIR/hyprland.conf"
                say "  hyprland.conf now sources lucid-look.conf"
            fi
        else
            mkdir -p "$HYPR_DIR"
            cp "$SRC/support/look/lucid-look.conf" "$HYPR_DIR/lucid-look.conf"
            warn "  no hyprland config found — source lucid-look.conf yourself"
        fi
    fi

    # first-run palette, so the shell has colours before any wallpaper is set
    [[ -f "$HOME/.cache/current_theme" ]] || printf 'matugen' > "$HOME/.cache/current_theme"
    if [[ ! -s "$HOME/.cache/quickshell/matugen.json" ]]; then
        cp "$SRC/support/lucid/themes/nord/quickshell.json" "$HOME/.cache/quickshell/matugen.json"
        say "  seeded a starter palette (nord) — pick a theme in Settings to change it"
    fi
else
    step "Skipping the theming layer (--no-theming)"
    say "  the theme picker and wallpaper strip will not work until it is installed"
fi

# -------------------------------------------------------------- wallpapers

# one folder per theme, which is where the wallpaper strip looks:
# ~/Pictures/wallpapers/<theme>. yours are never overwritten or removed
PICTURES_DIR="$HOME/Pictures/wallpapers"
if [[ $WITH_WALLPAPERS -eq 1 && -d "$SRC/wallpapers" ]]; then
    step "Installing the wallpapers"

    WALL_NEW=0
    WALL_KEPT=0
    for dir in "$SRC"/wallpapers/*/; do
        [[ -d "$dir" ]] || continue
        theme="$(basename "$dir")"
        mkdir -p "$PICTURES_DIR/$theme"
        # a picture already in the folder under another name is already there:
        # the wallpapers were renamed, and an earlier install keeps the old names
        unset wall_have
        declare -A wall_have=()
        while IFS= read -r -d '' f; do
            wall_have[$(sha1sum < "$f" | cut -c1-40)]=1
        done < <(find "$PICTURES_DIR/$theme" -maxdepth 1 -type f -print0)
        for pic in "$dir"*; do
            [[ -f "$pic" ]] || continue
            dest="$PICTURES_DIR/$theme/$(basename "$pic")"
            sum=$(sha1sum < "$pic" | cut -c1-40)
            if [[ -e "$dest" || -n "${wall_have[$sum]:-}" ]]; then
                WALL_KEPT=$((WALL_KEPT + 1))
            else
                cp "$pic" "$dest"
                wall_have[$sum]=1
                WALL_NEW=$((WALL_NEW + 1))
            fi
        done
    done

    say "  $WALL_NEW wallpapers -> $PICTURES_DIR"
    [[ $WALL_KEPT -gt 0 ]] && say "  ${dim}$WALL_KEPT were already there, left as they are${r}"
    say "  ${dim}the strip shows the folder for the theme you are on; SUPER+B opens it${r}"
elif [[ $WITH_WALLPAPERS -eq 0 ]]; then
    step "Skipping the wallpapers (--no-wallpapers)"
    say "  ${dim}$PICTURES_DIR is left alone; the strip shows whatever is in it${r}"
fi

# ---------------------------------------------------------------------- done

step "Done"

# a running instance is still on the old files, so offer the restart that
# actually puts the new version on screen.
# the path alone is not enough: with nothing running, `qs list` says
# "No running instances for <path>", which the path matches. the field only
# a real instance has is what to look for.
# no grep -q here: it would close the pipe, and pipefail would then read the
# producer's SIGPIPE as "not running". the in-shell updater (LUCID_UPDATER)
# asks about the restart itself, once the install has finished
if [[ -z "${LUCID_UPDATER:-}" ]] && qs list 2>/dev/null | grep -F "Config path: $SHELL_DIR/shell.qml" >/dev/null; then
    if ask "  Lucid is running on the old files. Restart it now?"; then
        qs kill -p "$SHELL_DIR" 2>/dev/null || true
        sleep 1
        # through the launcher, as autostart does, so the new instance gets
        # the same render backend and driver choice as one started at login
        if [[ -x "$LUCID_DIR/launch-shell.sh" ]]; then
            (setsid "$LUCID_DIR/launch-shell.sh" -d >/dev/null 2>&1 &) || true
        else
            (setsid qs -d >/dev/null 2>&1 &) || true
        fi
        say "  restarted"
    fi
fi

cat <<EOF

  ${b}Lucid $VERSION${r} is installed.

  Start it:      ${b}qs${r}
  Settings:      ${b}qs ipc call -- settings open${r}

EOF

if [[ $HYPR_LUA_INSTALLED -eq 1 ]]; then
    cat <<EOF
  Hyprland is configured: modules/binds.lua carries the binds, the window
  and layer rules are in place, and modules/autostart.lua starts the shell
  on login.

    SUPER            launcher        SUPER+Tab    workspaces
    SUPER+I          settings        SUPER+T      theme picker
    SUPER+period     emoji           SUPER+B      wallpaper
    SUPER+E          files (lumen)   SUPER+Return terminal
    SUPER+C          editor          SUPER+W      Zen browser
    SUPER+Q          close window    SUPER+Z      float
    Print            screenshot      SUPER+F10    lock
    CTRL+ALT+R       reload hypr     CTRL+ALT+Tab switch windows

  Special workspaces slide over whatever you are on; the same keys hide them.
  SUPER+Shift plus the same key moves the focused window there:

    SUPER+S          scratchpad      SUPER+Shift+S  move to scratchpad
    SUPER+A          music           SUPER+Shift+A  move to music
    SUPER+D          comms (show)    SUPER+Shift+D  move to comms
    SUPER+R          to-do           SUPER+Shift+R  move to to-do
    SUPER+X          system monitor  SUPER+Shift+X  move to system monitor

  ${b}The new binds are not live yet${r} — run ${b}hyprctl reload${r}, or log out
  and back in to pick up the autostart too.

EOF
else
    cat <<EOF
  Autostart:     add ${b}exec-once = qs${r} to your Hyprland config

  Suggested Hyprland binds:

    bind = SUPER, SPACE,  exec, qs ipc call -- launcher toggle
    bind = SUPER, E,      exec, qs ipc call -- moji toggle
    bind = SUPER, L,      exec, qs ipc call -- lock lock
    bind = SUPER, S,      exec, qs ipc call -- snap toggle
    bind = SUPER, comma,  exec, qs ipc call -- settings open

  Keep the double dash: it is required whenever a call takes an argument.
  Or run ${b}./install.sh --with-hypr${r} to take Lucid's config wholesale.

EOF
    # the installer window says the same thing on its last page
    [[ -z "${LUCID_UPDATER:-}" ]] || printf '@@lucid:hypr-kept\n'
fi

# from another desktop none of the above is live until a login into Hyprland
if [[ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
    HERE=${XDG_CURRENT_DESKTOP:-}
    if [[ -n "$HERE" ]]; then
        say "  ${b}You are on ${HERE##*:} right now, and Lucid runs on Hyprland.${r}"
        say "  Log out and choose Hyprland on the login screen."
    else
        say "  ${b}Lucid runs on Hyprland.${r} Start it with ${b}start-hyprland${r}, or"
        say "  choose Hyprland on your login screen."
    fi
    [[ $HYPR_LUA_INSTALLED -eq 1 ]] || say "  Add the autostart line above to your config first."
    [[ -z "$HERE" ]] || say "  ${HERE##*:} stays on that list to go back to."
    say "  ./uninstall.sh takes Lucid out again."
    say ""
fi

if [[ $DEPS_OK -eq 0 ]]; then
    warn "some dependencies are missing — the shell is installed, but the"
    warn "features they back will not work until you install them."
fi
