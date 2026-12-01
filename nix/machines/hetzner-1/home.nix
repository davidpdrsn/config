{
  lib,
  pkgs,
  inputs,
  ...
}: {
  # Stonks, published on the tailnet with `ax site publish stonks --port 7418`.
  # Reads stonks.toml, instruments.toml and the Nordnet export from its working
  # directory. Copy them there yourself; they stay out of git. Lingering starts
  # it at boot.
  systemd.user.services.stonks = {
    Unit.Description = "Stonks";
    Service = {
      ExecStart = lib.getExe inputs.stonks.packages.${pkgs.stdenv.hostPlatform.system}.default;
      WorkingDirectory = "%h/.local/share/tailnet-sites/stonks";
      Environment = ["PORT=7418"];
      Restart = "always";
      RestartSec = 5;
    };
    Install.WantedBy = ["default.target"];
  };

  nix.gc.options = lib.mkForce "--delete-older-than 3d";

  home.sessionPath = ["/home/davidpdrsn/.local/bin"];

  home.sessionVariables = {
    CARGO_TARGET_DIR = "/home/davidpdrsn/.rust-shared-target";
  };

  programs.ssh.settings = {
    "github.com" = {
      User = "git";
      IdentityFile = "~/.ssh/github";
      IdentitiesOnly = true;
      AddKeysToAgent = "yes";
    };

    "hetzner-2" = {
      IdentityFile = lib.mkForce "~/.ssh/hetzner-to-hetzner-2";
      IdentitiesOnly = lib.mkForce true;
    };
  };

  services.ssh-agent.enable = true;
}
