#!/bin/bash
# Fn + numpad * / - / + handler for the Acer Aspire A715-59G keyboard
# backlight, for distros without the NixOS actkbd setup (see default.nix).
#
# tuxedo_keyboard emits KEY_KBDILLUMTOGGLE (228), KEY_KBDILLUMDOWN (229) and
# KEY_KBDILLUMUP (230) on its "TUXEDO Keyboard" input device. This reads those
# events straight from evdev (coreutils only, no brightnessctl/actkbd) and
# writes the LED's sysfs brightness. Runs as root from
# acer-kbd-backlight-keys.service, independent of the desktop / window manager.

set -u

LED=/sys/class/leds/rgb:kbd_backlight
STATE=/run/acer-kbd-backlight.last   # brightness to restore after toggle-off
STEP_PERCENT=10
DEV_NAME="TUXEDO Keyboard"

find_device() {
	# Print /dev/input/eventN of the input device named $DEV_NAME.
	awk -v name="N: Name=\"$DEV_NAME\"" '
		$0 == name { found = 1 }
		found && /^H: Handlers=/ {
			for (i = 1; i <= NF; i++)
				if ($i ~ /^event[0-9]+$/) { print "/dev/input/" $i; exit }
		}
		/^$/ { found = 0 }
	' /proc/bus/input/devices
}

get() { cat "$LED/brightness"; }

set_level() {
	local v=$1 max
	max=$(cat "$LED/max_brightness")
	((v < 0)) && v=0
	((v > max)) && v=$max
	echo "$v" > "$LED/brightness"
}

step() {
	local max s
	max=$(cat "$LED/max_brightness")
	s=$((max * STEP_PERCENT / 100))
	((s < 1)) && s=1
	echo "$s"
}

toggle() {
	local cur
	cur=$(get)
	if ((cur > 0)); then
		echo "$cur" > "$STATE"
		set_level 0
	elif [ -s "$STATE" ]; then
		set_level "$(cat "$STATE")"
	else
		set_level "$(cat "$LED/max_brightness")"
	fi
}

# Wait for the driver (module load / LED registration can lag behind boot).
dev=""
for _ in $(seq 60); do
	dev=$(find_device)
	[ -n "$dev" ] && [ -e "$LED/brightness" ] && break
	sleep 1
done
if [ -z "$dev" ] || [ ! -e "$LED/brightness" ]; then
	echo "\"$DEV_NAME\" input device or $LED not found; is clevo_acpi loaded?" >&2
	exit 1
fi
echo "listening on $dev ($DEV_NAME)"

# struct input_event on x86_64 is 24 bytes: 16 bytes timeval, then u16 type,
# u16 code, s32 value. od prints it as 12 u16 words per line; stdbuf stops od
# from holding its output in a pipe buffer.
stdbuf -oL od -An -v -w24 -t u2 "$dev" |
while read -r _ _ _ _ _ _ _ _ type code value _; do
	# EV_KEY = 1; value 1 = press, 2 = autorepeat, 0 = release.
	[ "$type" = 1 ] || continue
	case "$code:$value" in
		228:1)       toggle ;;
		229:1|229:2) set_level $(($(get) - $(step))) ;;
		230:1|230:2) set_level $(($(get) + $(step))) ;;
	esac
done

# od exits if the device goes away; let systemd restart us.
exit 1
