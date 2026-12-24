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
  config = lib.mkIf cfg.enable {
    age.secrets.cluster-token = {
      file = ../../secrets/cluster-token.age;
      path = "/etc/rancher/k3s/token";
      owner = "root";
      mode = "0400";
    };

    services.k3s = {
      package = pkgs.k3s;
      enable = true;
      tokenFile = config.age.secrets.cluster-token.path;
    };

    # Networking/kernel requirements for k3s + Cilium (moved from common.nix;
    # only k3s nodes need these — e.g. reviewer/copernico must not inherit them)
    networking = {
      networkmanager.unmanaged = [ "interface-name:cilium*" ];

      firewall = {
        trustedInterfaces = [
          "cilium_host"
          "cilium_net"
        ];
        allowedTCPPorts = [
          80 # HTTP ingress
          443 # HTTPS ingress
          4240 # Cilium health checks
          4244 # Hubble
          5001 # k3s' embedded Spegel
          6443 # k3s supervisor; k8s API
          7946 # MetalLB
          2112 # Tetragon agent metrics
          9962 # cilium-agent metrics
          9963 # cilium-operator metrics
          10250 # kubelet metrics
          2379
          2380
        ];
        allowedUDPPorts = [
          8472 # Cilium VXLAN
          51871 # Cilium WireGuard
        ];

        # Reverse-path filtering is discouraged by Cilium.
        # cilium-1.15.2/pkg/datapath/loader/base.go:365
        checkReversePath = false;
      };
    };

    boot = {
      kernelParams = [
        "cgroup_enable=cpuset"
        "cgroup_memory=1"
        "cgroup_enable=memory"
        "systemd.unified_cgroup_hierarchy=1"
      ];
      kernelModules = [
        "ip_tables"
        "iptable_nat"
        "iptable_mangle"
        "iptable_raw"
        "iptable_filter"
        "xt_socket"
        "br_netfilter"
        "overlay"
      ];
      kernel.sysctl = {
        "net.ipv4.conf.all.rp_filter" = 0;
        "net.ipv4.conf.default.rp_filter" = 0;
        "net.bridge.bridge-nf-call-iptables" = 1;
        "net.bridge.bridge-nf-call-ip6tables" = 1;
      };
    };
  };
}
