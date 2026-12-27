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
