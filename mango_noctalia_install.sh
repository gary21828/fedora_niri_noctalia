#!/usr/bin/env bash
# MangoWM + Noctalia | bash mango_noctalia_install.sh
# Fedora 45+ minimal, Noctalia v5. Run as your regular user from a TTY.
# DISPLAY_MANAGER=gdm (default), sddm or greetd (tuigreet console login).
# ENABLE_RPM_FUSION=1 enables RPM Fusion Free and Nonfree. INSTALL_NERD_FONTS=1 enables che/nerd-fonts.
# Upgrades Fedora, replaces desktop configs with backups and selects graphical boot.
set -Eeuo pipefail

# ============================================================
# Configuration
# ============================================================

DISPLAY_MANAGER="${DISPLAY_MANAGER:-gdm}"
ENABLE_RPM_FUSION="${ENABLE_RPM_FUSION:-0}"
INSTALL_NERD_FONTS="${INSTALL_NERD_FONTS:-0}"

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"

MANGO_DIR="$HOME/.config/mango"
MANGO_CONFIG="$MANGO_DIR/config.conf"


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

[[ ! -e /run/ostree-booted ]] || die "Use a DNF-based Fedora installation."
[[ -z ${WAYLAND_DISPLAY:-} && -z ${DISPLAY:-} ]] || die "Run from a text console."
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

if (( FEDORA_VERSION < 45 )); then
    warn "This setup targets Fedora 45 and newer."
    warn "Detected Fedora ${FEDORA_VERSION}."
    exit 1
fi

case "$DISPLAY_MANAGER" in
    gdm|sddm|greetd) ;;
    *)
        die "DISPLAY_MANAGER must be 'gdm', 'sddm' or 'greetd' (got '${DISPLAY_MANAGER}')."
        ;;
esac

# Keep an enabled graphical manager when greetd is requested.
if [[ $DISPLAY_MANAGER == greetd ]]; then
    for dm in gdm sddm lightdm ly; do
        if systemctl is-enabled --quiet "$dm.service"; then
            warn "Keeping enabled $dm instead of greetd."
            DISPLAY_MANAGER=$dm
            break
        fi
    done
fi

info "Fedora ${FEDORA_VERSION} detected."
info "Display manager: ${DISPLAY_MANAGER}."

[[ "$INSTALL_NERD_FONTS" == "1" ]] && info "Nerd Fonts: enabled"

# ============================================================
# sudo authentication
# ============================================================

[[ ! -L $MANGO_CONFIG ]] || die "Refusing to overwrite a linked Mango configuration."
info "Checking sudo access..."

sudo -v
trap 'if [[ -n $candidate ]]; then rm -f -- "$candidate"; fi' EXIT
[[ $ENABLE_RPM_FUSION =~ ^[01]$ && $INSTALL_NERD_FONTS =~ ^[01]$ ]] || die "Feature flags must be 0 or 1."
sudo dnf upgrade --refresh -y

# ============================================================
# Optional repositories
# ============================================================

if [[ "$ENABLE_RPM_FUSION" == "1" ]]; then
    info "Enabling RPM Fusion (free + nonfree)..."
    sudo dnf install -y \
        "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
        "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm"
fi

if [[ "$INSTALL_NERD_FONTS" == "1" ]]; then
    info "Enabling che/nerd-fonts COPR..."
    sudo dnf install -y dnf5-plugins
    sudo dnf copr enable che/nerd-fonts -y
fi


# ============================================================
# Core desktop
# ============================================================

