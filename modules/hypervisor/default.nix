{
  config,
  lib,
  agenix,
  ...
}:
let
  cfg = config.hypervisor;
in
{
  options.hypervisor = {
    enable = lib.mkEnableOption "microVM hypervisor host";

    guests = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Guest names; each is imported from ../microvm/guests/<name>.nix";
    };

    logd = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
      default = [ ];
      description = "Extra modules appended to each guest's imports (e.g. aphelion-logd)";
    };
  };

  config = lib.mkIf cfg.enable {
    microvm.host.enable = true;

    microvm.vms =
      lib.mapAttrs
        (name: _config: {
          specialArgs = { inherit agenix; };
          config.imports = [ (../microvm/guests/${name}.nix) ] ++ cfg.logd;
        })
        (lib.genAttrs cfg.guests (_: null));
  };
}
