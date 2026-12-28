{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ../modules/common.nix
    ../modules/storage-maintenance.nix
    ../modules/observability
    ../modules/circus/default.nix
  ];

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";

  networking = {
    hostName = "oci-builder";
    networkmanager.enable = lib.mkForce false;
    useNetworkd = true;
    useDHCP = false;
    defaultGateway = lib.mkForce null;
    nameservers = lib.mkForce [ ];
  };

  systemd.network = {
    enable = true;
    networks."10-default" = {
      matchConfig.Name = "e*";
      networkConfig.DHCP = "yes";
    };
  };

  services.resolved.enable = true;

  services = {
    openssh.settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PubkeyAuthentication = true;
      AuthenticationMethods = "publickey";
      MaxAuthTries = 3;
    };

    tailscale = {
      enable = true;
      useRoutingFeatures = "client";
      extraUpFlags = [ "--accept-routes" ];
      authKeyFile = config.age.secrets.tailscale-builder-authkey.path;
    };
  };

  age.secrets = {
    tailscale-builder-authkey.file = ../secrets/tailscale-builder-authkey.age;
  };

  systemd = {
    tmpfiles.rules = [ "d /etc/age 0700 root root -" ];

    services.pq-identity = {
      description = "Generate post-quantum age identity (first boot)";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExists = "!/etc/age/pq-identity";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = [
          "${lib.getExe' pkgs.age "age-keygen"} -pq -o /etc/age/pq-identity"
          "${lib.getExe' pkgs.age "age-keygen"} -y -o /etc/age/pq-identity.pub /etc/age/pq-identity"
        ];
      };
    };
  };

  observability = {
    alloy = {
      enable = true;
      prometheusRemoteWrite = {
        enable = true;
        scrapeTargets = {
          circus.address = "127.0.0.1:3000";
          circus.metricsPath = "/prometheus";
          node.address = "127.0.0.1:9100";
        };
      };
    };
    nodeExporter.enable = true;
  };

  services.prometheus.exporters.node.openFirewall = lib.mkForce false;
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 9100 ];

  services.fail2ban = {
    enable = true;
    jails.sshd.settings = {
      maxretry = 5;
      findtime = "10m";
      bantime = "1h";
    };
  };

  boot = {
    kernelPackages = pkgs.linuxPackages_latest;

    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };

    initrd = {
      availableKernelModules = [
        "virtio_blk"
        "virtio_pci"
        "virtio_scsi"
        "virtio_net"
      ];
      kernelModules = [
        "virtio_pci"
        "virtio_blk"
        "virtio_scsi"
        "nls_cp437"
        "nls_ascii"
      ];
    };

    kernelParams = [ "console=ttyAMA0,115200n8" ];
  };

  environment.systemPackages = with pkgs; [ kexec-tools ];

  system.stateVersion = "24.11";
}
