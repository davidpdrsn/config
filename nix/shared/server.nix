{
  lib,
  pkgs,
  inputs,
  username,
  ...
}: {
  imports = [
    ./common.nix
    ./packages.nix
  ];

  # The Mac builds ax from its checkout instead, with `just install` in ~/code/ax.
  environment.systemPackages = [
    inputs.ax.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIlDnL40PQbOKkpZXL77p+ub12HFEDMB6BwFToQ2UHMw david.pdrsn@gmail.com"
  ];

  programs.fish.enable = true;
  programs.fish.shellInit = ''
    if not contains /run/wrappers/bin $PATH
      set -gx PATH /run/wrappers/bin $PATH
    end
  '';

  users.users.${username} = {
    isNormalUser = true;
    extraGroups = lib.mkDefault ["wheel"];
    homeMode = "700";
    linger = true;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIlDnL40PQbOKkpZXL77p+ub12HFEDMB6BwFToQ2UHMw david.pdrsn@gmail.com"
    ];
    shell = pkgs.fish;
  };

  environment.extraInit = ''
    export PATH="/run/wrappers/bin:$PATH"
  '';

  services.openssh.enable = true;
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
    PermitRootLogin = "no";
  };

  # System-wide SSH config for root/system services (e.g. nix-daemon fetching private flakes).
  programs.ssh = {
    knownHosts = {
      github-ed25519 = {
        hostNames = ["github.com"];
        publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
      };
      github-rsa = {
        hostNames = ["github.com"];
        publicKey = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";
      };
      github-ecdsa = {
        hostNames = ["github.com"];
        publicKey = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBEmKSENjQEezOmxkZMy7opKgwFB9nkt5YRrYMjNuG5N87uRgg6CLrbo5wAdT/y6v0mKV0U2w0WZ2YB/++Tpockg=";
      };
    };

    extraConfig = ''
      Host github.com
        User git
        IdentitiesOnly yes
        IdentityFile /home/${username}/.ssh/github-deploy
        StrictHostKeyChecking yes
    '';
  };

  services.fail2ban.enable = true;

  # Servers join tagged tag:server, so their keys don't expire and they can
  # host the tailnet-sites services. A server joins by itself once
  # `just tailscale-auth-key <host>` has copied the OAuth client's secret to it,
  # at the next boot or `sudo systemctl restart tailscaled-autoconnect`. As the
  # operator, ${username} runs tailscale commands without sudo, including
  # `tailscale serve`. openFirewall opens tailscaled's UDP port, so peers can
  # connect directly instead of through a relay.
  services.tailscale = {
    enable = true;
    openFirewall = true;
    authKeyFile = "/home/${username}/.config/tailscale/auth-key";
    # Keys from an OAuth client are ephemeral unless told otherwise.
    authKeyParameters = {
      ephemeral = false;
      preauthorized = true;
    };
    extraUpFlags = ["--advertise-tags=tag:server"];
    extraSetFlags = ["--operator=${username}"];
  };

  # tailscaled-set is a oneshot that exits, and a switch doesn't restart
  # inactive units, so it applied changed flags only at the next boot. Staying
  # active makes a switch restart it when its flags change. A switch starts
  # what active targets want, so multi-user.target starts it if it isn't
  # active. Home Manager's tailnet-sites sync runs `tailscale serve` as the
  # operator, so it waits for the flags.
  systemd.services.tailscaled-set = {
    serviceConfig.RemainAfterExit = true;
    wantedBy = ["multi-user.target"];
  };
  systemd.services."home-manager-${username}".after = ["tailscaled-set.service"];

  # tailscaled opens /dev/net/tun, which only exists once the tun module is
  # loaded. The switch that added Tailscale to hetzner-1 didn't load it, and
  # tailscaled failed to start.
  boot.kernelModules = ["tun"];

  # Keep only one week of persistent systemd journal logs.
  services.journald.settings.Journal.MaxRetentionSec = "7day";

  security.sudo.extraRules = [
    {
      users = [username];
      commands = [
        {
          command = "/run/current-system/sw/bin/nixos-rebuild";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];

  networking.firewall = {
    enable = true;
    allowedTCPPorts = lib.mkDefault [22];
  };

  zramSwap.enable = true;

  nix = {
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
    settings = {
      max-jobs = lib.mkForce 1;
      cores = lib.mkForce 1;
      min-free = 2 * 1024 * 1024 * 1024;
      max-free = 5 * 1024 * 1024 * 1024;
    };
  };

  system.stateVersion = "25.05";
}
