#!/bin/bash
# Keyboard backlight (RGB, Fn + numpad - / + / *) for the Acer Aspire 7
# A715-59G on non-NixOS distros (Debian/Ubuntu, Fedora, Arch, openSUSE, ...).
# Same driver as package.nix / default.nix, installed through DKMS so it is
# rebuilt automatically on kernel updates.
#
#   sudo ./install.sh               install / reinstall
#   sudo ./install.sh --no-hotkeys  skip the Fn-key service (GNOME / KDE
#                                   already handle the keys via UPower)
#   sudo ./install.sh --src DIR     use an existing tuxedo-drivers checkout
#                                   instead of cloning it
#   sudo ./install.sh --uninstall   remove everything this script installed
#
# Don't install TUXEDO's own tuxedo-drivers package or TUXEDO Control Center
# alongside this.

set -euo pipefail

PKG=tuxedo-drivers-acer
VER=4.25.2
# Tag v4.25.2_rc, pinned to the tested commit (same as package.nix).
REPO=https://gitlab.com/tuxedocomputers/development/packages/tuxedo-drivers.git
TAG=v4.25.2_rc
REV=07a681fc52c4ae0c90991247c1c1d8a62740eda4

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRCDIR=/usr/src/$PKG-$VER
KEYS_BIN=/usr/local/sbin/acer-kbd-backlight-keys
KEYS_UNIT=/etc/systemd/system/acer-kbd-backlight-keys.service
UDEV_RULE=/etc/udev/rules.d/99-acer-kbd-backlight.rules
MODLOAD=/etc/modules-load.d/acer-kbd-backlight.conf

hotkeys=1
src=""
action=install

die() { echo "error: $*" >&2; exit 1; }
info() { echo "==> $*"; }

while [ $# -gt 0 ]; do
	case $1 in
		--no-hotkeys) hotkeys=0 ;;
		--uninstall) action=uninstall ;;
		--src) shift; src=${1:?--src needs a directory} ;;
		-h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) die "unknown option: $1 (see --help)" ;;
	esac
	shift
done

[ "$(id -u)" = 0 ] || die "run as root (sudo $0)"

uninstall() {
	if [ -e "$KEYS_UNIT" ]; then
		systemctl disable --now acer-kbd-backlight-keys.service || true
	fi
	rm -f "$KEYS_UNIT" "$KEYS_BIN" "$UDEV_RULE" "$MODLOAD"
	systemctl daemon-reload || true
	if command -v dkms >/dev/null && dkms status "$PKG/$VER" 2>/dev/null | grep -q .; then
		dkms remove "$PKG/$VER" --all
	fi
	rm -rf "$SRCDIR"
	for m in clevo_acpi tuxedo_keyboard tuxedo_compatibility_check; do
		modprobe -r "$m" 2>/dev/null || true
	done
	info "uninstalled"
}

if [ $action = uninstall ]; then
	uninstall
	exit 0
fi

# --- prerequisites -----------------------------------------------------------

deps_hint() {
	local id=""
	# shellcheck disable=SC1091
	[ -r /etc/os-release ] && id=$(. /etc/os-release; echo "$ID $ID_LIKE")
	case " $id " in
		*" arch "*)
			echo "  sudo pacman -S --needed dkms git base-devel linux-headers"
			echo "  (use the headers matching your kernel, e.g. linux-lts-headers)" ;;
		*" fedora "*|*" rhel "*)
			echo "  sudo dnf install dkms git make gcc kernel-devel-matched" ;;
		*" suse "*|*" opensuse "*)
			echo "  sudo zypper install dkms git make gcc kernel-default-devel" ;;
		*" debian "*|*" ubuntu "*)
			echo "  sudo apt install dkms git build-essential linux-headers-$(uname -r)" ;;
		*)
			echo "  dkms, git, make, gcc and the headers for kernel $(uname -r)" ;;
	esac
}

