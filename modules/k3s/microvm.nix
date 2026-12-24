{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.cluster.k3s;
in
{
  # k3s-specific microVM guest wiring. Auto-detected: only active when the
  # microvm module is present in this host's config (hasAttr avoids touching
  # config.microvm.* on metal hosts where that option doesn't exist).
  config = lib.mkIf (cfg.enable && builtins.hasAttr "microvm" config) {
    # Bind-mount a persistent directory over /etc/rancher/node so the k3s node
    # password survives reboots. /etc is ephemeral in microvms; without this the
    # password is regenerated each boot and the server rejects the node.
    systemd.services.k3s-node-passwd-mount = {
      description = "Mount persistent k3s node password directory";
      before = [ "k3s.service" ];
      wantedBy = [ "k3s.service" ];
      wants = [ "var.mount" ];
      requires = [ "var.mount" ];
      after = [
        "local-fs.target"
        "var.mount"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart =
          let
            script = pkgs.writeShellScript "k3s-mount-node-passwd" ''
              mkdir -p /var/lib/rancher-node /etc/rancher/node
              chmod 700 /var/lib/rancher-node
              if ! ${pkgs.util-linux}/bin/mountpoint -q /etc/rancher/node; then
                ${pkgs.util-linux}/bin/mount --bind /var/lib/rancher-node /etc/rancher/node
              fi
            '';
          in
          "+${script}";
        ExecStop = "+${pkgs.util-linux}/bin/umount /etc/rancher/node";
      };
    };

    systemd.services.k3s = {
      after = [
        "network-online.target"
        "var.mount"
        "k3s-node-passwd-mount.service"
      ];
      wants = [ "network-online.target" ];
      requires = [
        "var.mount"
        "k3s-node-passwd-mount.service"
      ];
    };
  };
}
