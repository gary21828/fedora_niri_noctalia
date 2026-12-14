# Fedora Minimal with Niri and Noctalia

[niri_noctalia_install.sh](niri_noctalia_install.sh) sets up the Niri Wayland compositor and Noctalia v5 on a fresh Fedora 44 or newer Minimal installation. It includes Alacritty, Nautilus, Firefox, VLC, PipeWire, WirePlumber and XWayland support.

[mango_noctalia_install.sh](mango_noctalia_install.sh) sets up Mango with Noctalia on Fedora 45 or newer. Both installers use `greetd` with `tuigreet` for login.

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

For Mango, download and review `mango_noctalia_install.sh` instead, then run `bash mango_noctalia_install.sh`.

After a successful install, reboot and sign in at the tuigreet text prompt. The Niri installer starts `niri-session`; the Mango installer starts `mango`.

### Options

Set these variables for a full installation. For example, to enable RPM Fusion:

```bash
ENABLE_RPM_FUSION=1 bash niri_noctalia_install.sh
```

| Variable | Default | Choices |
| --- | --- | --- |
| `ENABLE_RPM_FUSION` | `0` | Set to `1` to enable the RPM Fusion Free and Nonfree repositories |
| `INSTALL_NERD_FONTS` | `0` | Set to `1` to enable the third-party `che/nerd-fonts` COPR and install Nerd Fonts |

## Switch an existing installation to tuigreet

Run the matching script as your regular user, from a local text console. Use the Niri command if `niri-session` is already installed (Fedora 44+), or the Mango command if `mango` is already installed (Fedora 45+):

```bash
bash niri_noctalia_install.sh --login-only
# Or, for an existing Mango desktop:
bash mango_noctalia_install.sh --login-only
```

`--login-only` installs greetd and tuigreet and changes the system-wide login setup for the next boot. It skips the full system upgrade and does not reinstall the compositor or rewrite its desktop config. Run only the command for the session you want to start by default: both scripts use the same `/etc/greetd/config.toml`, so the last successful run determines the default session.

## Login and configuration safety

Both the full install and `--login-only` enable `greetd.service` and set `graphical.target` for the next boot. They can disable the previous display manager. Before replacing an existing greetd config, the script saves a changed file as `/etc/greetd/config.toml.bak`; earlier backups are numbered. Keep a working text console available before rebooting.

On a full Niri install, if Niri rejects the generated settings, the installer leaves the current Niri configuration in place and stops before switching login managers. Earlier package and desktop settings changes remain in effect.

## First login

These shortcuts are for Niri. Mod is the Super (Windows) key by default.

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
systemctl get-default
systemctl status greetd.service
journalctl -b -u greetd.service --no-pager
```

The expected boot target is `graphical.target`. From a local console, run `niri-session` for Niri or `mango` for Mango as your regular user to test the session directly. If the login switch failed, check which service is enabled and review `/etc/greetd/config.toml.bak` before rebooting or restoring anything.

The installer validates the new Niri configuration before replacing the current one. If you need to recover previous settings, review `~/.config/niri/config.kdl.bak` before restoring it. If you set `XDG_CONFIG_HOME`, look under that directory instead.

## Verification

Bash syntax, ShellCheck, Niri 26.04 configuration validation and simulated installer runs passed. A full Fedora installation, reboot and graphical login have yet to be verified.
