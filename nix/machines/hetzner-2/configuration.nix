{
  pkgs,
  inputs,
  username,
  ...
}: let
  obsidianVaultsPull = import ../../lib/obsidian-vaults-pull.nix {
    inherit pkgs username;
  };
  piWrapped = import ../../lib/pi-wrapped.nix {inherit pkgs inputs;};
  llmAgentPackages = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};

  serverPackages = [
    llmAgentPackages.codex
    piWrapped
    pkgs.chromium
    pkgs.curl
    pkgs.fd
    pkgs.ffmpeg
    pkgs.gcc
    pkgs.gh
    pkgs.git
    pkgs.gnutar
    pkgs.graphviz
    pkgs.hyperfine
    pkgs.imagemagick
    pkgs.jq
    pkgs.just
    pkgs.nix
    pkgs.nodejs_24
    pkgs.playwright-driver.browsers
    pkgs.playwright-test
    pkgs.pnpm
    pkgs.python314
    pkgs.uv
    pkgs.watchexec
  ];
in {
  imports = [
    ../hetzner/common.nix
    ./hardware.nix
  ];

  environment.systemPackages = serverPackages;

  systemd.services.obsidian-vaults-pull = obsidianVaultsPull.service;
  systemd.timers.obsidian-vaults-pull = obsidianVaultsPull.timer;

  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
    device = "nodev";
  };

  networking.hostName = "nix-4gb-nbg1-2";

  # The tailnet name matches the SSH alias rather than the hostname.
  services.tailscale.extraSetFlags = ["--hostname=hetzner-2"];

  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      stdenv.cc.libc
    ];
  };

  environment.sessionVariables = {
    PNPM_HOME = "/home/${username}/.bin";
    PLAYWRIGHT_BROWSERS_PATH = "${pkgs.playwright-driver.browsers}";
    PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
    PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
  };
}
