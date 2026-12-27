# Setting up for NixOS

1. clone this repo into `/etc/nixos`
2. Add this line into `configuration.nix`

```
  imports =
    [
      # Include the results of the hardware scan.
      ./hardware-configuration.nix
      ./modules/acer-kbd-backlight
    ];
```

# Setting up on other distros (Debian/Ubuntu, Fedora, Arch, openSUSE, ...)

`acer-kbd-backlight/install.sh` installs the same driver through DKMS, so it
is rebuilt automatically when the kernel updates.

1. Install the build dependencies (the script tells you the command for your
   distro if something is missing):

   | Distro        | Command                                                                  |
   |---------------|--------------------------------------------------------------------------|
   | Debian/Ubuntu | `sudo apt install dkms git build-essential linux-headers-$(uname -r)`    |
   | Fedora        | `sudo dnf install dkms git make gcc kernel-devel-matched`                |
   | Arch          | `sudo pacman -S --needed dkms git base-devel linux-headers`              |
   | openSUSE      | `sudo zypper install dkms git make gcc kernel-default-devel`             |

2. Run the installer:

   ```
   cd acer-kbd-backlight
   sudo ./install.sh
   ```

What it does:

- fetches tuxedo-drivers at the same pinned commit as `package.nix`, applies
  `allow-non-tuxedo.patch`, and builds **only** `tuxedo_keyboard`,
  `clevo_acpi` and `tuxedo_compatibility_check` via DKMS
- adds a udev rule that sets the default colour to white
  (`/etc/udev/rules.d/99-acer-kbd-backlight.rules`; edit the `R G B` values
  to change it)
- installs `acer-kbd-backlight-keys.service`, which makes Fn + numpad `*` / `-`
  / `+` toggle / dim / brighten the backlight, whatever desktop or window
  manager you use

Options:

- `--no-hotkeys`: skip the hotkey service. Use this on GNOME or KDE, which
  already handle these keys (otherwise each press changes the brightness twice).
- `--src DIR`: build from an existing tuxedo-drivers checkout instead of cloning.
- `--uninstall`: remove everything the script installed.

Don't install TUXEDO's own `tuxedo-drivers` package or TUXEDO Control Center
alongside this.

**Secure Boot:** the module has to be signed with a key the firmware trusts.
Recent DKMS signs it automatically with `/var/lib/dkms/mok.pub`. Enroll that
key once with `sudo mokutil --import /var/lib/dkms/mok.pub`, reboot and
confirm it in the blue MOK screen. Ubuntu does this for you when it installs
DKMS.