# Only packages required for a working Mango + Noctalia desktop. Noctalia
# provides its own lock screen, polkit agent and audio/network/Bluetooth
# controls, so separate agents and workstation extras are left out.
CORE_PKGS=(
    # Compositor and shell
    mango
    noctalia
    mango-contrib
    wlr-randr

    # Screenshots and X11 support (Mango is wlroots-based and uses Xwayland)
    grim
    slurp
    xorg-x11-server-Xwayland

    # Portals: file choosers, screencast (wlroots) and the Secret Service
    xdg-desktop-portal
    xdg-desktop-portal-gtk
    xdg-desktop-portal-wlr
    gnome-keyring gnome-keyring-pam

    # Audio
    pipewire
    pipewire-pulseaudio
    pipewire-alsa
    wireplumber
    playerctl

    # Network and Bluetooth
    NetworkManager
    NetworkManager-wifi
    bluez

    # Power, brightness and authentication
    upower
    brightnessctl
    polkit

    # Clipboard
    wl-clipboard
    cliphist

    # File manager support
    gvfs
    gvfs-mtp
    gvfs-smb
    udisks2
    tumbler
    nautilus
    xdg-user-dirs
    xdg-utils

    # Graphics, firmware and fonts
    mesa-dri-drivers
    mesa-vulkan-drivers
    mesa-libGL
    linux-firmware
    alsa-sof-firmware
    fontconfig
    adwaita-icon-theme
    jetbrains-mono-fonts
    google-noto-sans-fonts
    google-noto-serif-fonts
    google-noto-sans-cjk-fonts
    google-noto-serif-cjk-fonts
    google-noto-color-emoji-fonts

    # Core applications
    alacritty
    firefox

    # Command-line tools
    git
    vim
    /usr/bin/curl
)

# Fedora's TuneD provides the power profile interface on a minimal install.
if ! rpm -q power-profiles-daemon >/dev/null 2>&1; then
    CORE_PKGS+=(tuned tuned-ppd)
fi

# Display-manager-specific packages.
case "$DISPLAY_MANAGER" in
    gdm|sddm) CORE_PKGS+=("$DISPLAY_MANAGER") ;;
    greetd) CORE_PKGS+=(greetd tuigreet) ;;
    # Existing lightdm or ly installations need no additional packages.
esac

info "Installing Mango + Noctalia desktop..."

sudo dnf install -y "${CORE_PKGS[@]}"

[[ $INSTALL_NERD_FONTS == 0 ]] || sudo dnf install -y nerd-fonts

for bin in mango noctalia mmsg Xwayland grim slurp wl-copy wpctl; do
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
# Mango 0.19 looks in ~/.config/mango even with a custom XDG_CONFIG_HOME.
# https://docs.noctalia.dev/noctalia/compositor-settings/mango/
info "Preparing Mango and Noctalia"
mkdir -p "$MANGO_DIR"
candidate=$(mktemp "$MANGO_DIR/.candidate.XXXXXXXX.conf")
cat > "$candidate" <<'CONF'
# Mango + Noctalia v5. Super+R reloads this file.
exec_once=noctalia
layer_animations=0
blur_layer=0
layer_shadows=0
tap_to_click=1
border_px=2
border_radius=6
gap_inner_horizontal=4
gap_inner_vertical=4
gap_outer_horizontal=6
gap_outer_vertical=6

# Applications and shell
bind=SUPER,Return,spawn,alacritty
bind=SUPER,t,spawn,alacritty
bind=SUPER,e,spawn,nautilus
bind=SUPER,b,spawn,firefox
bind=SUPER,s,spawn,noctalia msg panel-toggle launcher
bind=SUPER,space,spawn,noctalia msg panel-toggle control-center
bind=SUPER,comma,spawn,noctalia msg settings-toggle
bind=SUPER+ALT,l,spawn,noctalia msg session lock
bind=NONE,Print,spawn,grim
bind=NONE,XF86AudioRaiseVolume,spawn,noctalia msg volume-up
bind=NONE,XF86AudioLowerVolume,spawn,noctalia msg volume-down
bind=NONE,XF86AudioMute,spawn,noctalia msg volume-mute
bind=NONE,XF86AudioMicMute,spawn,noctalia msg mic-mute
bind=NONE,XF86MonBrightnessUp,spawn,noctalia msg brightness-up
bind=NONE,XF86MonBrightnessDown,spawn,noctalia msg brightness-down
bind=NONE,XF86AudioPlay,spawn,playerctl play-pause
bind=NONE,XF86AudioNext,spawn,playerctl next
bind=NONE,XF86AudioPrev,spawn,playerctl previous

