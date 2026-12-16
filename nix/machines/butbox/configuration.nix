{
  lib,
  pkgs,
  inputs,
  modulesPath,
  ...
}: {
  imports = [
    (modulesPath + "/virtualisation/amazon-image.nix")
    ../../shared/server.nix
    ./disko.nix
  ];

  # t3.medium (Nitro): UEFI boot, NVMe root volume, ENA networking.
  ec2.efi = true;
  nixpkgs.hostPlatform = "x86_64-linux";

  # Don't let EC2 user-data replace this configuration on boot.
  virtualisation.amazon-init.enable = false;

  # amazon-image.nix allows key-only root logins; keep root locked like the other servers.
  services.openssh.settings.PermitRootLogin = lib.mkForce "no";

  networking.hostName = "butbox";

  # With 4 GB of RAM, a release build of the agent server (one rustc of about 2 GB) next to Chromium and the
  # server filled RAM and the zram swap on 2026-12-16, and the box thrashed until ssh and the agent server
  # stopped answering. Disk swap takes what zram can't hold. The kernel numbers it below zram's priority of
  # 5, so zram fills first.
  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 8 * 1024;
    }
  ];

  time.timeZone = "Europe/Copenhagen";

  environment.systemPackages = [
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-code
  ];

  # Run generic Linux binaries, such as the GitButler CLI from its install script.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      stdenv.cc.libc
    ];
  };
}
