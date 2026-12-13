# Fedora Minimal with Niri and Noctalia

[niri_noctalia_install.sh](niri_noctalia_install.sh) sets up the Niri Wayland compositor and Noctalia v5 on a fresh Fedora 44 or newer Minimal installation. It includes Alacritty, Nautilus, Firefox, VLC, PipeWire, WirePlumber and XWayland support.

## Before you install

Start from a local text console with internet access and a regular account that can use `sudo`. The script requires a DNF-based Fedora installation.

**Back up existing desktop settings first.** The installer upgrades Fedora, installs packages, enables graphical boot and switches the login manager. It replaces Niri, fontconfig and terminal settings, saving changed files alongside the originals with a `.bak` suffix. Earlier backups are numbered.

## Install

Download and review the script, then run it as your regular user. It calls `sudo` when needed.

```bash
curl -fL https://raw.githubusercontent.com/gary21828/fedora_niri_noctalia/main/niri_noctalia_install.sh -o niri_noctalia_install.sh
less niri_noctalia_install.sh
bash niri_noctalia_install.sh
```

After the script reports success, reboot. At the default GDM login screen, select your user, choose **Niri** from the session menu and sign in.

### Options

Set these variables on the installation command. For example, to use SDDM and enable RPM Fusion, replace the last command above with

```bash
DISPLAY_MANAGER=sddm ENABLE_RPM_FUSION=1 bash niri_noctalia_install.sh
```

| Variable | Default | Choices |
| --- | --- | --- |
| `DISPLAY_MANAGER` | `gdm` | `gdm` or `sddm` for a graphical session menu, or `greetd` for an authenticated agreety text prompt that launches Niri |
| `ENABLE_RPM_FUSION` | `0` | Set to `1` to enable the RPM Fusion Free and Nonfree repositories |
| `INSTALL_NERD_FONTS` | `0` | Set to `1` to enable the third-party `che/nerd-fonts` COPR and install Nerd Fonts |

## Login and configuration safety

All three login managers use `graphical.target` on the next boot. With greetd, sign in through agreety to start Niri. The installer stages the new greetd configuration before replacing `/etc/greetd/config.toml` and saves a changed previous file as `config.toml.bak`.

If Niri rejects the generated settings, the installer leaves the current Niri configuration in place and stops before switching login managers. Earlier package and desktop settings changes remain in effect.

## First login

Mod is the Super (Windows) key in a normal Niri session.

| Shortcut | Action |
| --- | --- |
| Mod + S | Open the Noctalia launcher |
| Mod + Space | Toggle Control Center |
| Mod + T | Open Alacritty |
| Mod + E | Open Nautilus |
| Mod + B | Open Firefox |
| Mod + O | Toggle overview |
| Mod + Q | Close the focused window |
| Super + Alt + L | Lock the screen |
| Mod + Shift + / | Show keyboard shortcuts |

## Troubleshooting

If the login screen fails or the session immediately closes, press **Ctrl + Alt + F3**, sign in and run

```bash
niri validate
systemctl get-default
systemctl status display-manager.service
journalctl -b -u gdm -u sddm -u greetd --no-pager
```

The expected boot target is `graphical.target`. To test Niri directly from a local console, run `niri-session` as your regular user.

The installer validates the new Niri configuration before replacing the current one. If you need to recover previous settings, review `~/.config/niri/config.kdl.bak` before restoring it. If you set `XDG_CONFIG_HOME`, look under that directory instead.

## Verification

Bash syntax, ShellCheck, Niri 26.04 configuration validation and simulated installer runs passed. A full Fedora installation, reboot and graphical login have yet to be verified.
