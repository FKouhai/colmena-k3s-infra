{
  services.circus.settings.declarative.projects = [
    {
      name = "frostvim";
      repository_url = "https://github.com/FKouhai/frostvim";
      jobsets = [
        {
          name = "packages";
          nix_expression = "packages";
          enabled = true;
          flake_mode = true;
          trigger_mode = "source_change";
          branch_pattern = "*";
          only_build_latest = true;
          systems = [
            "aarch64-linux"
            "x86_64-linux"
          ];
        }
      ];
    }
  ];
}
