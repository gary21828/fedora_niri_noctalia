#!/usr/bin/env bash
# Fedora 44+ minimal, Noctalia v5. Run as your regular user from a TTY.
# Login via greetd + tuigreet. Use --login-only to switch an existing installation.
# ENABLE_RPM_FUSION=1 enables RPM Fusion. INSTALL_NERD_FONTS=1 enables che/nerd-fonts.
# Upgrades Fedora, replaces desktop configs with backups and selects graphical boot.
set -Eeuo pipefail

# ============================================================
# Configuration
# ============================================================

if (( $# > 1 )) || [[ $# == 1 && $1 != --login-only ]]; then
    echo "Usage: bash $0 [--login-only]" >&2
    exit 2
fi
INSTALL_NERD_FONTS="${INSTALL_NERD_FONTS:-0}"
ENABLE_RPM_FUSION="${ENABLE_RPM_FUSION:-0}"

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"

NIRI_DIR="$CONFIG_DIR/niri"
NIRI_CONFIG="$NIRI_DIR/config.kdl"


FONT_NAME="JetBrains Mono"

# ============================================================
# Helpers
# ============================================================

info() {
    printf '\n==> %s\n' "$*"
}

warn() {
    printf '\nWARNING: %s\n' "$*" >&2
}

die() {
    printf '\nERROR: %s\n' "$*" >&2
    exit 1
}

have() {
    command -v "$1" >/dev/null 2>&1
}

candidate=""
publish() {
    local dest=$1
    [[ ! -L $dest ]] || die "Refusing to replace symlink $dest"
    if [[ -e $dest ]]; then
        [[ -f $dest ]] || die "Expected regular file at $dest"
        if cmp -s "$candidate" "$dest"; then
            rm -f -- "$candidate"
            candidate=""
            return
        fi
        cp -p --backup=numbered -- "$dest" "$dest.bak"
        printf 'Previous configuration saved to %s.bak\n' "$dest"
    fi
    mv -fT -- "$candidate" "$dest"
    candidate=""
}

write_file() {
    local dest=$1
    mkdir -p "$(dirname "$dest")"
    candidate=$(mktemp "$dest.XXXXXXXX")
    cat > "$candidate"
    publish "$dest"
}
# Noctalia publishes blur regions via niri's background-effect support,
# which was introduced in niri 26.04. Older niri rejects those layer-rules
# during validation, so they are only written when supported.
niri_blur_supported() {
    NIRI_VERSION="$(niri --version 2>/dev/null | awk '{print $2}')" || return 1
    [[ "${NIRI_VERSION:-}" =~ ^([0-9]+)\.([0-9]+) ]] || return 1

    local major=$((10#${BASH_REMATCH[1]}))
    local minor=$((10#${BASH_REMATCH[2]}))

    (( major > 26 )) && return 0
    (( major == 26 && minor >= 4 ))
}

# Print the failing command and line number before set -e exits.
trap 'printf "Failed at line %s (exit %s)\n" "$LINENO" "$?" >&2' ERR

# ============================================================
# Safety checks
# ============================================================

if [[ $EUID -eq 0 ]]; then
    die "Run this script as your normal user, not with sudo."
fi

[[ -n "${HOME:-}" ]] ||
    die "HOME is not set."

[[ -r /etc/os-release ]] ||
    die "/etc/os-release is missing."

# shellcheck disable=SC1091
source /etc/os-release

[[ "${ID:-}" == "fedora" ]] ||
    die "This script is specifically for Fedora."

FEDORA_VERSION="${VERSION_ID:-}"

[[ "$FEDORA_VERSION" =~ ^[0-9]+$ ]] ||
    die "Could not determine the Fedora version (VERSION_ID='${VERSION_ID:-}')."

have sudo ||
    die "sudo is required."

have dnf ||
    die "dnf is required."

# ============================================================
# Fedora version check
# ============================================================

if (( FEDORA_VERSION < 44 )); then
    warn "This setup targets Fedora 44 and newer."
    warn "Detected Fedora ${FEDORA_VERSION}."
    exit 1
fi

info "Fedora ${FEDORA_VERSION} detected."
info "Login via greetd and tuigreet."
[[ "$INSTALL_NERD_FONTS" == "1" ]] && info "Nerd Fonts: enabled"
[[ "$ENABLE_RPM_FUSION" == "1" ]] && info "RPM Fusion Free and Nonfree: enabled"

# ============================================================
# sudo authentication
# ============================================================

info "Checking sudo access..."

sudo -v
# Only affect these DNF transactions. Keep GNOME Keyring and portal support.
exclusions=(--exclude=gdm --exclude=gnome-shell --exclude=gnome-session --exclude=gnome-session-wayland-session)
install_packages() {
    sudo dnf install -y "${exclusions[@]}" "$@"
}

configure_login() {
    local dm previous=""
    have niri-session || die "Missing niri-session. Run the full installer first."
    have tuigreet || die "Missing tuigreet"
    id greetd >/dev/null || die "Missing greetd service account"
    # Stage on the same filesystem so greetd sees only complete files.
    (
        dest=/etc/greetd/config.toml
        tmp=$(sudo mktemp /etc/greetd/.config.XXXXXXXX)
        trap 'sudo rm -f -- "$tmp"' EXIT
        sudo tee "$tmp" >/dev/null <<'EOF'
[terminal]
vt = 1
[default_session]
command = "tuigreet --cmd niri-session"
user = "greetd"
EOF
        if sudo test -f "$dest"; then
            if sudo cmp -s "$tmp" "$dest"; then
                exit 0
            fi
            sudo cp -a --backup=numbered "$dest" "$dest.bak"
        fi
        sudo chmod 0644 "$tmp"
        sudo mv -fT "$tmp" "$dest"
        trap - EXIT
    )

    for dm in gdm sddm lightdm ly; do
        if systemctl is-enabled --quiet "$dm.service"; then
            previous=$dm
            sudo systemctl disable "$dm.service"
            break
        fi
    done
    if ! sudo systemctl enable greetd.service; then
        if [[ -n $previous ]]; then
            sudo systemctl enable "$previous.service" || warn "Could not restore $previous."
        fi
        die "Failed to enable greetd. Check the login service before rebooting."
    fi
    sudo systemctl set-default graphical.target
    info "Reboot when ready. Sign in through tuigreet to start niri-session."
}

if [[ ${1:-} == --login-only ]]; then
    have niri-session || die "Missing niri-session. Run the full installer first."
    install_packages greetd tuigreet
    configure_login
    exit 0
fi

trap 'if [[ -n $candidate ]]; then rm -f -- "$candidate"; fi' EXIT
[[ $ENABLE_RPM_FUSION =~ ^[01]$ && $INSTALL_NERD_FONTS =~ ^[01]$ ]] || die "Feature flags must be 0 or 1."
sudo dnf upgrade --refresh -y "${exclusions[@]}"

# ============================================================
# Optional repositories
# ============================================================

if [[ "$ENABLE_RPM_FUSION" == "1" ]]; then
    info "Enabling RPM Fusion (free + nonfree)..."
    install_packages \
        "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm"
fi

if [[ "$INSTALL_NERD_FONTS" == "1" ]]; then
    info "Enabling che/nerd-fonts COPR..."
    install_packages dnf5-plugins
    sudo dnf copr enable che/nerd-fonts -y
fi


# ============================================================
# Core desktop
# ============================================================

CORE_PKGS=(
    niri
    noctalia
    # Niri integrates X11 apps through xwayland-satellite. Fedora's package
    # depends on xorg-x11-server-Xwayland, so Xwayland is pulled in with it.
    xwayland-satellite
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    xdg-desktop-portal-gnome
    # Secret Service provider named in niri-portals.conf
    gnome-keyring gnome-keyring-pam
    pipewire
    pipewire-pulseaudio
    pipewire-alsa
    wireplumber
    playerctl
    NetworkManager
    NetworkManager-wifi
    nm-connection-editor
    bluez
    brightnessctl
    upower
    polkit
    swaylock
    wl-clipboard
    cliphist
    gvfs
    tumbler
    xdg-user-dirs
    adwaita-icon-theme
    google-noto-sans-fonts
    google-noto-serif-fonts
    google-noto-sans-cjk-fonts
    google-noto-serif-cjk-fonts
    google-noto-color-emoji-fonts
    linux-firmware alsa-sof-firmware
    abattis-cantarell-fonts
    dejavu-sans-fonts
    jetbrains-mono-fonts
    mesa-dri-drivers
    mesa-vulkan-drivers
    fontconfig alacritty nautilus firefox vlc
)

# Fedora's TuneD provides the power profile interface on a minimal install.
if ! rpm -q power-profiles-daemon >/dev/null 2>&1; then
    CORE_PKGS+=(tuned tuned-ppd)
fi

CORE_PKGS+=(greetd tuigreet)

info "Installing Niri + Noctalia desktop..."

install_packages "${CORE_PKGS[@]}"

# ============================================================
# Personal workstation software
# ============================================================

WORK_PKGS=(
    git
    /usr/bin/curl
    wget
    openssh-clients
    micro
    ripgrep
    fd-find
    fzf
    zoxide
    jq
    tree
    zip
    unzip
    7zip
    file-roller
    kitty
    foot
    mousepad
    evince
    loupe
    pavucontrol
    btop
    fastfetch
)
[[ $INSTALL_NERD_FONTS == 0 ]] || install_packages nerd-fonts
info "Installing available workstation extras..."
install_packages --skip-unavailable "${WORK_PKGS[@]}"
for bin in niri niri-session noctalia xwayland-satellite Xwayland; do
    have "$bin" || die "Missing required command $bin"
done


# ============================================================
# Font configuration
# ============================================================

info "Configuring preferred font (JetBrains Mono)..."

mkdir -p "$CONFIG_DIR/fontconfig"
write_file "$CONFIG_DIR/fontconfig/fonts.conf" <<EOF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <alias>
    <family>monospace</family>
    <prefer><family>${FONT_NAME}</family></prefer>
  </alias>
</fontconfig>
EOF

mkdir -p "$CONFIG_DIR/alacritty"
write_file "$CONFIG_DIR/alacritty/alacritty.toml" <<EOF
[font]
size = 11.0

[font.normal]
family = "${FONT_NAME}"
style = "Regular"

[font.bold]
family = "${FONT_NAME}"
style = "Bold"

[font.italic]
family = "${FONT_NAME}"
style = "Italic"

[font.bold_italic]
family = "${FONT_NAME}"
style = "Bold Italic"
EOF

mkdir -p "$CONFIG_DIR/kitty"
write_file "$CONFIG_DIR/kitty/kitty.conf" <<EOF
font_family ${FONT_NAME}
font_size 11.0
EOF

mkdir -p "$CONFIG_DIR/foot"
write_file "$CONFIG_DIR/foot/foot.ini" <<EOF
[main]
font=${FONT_NAME}:size=11
EOF

info "Font configuration applied."

# ============================================================
# XDG directories
# ============================================================

info "Creating XDG user directories..."

xdg-user-dirs-update

mkdir -p "$HOME/Pictures/Screenshots"

# ============================================================
# Niri configuration
# ============================================================

info "Configuring Niri..."

mkdir -p "$NIRI_DIR"

candidate=$(mktemp "$NIRI_DIR/.config.XXXXXXXX.kdl")

cat > "$candidate" <<'EOF'
//
// Niri + Noctalia
//
// Hardware-independent configuration.
// No monitor/output configuration is included intentionally.
//

//
// Required by Noctalia: allows notification actions and window activation
// from the shell.
//

debug {
    honor-xdg-activation-with-invalid-serial
}

input {
    keyboard {
        xkb {}
        numlock
    }

    touchpad {
        tap
        natural-scroll
    }
}

layout {
    gaps 4

    center-focused-column "never"
    always-center-single-column

    preset-column-widths {
        proportion 0.33333
        proportion 0.5
        proportion 0.66667
    }

    default-column-width {
        proportion 0.5
    }

    focus-ring {
        width 2
        active-color "#ffffff"
        inactive-color "#505050"
    }

    border {
        off
    }

    shadow {
        off
    }
}

//
// Noctalia v5
//

spawn-at-startup "noctalia"

//
// Prefer server-side decorations.
//

prefer-no-csd

//
// Screenshots
//

screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

//
// Firefox Picture-in-Picture
//

window-rule {
    match app-id=r#"firefox$"# title=r#"^Picture-in-Picture$"#
    open-floating true
}

//
// Floating Noctalia settings window
//

window-rule {
    match app-id="dev.noctalia.Noctalia"
    open-floating true

    default-column-width { fixed 1080; }
    default-window-height { fixed 920; }
}

//
// Keybindings
//

binds {

    //
    // System
    //

    Mod+Shift+Slash repeat=false {
        show-hotkey-overlay
    }

    Mod+Q repeat=false {
        close-window
    }

    Mod+O repeat=false {
        toggle-overview
    }

    //
    // Applications
    //

    Mod+T hotkey-overlay-title="Terminal" {
        spawn "alacritty"
    }

    Mod+E hotkey-overlay-title="File Manager" {
        spawn "nautilus"
    }

    Mod+B hotkey-overlay-title="Browser" {
        spawn "firefox"
    }

    //
    // Noctalia launcher, control center, settings and window switcher
    //

    Mod+S {
        spawn "noctalia" "msg" "panel-toggle" "launcher"
    }

    Mod+Space {
        spawn "noctalia" "msg" "panel-toggle" "control-center"
    }

    Mod+Comma {
        spawn "noctalia" "msg" "settings-toggle"
    }

    Alt+Tab {
        spawn "noctalia" "msg" "window-switcher" "hold"
    }

    //
    // Lock (uses the Noctalia lock screen)
    //

    Super+Alt+L hotkey-overlay-title="Lock Screen" {
        spawn "noctalia" "msg" "session" "lock"
    }

    //
    // Audio (routed through Noctalia for OSD feedback)
    //

    XF86AudioRaiseVolume allow-when-locked=true {
        spawn "noctalia" "msg" "volume-up"
    }

    XF86AudioLowerVolume allow-when-locked=true {
        spawn "noctalia" "msg" "volume-down"
    }

    XF86AudioMute allow-when-locked=true {
        spawn "noctalia" "msg" "volume-mute"
    }

    XF86AudioMicMute allow-when-locked=true {
        spawn "noctalia" "msg" "mic-mute"
    }

    //
    // Media
    //

    XF86AudioPlay allow-when-locked=true {
        spawn "playerctl" "play-pause"
    }

    XF86AudioStop allow-when-locked=true {
        spawn "playerctl" "stop"
    }

    XF86AudioPrev allow-when-locked=true {
        spawn "playerctl" "previous"
    }

    XF86AudioNext allow-when-locked=true {
        spawn "playerctl" "next"
    }

    //
    // Brightness (routed through Noctalia for OSD feedback)
    //

    XF86MonBrightnessUp allow-when-locked=true {
        spawn "noctalia" "msg" "brightness-up"
    }

    XF86MonBrightnessDown allow-when-locked=true {
        spawn "noctalia" "msg" "brightness-down"
    }

    //
    // Focus
    //

    Mod+Left {
        focus-column-left
    }

    Mod+Down {
        focus-window-down
    }

    Mod+Up {
        focus-window-up
    }

    Mod+Right {
        focus-column-right
    }

    Mod+Home {
        focus-column-first
    }

    Mod+End {
        focus-column-last
    }

    //
    // Move windows
    //

    Mod+Ctrl+Left {
        move-column-left
    }

    Mod+Ctrl+Down {
        move-window-down
    }

    Mod+Ctrl+Up {
        move-window-up
    }

    Mod+Ctrl+Right {
        move-column-right
    }

    Mod+Ctrl+Home {
        move-column-to-first
    }

    Mod+Ctrl+End {
        move-column-to-last
    }

    //
    // Monitor focus
    //

    Mod+Shift+Left {
        focus-monitor-left
    }

    Mod+Shift+Down {
        focus-monitor-down
    }

    Mod+Shift+Up {
        focus-monitor-up
    }

    Mod+Shift+Right {
        focus-monitor-right
    }

    //
    // Move column to monitor
    //

    Mod+Shift+Ctrl+Left {
        move-column-to-monitor-left
    }

    Mod+Shift+Ctrl+Down {
        move-column-to-monitor-down
    }

    Mod+Shift+Ctrl+Up {
        move-column-to-monitor-up
    }

    Mod+Shift+Ctrl+Right {
        move-column-to-monitor-right
    }

    //
    // Column sizing
    //

    Mod+R {
        switch-preset-column-width
    }

    Mod+Shift+R {
        switch-preset-window-height
    }

    Mod+F {
        maximize-column
    }

    Mod+Shift+F {
        fullscreen-window
    }

    Mod+C {
        center-column
    }

    //
    // Workspaces
    //

    Mod+1 { focus-workspace 1; }
    Mod+2 { focus-workspace 2; }
    Mod+3 { focus-workspace 3; }
    Mod+4 { focus-workspace 4; }
    Mod+5 { focus-workspace 5; }
    Mod+6 { focus-workspace 6; }
    Mod+7 { focus-workspace 7; }
    Mod+8 { focus-workspace 8; }
    Mod+9 { focus-workspace 9; }

    Mod+Shift+1 { move-column-to-workspace 1; }
    Mod+Shift+2 { move-column-to-workspace 2; }
    Mod+Shift+3 { move-column-to-workspace 3; }
    Mod+Shift+4 { move-column-to-workspace 4; }
    Mod+Shift+5 { move-column-to-workspace 5; }
    Mod+Shift+6 { move-column-to-workspace 6; }
    Mod+Shift+7 { move-column-to-workspace 7; }
    Mod+Shift+8 { move-column-to-workspace 8; }
    Mod+Shift+9 { move-column-to-workspace 9; }

    //
    // Workspace navigation
    //

    Mod+Page_Down {
        focus-workspace-down
    }

    Mod+Page_Up {
        focus-workspace-up
    }

    Mod+Ctrl+Page_Down {
        move-column-to-workspace-down
    }

    Mod+Ctrl+Page_Up {
        move-column-to-workspace-up
    }

    //
    // Quit
    //

    Mod+Shift+E {
        quit
    }
}
EOF

if niri_blur_supported; then
    cat >> "$candidate" <<'EOF'

//
// Noctalia surfaces: disable client-requested blur and xray.
// Requires niri >= 26.04.
//

layer-rule {
    match namespace=r#"^noctalia-(bar-[^"]+|notification|dock|panel|attached-panel|osd)$"#

    background-effect {
        blur false
        xray false
    }
}
EOF
else
    warn "niri ${NIRI_VERSION:-unknown} does not support background-effect rules (needs >= 26.04)."
    warn "Skipping the Noctalia blur layer-rule."
fi

# ============================================================
# Validate Niri configuration
# ============================================================

info "Validating Niri configuration..."

if ! niri validate --config "$candidate"; then
    die "Niri rejected the new configuration. $NIRI_CONFIG was left unchanged."
fi
publish "$NIRI_CONFIG"

# ============================================================
# Enable system services
# ============================================================

info "Enabling NetworkManager..."

    if systemctl is-active --quiet systemd-networkd.service || systemctl is-enabled --quiet systemd-networkd.service; then
        warn "Keeping systemd-networkd. Network controls may require a manual migration."
    else
        sudo systemctl enable NetworkManager.service
    fi

if rpm -q tuned-ppd >/dev/null 2>&1; then
    sudo systemctl enable tuned.service tuned-ppd.service || warn "Check TuneD power profile services after reboot."
fi

info "Enabling Bluetooth..."

sudo systemctl enable --now bluetooth || warn "Bluetooth service enable failed (may not be available)."


# ============================================================
# Enable PipeWire user services
# ============================================================

info "Enabling PipeWire user services..."

if systemctl --user enable pipewire.socket pipewire-pulse.socket wireplumber.service; then
    info "PipeWire user services enabled."
else
    warn "Could not enable PipeWire user services (no user session bus?)."
    warn "Fedora presets enable them automatically on your next login."
fi

# ============================================================
# Final checks
# ============================================================

info "Running final checks..."

printf '\n'

FAILED=0

check_bin() {
    local label="$1" bin="$2" path

    if path="$(command -v "$bin" 2>/dev/null)"; then
        printf '  [ok]   %-20s %s\n' "$label" "$path"
    else
        printf '  [FAIL] %-20s not found\n' "$label"
        FAILED=1
    fi
}

check_bin "Niri" niri
check_bin "Noctalia" noctalia
check_bin "XWayland Satellite" xwayland-satellite
check_bin "PipeWire" pipewire
check_bin "WirePlumber" wireplumber
check_bin "Alacritty" alacritty
check_bin "Nautilus" nautilus
check_bin "Firefox" firefox
check_bin "VLC" vlc

if [[ -f /usr/share/wayland-sessions/niri.desktop ]]; then
    printf '  [ok]   %-20s %s\n' "Niri session" "/usr/share/wayland-sessions/niri.desktop"
else
    printf '  [FAIL] %-20s missing\n' "Niri session"
    FAILED=1
fi

if (( FAILED )); then
    warn "Some components are missing. Review the output above."
    exit 1
fi

# ============================================================
# Finished
# ============================================================

configure_login