missing=()
for c in dkms make gcc patch; do command -v $c >/dev/null || missing+=("$c"); done
[ -n "$src" ] || command -v git >/dev/null || missing+=(git)
[ -e "/lib/modules/$(uname -r)/build" ] || missing+=("kernel headers for $(uname -r)")
if [ ${#missing[@]} -gt 0 ]; then
	echo "missing: ${missing[*]}" >&2
	echo "install them with:" >&2
	deps_hint >&2
	exit 1
fi
command -v systemctl >/dev/null || [ $hotkeys = 0 ] ||
	die "the hotkey service needs systemd; rerun with --no-hotkeys"

# Refuse to fight with a distro / TUXEDO tuxedo-drivers install.
if dkms status 2>/dev/null | grep -q '^tuxedo-drivers[,/]'; then
	die "TUXEDO's tuxedo-drivers is installed via DKMS; remove it first"
fi
if m=$(modinfo -n tuxedo_keyboard 2>/dev/null) && [ -n "$m" ] &&
	! dkms status "$PKG/$VER" 2>/dev/null | grep -q installed; then
	die "a tuxedo_keyboard module is already installed ($m); remove that package first"
fi

# --- driver source -----------------------------------------------------------

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [ -n "$src" ]; then
	[ -f "$src/src/tuxedo_keyboard.c" ] || die "$src doesn't look like tuxedo-drivers"
	info "using tuxedo-drivers from $src"
	cp -r "$src" "$tmp/tuxedo-drivers"
	chmod -R u+w "$tmp/tuxedo-drivers"
else
	info "fetching tuxedo-drivers $TAG"
	git clone --quiet --depth 1 --branch "$TAG" "$REPO" "$tmp/tuxedo-drivers"
	got=$(git -C "$tmp/tuxedo-drivers" rev-parse HEAD)
	[ "$got" = "$REV" ] || die "tag $TAG is $got, expected $REV; refusing to build"
fi

info "applying allow-non-tuxedo.patch"
patch -d "$tmp/tuxedo-drivers" -p1 --quiet --forward < "$HERE/allow-non-tuxedo.patch"

# --- DKMS --------------------------------------------------------------------

if dkms status "$PKG/$VER" 2>/dev/null | grep -q .; then
	info "removing previous $PKG/$VER from DKMS"
	dkms remove "$PKG/$VER" --all
fi
rm -rf "$SRCDIR"
mkdir -p "$SRCDIR"
cp -r "$tmp/tuxedo-drivers/src" "$SRCDIR/"
cp "$tmp/tuxedo-drivers/LICENSE" "$SRCDIR/"

# Build ONLY the three modules the backlight needs; clevo_wmi, fan/power
# modules, etc. are never built or installed (package.nix deletes them after
# building, this skips them entirely).
cat > "$SRCDIR/src/Kbuild" <<'EOF'
obj-m += tuxedo_keyboard.o
obj-m += clevo_acpi.o
obj-y += tuxedo_compatibility_check/
EOF

cat > "$SRCDIR/dkms.conf" <<EOF
PACKAGE_NAME="$PKG"
PACKAGE_VERSION="$VER"
MAKE[0]="make -C \${kernel_source_dir} M=\${dkms_tree}/\${PACKAGE_NAME}/\${PACKAGE_VERSION}/build/src modules"
BUILT_MODULE_NAME[0]="tuxedo_compatibility_check"
BUILT_MODULE_LOCATION[0]="src/tuxedo_compatibility_check"
DEST_MODULE_LOCATION[0]="/updates"
BUILT_MODULE_NAME[1]="tuxedo_keyboard"
BUILT_MODULE_LOCATION[1]="src"
DEST_MODULE_LOCATION[1]="/updates"
BUILT_MODULE_NAME[2]="clevo_acpi"
BUILT_MODULE_LOCATION[2]="src"
DEST_MODULE_LOCATION[2]="/updates"
AUTOINSTALL="yes"
EOF

info "building with DKMS (kernel $(uname -r))"
dkms add "$PKG/$VER"
dkms install "$PKG/$VER"

# --- system config -----------------------------------------------------------

# clevo_acpi autoloads from the CLV0001 ACPI device; this is a fallback.
echo clevo_acpi > "$MODLOAD"

# Default color when the driver loads ("R G B", 0-255). Brightness is
# saved/restored by systemd-backlight automatically.
cat > "$UDEV_RULE" <<'EOF'
SUBSYSTEM=="leds", KERNEL=="rgb:kbd_backlight", ATTR{multi_intensity}="255 255 255"
EOF
udevadm control --reload 2>/dev/null || true

if [ $hotkeys = 1 ]; then
	info "installing Fn-key service"
	install -m 755 "$HERE/kbd-backlight-keys.sh" "$KEYS_BIN"
	cat > "$KEYS_UNIT" <<EOF
[Unit]
Description=Acer A715-59G keyboard backlight hotkeys (Fn + numpad * - +)
After=systemd-modules-load.service

[Service]
ExecStart=$KEYS_BIN
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
	systemctl daemon-reload
	systemctl enable acer-kbd-backlight-keys.service
else
	if [ -e "$KEYS_UNIT" ]; then
		systemctl disable --now acer-kbd-backlight-keys.service || true
		rm -f "$KEYS_UNIT" "$KEYS_BIN"
		systemctl daemon-reload
	fi
fi

# --- load now ----------------------------------------------------------------

info "loading clevo_acpi"
if modprobe clevo_acpi; then
	udevadm trigger --subsystem-match=leds 2>/dev/null || true
	[ $hotkeys = 1 ] && systemctl restart acer-kbd-backlight-keys.service
	info "done; the backlight should be on now"
else
	echo
	echo "modprobe failed. With Secure Boot on, the module must be signed by a"
	echo "key you enrolled: see the README (mokutil --import), then reboot."
	exit 1
fi
