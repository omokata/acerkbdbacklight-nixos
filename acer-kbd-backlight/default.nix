# Keyboard backlight (RGB, Fn + numpad - / + / *) for the Acer Aspire 7
# A715-59G. See package.nix. Don't enable hardware.tuxedo-drivers or
# TUXEDO Control Center alongside this.
{ config, pkgs, ... }:

let
  driver = config.boot.kernelPackages.callPackage ./package.nix { };

  led = "rgb:kbd_backlight";
  bctl = "${pkgs.brightnessctl}/bin/brightnessctl --device=${led} --quiet";

  # Fn + numpad *: off <-> last brightness (100% if nothing saved yet).
  toggle = pkgs.writeShellScript "kbd-backlight-toggle" ''
    if [ "$(${bctl} get)" -gt 0 ]; then
      ${bctl} --save set 0
    else
      ${bctl} --restore || ${bctl} set 100%
    fi
  '';
in
{
  boot.extraModulePackages = [ driver ];

  # clevo_acpi autoloads from the CLV0001 ACPI device; this is a fallback.
  boot.kernelModules = [ "clevo_acpi" ];

  # Default color when the driver loads ("R G B", 0-255). Brightness is
  # saved/restored by systemd-backlight automatically.
  services.udev.extraRules = ''
    SUBSYSTEM=="leds", KERNEL=="rgb:kbd_backlight", ATTR{multi_intensity}="255 255 255"
  '';

  # Fn + numpad * / - / + make tuxedo_keyboard emit KEY_KBDILLUMTOGGLE (228),
  # KEY_KBDILLUMDOWN (229) and KEY_KBDILLUMUP (230). Nothing handles those
  # outside GNOME (oxwm can't bind XF86KbdBrightness*), so actkbd reads them
  # from evdev and runs as root, independent of the window manager.
  services.actkbd = {
    enable = true;
    bindings = [
      { keys = [ 228 ]; events = [ "key" ]; command = "${toggle}"; }
      { keys = [ 229 ]; events = [ "key" "rep" ]; command = "${bctl} set 10%-"; }
      { keys = [ 230 ]; events = [ "key" "rep" ]; command = "${bctl} set +10%"; }
    ];
  };

  environment.systemPackages = [ pkgs.brightnessctl ];
}
