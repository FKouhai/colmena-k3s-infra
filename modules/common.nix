{
  config,
  lib,
  pkgs,
  ...
}:

{
  # Post-quantum migration (transition): try the classic host key first,
  # then the PQ identity. Old path stays until the final cutover, when
  # secrets become PQ-only and this list can drop the first entry.
  age.identityPaths = [
    "/etc/ssh/ssh_host_ed25519_key"
    "/etc/age/pq-identity"
  ];

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "nixos"
    ];
  };
  networking = {
    networkmanager = {
      enable = true;
      unmanaged = [
        "interface-name:cilium*"
        "interface-name:lxc*"
      ];
    };

    dhcpcd.denyInterfaces = [
      "lxc*"
      "cilium*"
    ];

    defaultGateway = "192.168.0.1";
    nameservers = [ "192.168.0.2" ];
    enableIPv6 = false;
    wireguard.enable = true;

    firewall = {
      trustedInterfaces = [
        "cilium_host"
        "cilium_net"
        "lxc+"
      ];
      allowedTCPPorts = [
        80 # HTTP ingress
        443 # HTTPS ingress
        4240 # Cilium health checks
        4244 # Hubble
        5001 # k3s' embedded Spegel
        6443 # k3s supervisor; k8s API
        7946 # MetalLB
        9100 # Prometheus Node Exporter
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

  services = {
    xserver.enable = false;
    printing.enable = false;

    openssh = {
      enable = true;
      openFirewall = true;
      settings = {
        AllowUsers = [ "nixos" ];
        PermitRootLogin = "no";
      };
    };
  };

  users.users.nixos = {
    isNormalUser = true;
    openssh.authorizedKeys.keys = [
      "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBKu3fE8NcO2Gq0YHmxbVq8EDurGixJbv81KA+InsFKCJ6WczozZUWue202/Ri2DZNXFp1gx2aX8mhjbdmK7jvKM= franky@frarch"
      "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0LWVkMjU1MTkAAAVAs09jXu4ad8fGLMmVRAQbgIFmyKSJDYn7CL1nlrjQ6dZzaF7gUi0EP4vdxMC8QCmHoI/4IyFRb2VBvQXiBba+gas945xx+M1UxgAmfFL+7kIzmFprSChDrVeQ9tF75HwTkz3YxtiSH3uLRdgOxk7OT8pyLrcBGJiYNkN+bw4IiY0Y1AZ4/A/eFj//8JweaijLMUPsWyAzUg+S3X4suwKxaDqBi81lZS3ps7KvmNaMgp/ES802+JmT3kPVvmUx1dK3SOMjhHlAWPAnRgBUv6/RkPS7L349dy060/tUS6R+Bbrr7BTGn3nEShRTVblHi44yRnsWAChSvA+wwvmPPE7R+T8rovzpTMbKmKfajUBZ+q7pC1dDWBXmfaHk4va9XHVlNqlFXsrL2cZpyGjswQS8RH4ixwa4oI0+/gO/vqf4Wm27JZv1eZoyQofoO+H8fLnqZPzzWTMKJ7+gBv5LHgrnRnGbwH9aAEbBQUwmbLFNEt2+mgk041zvCr5vSgwS5kdbYDAtChCmpjURCb2uWcXSc2m7mVR2+eum6m/M1wgGSjhXodSVQktN5PsSuG/+yej8NcKrcr1fvzZHtJge1vegwc1aAu+XOfOjvz5lwCUWEn56yWh1UHwYHBucyqWKSOveunaYWJ198j+QnhpncoIC5o/6VTvws2f2aS8jp2uVU7rUy4AZlUKkTx0QbTcgJgm8CUf8nlW28HOMW6OFAN8wAaY/YnNGgExaa2dResYyoXbNkJ3bkH+ZRnAUXhgH27uFKK91yoAuLq796Tr/VnO3QkcvdGoN33AgJ83PAQda67CQaaXaVXGEpLI6BiZIajePJxBotGeAT/Jfg6soVfzcGBUNKixjKoz1dEtTzpRQIgEvMjl446Lppcxg2+DE8BgE10TYNixfLnlqyxReX5kXjed2QzzYyD6cV3hs0lfYtGF4s+ue2PwkW0Y102SNt8J1BPndTFPHwV+1x1w8Afkukda5whrzH02ahhoetUsYo2OKlwJhJ4ww1tvARLV8F60tOuzUkBRNBcsoyxajkhIeH/mX/WgEmtKb9rxkj9i1Mf9RpQThQLHWCNLtqx104FPpg7me6XqTnfpV1ER+zXW6QA5T8l0ml/iIt5EOw8y5w0eYHy62ulvGJTrjpqhKuIKgpRsgLhNzjJ6FsP+Y+17GnB+aEkG6JySPnRgaSHWIOQ2/DZQEV4Sr/fiyNia2dNNR/NiKlIyxbnZ7phMJnPae2Ot+EAQm7C54jEI44ks4iwQUDPPVNFcfs91GjAjZ2vQDqcv6ZO6vOZ8oqLjzbe3LieTgHJozlmsyVmrtpUkAg+/BQWwSg1N9yOMu9qPG1lNgkGGPTyM/Uv46f/p0ndVnV2+0AdAyLaD07+NNrToz99BOyEDkqfex15eFOtaMuPvByOZ9j6hdhdrfPcizeJXijs0iAx6drAxKAFG4qrsJkEcaN0Bhh6OJ9K46dmPi6uGZsyVLrXKcMCwQvFwod9tyCm8jspYNJbFUfVnEjSwpqiVaPN8tZu+8pOKe6jXGmEfobFwRWYadBea9KSZxIeNI4RuHPEegBv9p2aR6QDIjTvrvcd807P2dpqL2aoCfBAdYJG068IsijBU+ZN1psP53IjDD32kruy07D+ch5StKrvB1mIHreLc6gjTGzq66AiF9B1vON2zulrTY1ghYUmNTJmDRUlVt82uaQZ6+NYmaUp4gYjWugZgeOjAAQ/kJyAU/e9A4L886WoFu8CwmpDPAocsPycY8QYcMIXDs/TsYfKjacKwmpb/8DSQBu/6nE98+ franky@kraken"
    ];
    extraGroups = [ "wheel" ];
  };
  # https://docs.cilium.io/en/stable/security/network/encryption-wireguard/

  security.sudo.wheelNeedsPassword = false;

  environment.systemPackages = with pkgs; [
    vim
    curl
    git
    python3
    wget
    nfs-utils
  ];

  boot = {
    initrd = {
      supportedFilesystems = [ "nfs" ];
      kernelModules = [ "nfs" ];
    };
    kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.ipv4.conf.all.rp_filter" = 0;
      "net.ipv4.conf.default.rp_filter" = 0;
      "net.bridge.bridge-nf-call-iptables" = 1;
      "net.bridge.bridge-nf-call-ip6tables" = 1;
      "kernel.panic" = 10; # auto-reboot on kernel panic
      "kernel.panic_on_oops" = 1; # important for RPis especially
    };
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
  };

}
