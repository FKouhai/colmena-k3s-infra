{
  config,
  lib,
  pkgs,
  ...
}:

{
  age.identityPaths = lib.mkForce [
    "/var/lib/ssh/ssh_host_ed25519_key"
    "/var/lib/age/pq-identity"
  ];

  services.openssh.hostKeys = [
    {
      path = "/var/lib/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
    {
      path = "/var/lib/ssh/ssh_host_rsa_key";
      type = "rsa";
      bits = 4096;
    }
  ];

  systemd = {
    tmpfiles.rules = [
      "d /var/lib/ssh 0700 root root -"
      "d /var/lib/age 0700 root root -"
    ];

    services.sshd = {
      after = [ "var.mount" ];
      wants = [ "var.mount" ];
    };
  };

}
