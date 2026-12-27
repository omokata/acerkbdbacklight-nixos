# TUXEDO's tuxedo-drivers, patched for the Acer Aspire A715-59G (Clevo
# CLV0001 / DCHU interface). Builds the tree but installs ONLY the three
# modules needed for the keyboard backlight; clevo_wmi, fan/power modules,
# etc. are never installed. Port of ~/dotfiles/acer-kbd-backlight (DKMS).
{
  lib,
  stdenv,
  fetchFromGitLab,
  kernel,
  kernelModuleMakeFlags,
}:

stdenv.mkDerivation {
  pname = "tuxedo-drivers-acer";
  version = "4.25.2-${kernel.version}";

  # Tag v4.25.2_rc, pinned to the tested commit.
  src = fetchFromGitLab {
    group = "tuxedocomputers";
    owner = "development/packages";
    repo = "tuxedo-drivers";
    rev = "07a681fc52c4ae0c90991247c1c1d8a62740eda4";
    hash = "sha256-Ph1MFLITpdEM2i3GjvIivYdzYorwmZDsV5HmxYCNa18=";
  };

  # Only makes tuxedo_keyboard log instead of refusing on non-TUXEDO hardware.
  patches = [ ./allow-non-tuxedo.patch ];

  nativeBuildInputs = kernel.moduleBuildDependencies;

  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
  ];

  # Kbuild needs the absolute path of the external module dir.
  preBuild = ''
    makeFlagsArray+=("M=$PWD/src")
  '';

  buildFlags = [ "modules" ];

  # modules_install (not a plain copy) so the kernel's cmd_sign step writes
  # the .ko.cer files the NixOS module aggregator expects. Everything except
  # the three wanted modules is then deleted.
  installTargets = [ "modules_install" ];
  installFlags = [
    "INSTALL_MOD_PATH=${placeholder "out"}"
    "INSTALL_MOD_DIR=updates"
  ];

  postInstall = ''
    dest=$out/lib/modules/${kernel.modDirVersion}/updates
    find $dest -type f \
      ! -name 'tuxedo_compatibility_check.ko*' \
      ! -name 'tuxedo_keyboard.ko*' \
      ! -name 'clevo_acpi.ko*' \
      -delete
    find $dest -depth -type d -empty -delete
    # Fail loudly if a wanted module went missing.
    for m in tuxedo_compatibility_check tuxedo_keyboard clevo_acpi; do
      ls $dest/$m.ko* >/dev/null
    done
  '';

  meta = {
    description = "Keyboard backlight driver (clevo_acpi) for Acer Aspire A715-59G";
    homepage = "https://gitlab.com/tuxedocomputers/development/packages/tuxedo-drivers";
    license = lib.licenses.gpl2Plus;
    platforms = [ "x86_64-linux" ];
  };
}
