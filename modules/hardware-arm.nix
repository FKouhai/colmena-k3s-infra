{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [ ./storage-maintenance.nix ];

  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;
}