# Window management
bind=SUPER,r,reload_config
bind=SUPER+SHIFT,e,quit
bind=SUPER,q,killclient
bind=SUPER,o,toggleworkspaceoverview,all
bind=ALT,Tab,overcircle,next
bind=SUPER,f,togglefullscreen
bind=SUPER+SHIFT,space,togglefloating
bind=SUPER,n,switch_layout
bind=SUPER,Left,focusdir,left
bind=SUPER,Right,focusdir,right
bind=SUPER,Up,focusdir,up
bind=SUPER,Down,focusdir,down
bind=SUPER+SHIFT,Left,move_client,left
bind=SUPER+SHIFT,Right,move_client,right
bind=SUPER+SHIFT,Up,move_client,up
bind=SUPER+SHIFT,Down,move_client,down
bind=SUPER+ALT,Left,focusmon,left
bind=SUPER+ALT,Right,focusmon,right
bind=SUPER+CTRL,Left,tagmon,left
bind=SUPER+CTRL,Right,tagmon,right
mousebind=SUPER,btn_left,moveresize,curmove
mousebind=SUPER,btn_right,moveresize,curresize
CONF
for tag in {1..9}; do
    printf 'tag_rule=id:%s,layout_name:tile\nbind=SUPER,%s,view,%s,0\nbind=SUPER+SHIFT,%s,tag,%s,0\n' \
        "$tag" "$tag" "$tag" "$tag" "$tag" >> "$candidate"
done
if ! mango -p -c "$candidate"; then
    die "Mango rejected the generated settings. Existing Mango settings are unchanged."
fi
if [[ -e $MANGO_DIR/config.toml ]]; then
    warn "Mango gives config.conf precedence over your existing config.toml."
fi
publish "$MANGO_CONFIG"

# Enable system services for the next boot.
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

check_bin "Mango" mango
check_bin "Noctalia" noctalia
check_bin "XWayland" Xwayland
check_bin "Desktop Portal" /usr/libexec/xdg-desktop-portal
check_bin "PipeWire" pipewire
check_bin "WirePlumber" wireplumber
check_bin "Playerctl" playerctl
check_bin "Alacritty" alacritty
check_bin "Nautilus" nautilus
check_bin "Firefox" firefox

if [[ -f /usr/share/wayland-sessions/mango.desktop ]]; then
    printf '  [ok]   %-20s %s\n' "Mango session" "/usr/share/wayland-sessions/mango.desktop"
else
    printf '  [FAIL] %-20s missing\n' "Mango session"
    FAILED=1
fi

if (( FAILED )); then
    warn "Some components are missing. Review the output above."
    exit 1
fi

# ============================================================
# Finished
# ============================================================

if [[ $DISPLAY_MANAGER == greetd ]]; then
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
command = "tuigreet --cmd mango"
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
fi

# Switch at reboot without stopping the current login session.
for dm in gdm sddm lightdm ly greetd; do
    if [[ $dm != "$DISPLAY_MANAGER" ]] && systemctl is-enabled --quiet "$dm.service"; then
        sudo systemctl disable "$dm.service"
    fi
done
sudo systemctl enable "$DISPLAY_MANAGER.service"
sudo systemctl set-default graphical.target

printf '\n  Services:\n'

for svc in NetworkManager bluetooth "$DISPLAY_MANAGER"; do
    state="$(systemctl is-enabled "$svc" 2>/dev/null || true)"
    printf '  %-8s %-16s %s\n' "" "$svc" "${state:-unknown}"
done

printf '\n'

info "Setup complete. Super+T opens Alacritty, Super+S opens the launcher."
info "Super+Space opens Control Center. Super+N cycles layouts. Super+Shift+E exits."
info "Mango config: $MANGO_CONFIG"

if [[ "$DISPLAY_MANAGER" == "greetd" ]]; then
    printf 'Reboot and sign in at the tuigreet prompt to start Mango.\n'
else
    printf '\nReboot, then select "Mango" in the %s session menu.\n\n' "${DISPLAY_MANAGER^^}"
fi
