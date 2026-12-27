{
  description = "NixOS cluster deployment via Colmena";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    aphelion.url = "path:/home/franky/sw/go/aphelion";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    microvm = {
      url = "github:astro/microvm.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    colmena = {
      url = "github:nix-community/colmena";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel";
    circus.url = "github:manic-systems/circus/b4147cd11a1434a97915eeb86c8df920ff67cfbb";
  };

  outputs =
    {
      self,
      aphelion,
      nixpkgs,
      agenix,
      disko,
      microvm,
      nix-cachyos-kernel,
      colmena,
      circus,
    }:
    let
      lib = nixpkgs.lib;

      # Imported into every microvm NixOS config — both via colmena direct
      # deploy and via copernico's microvm.vms definitions.
      microvmLogd = [
        aphelion.nixosModules.aphelion-logd
        {
          services.aphelion-logd = {
            enable = true;
            openFirewall = true;
          };
        }
      ];

      mkNode =
        {
          hostname,
          ip,
          hostConfig,
          hardwareConfig,
          tags ? [ ],
          buildOnTarget ? false,
        }:
        {
          imports = [
            hostConfig
            hardwareConfig
            agenix.nixosModules.default
          ];

          deployment = {
            targetHost = ip;
            targetUser = "nixos";
            inherit tags buildOnTarget;
          };
        };

    in
    {
      colmena = {
        meta = {
          nixpkgs = import nixpkgs {
            localSystem = "x86_64-linux";
            overlays = [
              aphelion.overlays.default
              nix-cachyos-kernel.overlays.default
            ];
          };
          specialArgs = { inherit lib agenix; };
        };

        worker05 = mkNode {
          hostname = "worker05";
          ip = "192.168.0.101";
          hostConfig = ./hosts/worker05.nix;
          hardwareConfig = ./hosts/worker05-hardware-configuration.nix;
          tags = [
            "workers"
            "arm"
          ];
          buildOnTarget = true;
        };

        worker01 = {
          imports = [
            ./hosts/worker01.nix
            ./hosts/worker01-hardware-configuration.nix
            agenix.nixosModules.default
          ];
          deployment = {
            targetHost = "192.168.0.102";
            targetUser = "nixos";
            tags = [
              "workers"
              "arm"
            ];
            buildOnTarget = true;
          };
        };

        worker02 = {
          imports = [
            ./hosts/worker02.nix
            ./hosts/worker02-hardware-configuration.nix
            agenix.nixosModules.default
          ];
          deployment = {
            targetHost = "192.168.0.103";
            targetUser = "nixos";
            tags = [
              "workers"
              "arm"
            ];
            buildOnTarget = true;
          };
        };

        copernico = {
          imports = [
            aphelion.nixosModules.aphelion-agent
            microvm.nixosModules.host
            disko.nixosModules.disko
            agenix.nixosModules.default
            ./hosts/copernico.nix
            ./hosts/copernico-disk.nix
            { hypervisor.logd = microvmLogd; }
          ];
          deployment = {
            targetHost = "192.168.0.19";
            targetUser = "nixos";
            tags = [ "hypervisor" ];
            buildOnTarget = true;
          };
        };

        oci-builder = {
          imports = [
            disko.nixosModules.disko
            agenix.nixosModules.default
            circus.nixosModules.default
            ./hosts/oci-builder.nix
            ./hosts/oci-builder-disk.nix
          ];
          deployment = {
            targetHost = "vulkan.fkouhailabs.net";
            targetUser = "nixos";
            tags = [ "builders" ];
            buildOnTarget = true;
          };
        };
      };

      colmenaHive = colmena.lib.makeHive self.outputs.colmena;

      devShells.x86_64-linux.default =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
        pkgs.mkShell {
          packages = [
            pkgs.colmena
          ];
        };
    };
}
