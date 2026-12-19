{
  pkgs,
  inputs,
  ...
}: let
  masApps = {
    "DaisyDisk" = 411643860;
    "Fantastical" = 975937182;
    "Photomator" = 1444636541;
    "Unforgetful" = 6785630295;
    "Xcode" = 497799835;
  };
in {
  imports = [
    ../../shared/packages.nix
  ];

  # Mac-only system packages.
  # Shared packages come from ../../shared/packages.nix.
  # To make a shared package mac-only, move it here from shared/packages.nix.
  environment.systemPackages = with pkgs; let
    opWrapped = import ../../lib/op-wrapper.nix {inherit pkgs;};
    llmAgentPackages = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
    piMsg = pkgs.callPackage ./packages/pi-msg.nix {};
    gitButlerPiMsg = pkgs.callPackage ./packages/gitbutler-pi-msg.nix {inherit piMsg;};
    gitButlerNvimRemote = pkgs.callPackage ./packages/gitbutler-nvim-remote.nix {};
    webScreenshot = pkgs.callPackage ./packages/web-screenshot.nix {};
    tuiRecord = pkgs.callPackage ./packages/tui-record.nix {};
    piWrapped = import ../../lib/pi-wrapped.nix {inherit pkgs inputs;};
    flarectl = opWrapped {
      name = "flarectl";
      env = {
        CF_API_TOKEN = "op://Personal/Cloudflare API key/credential";
      };
      command = pkgs.flarectl;
    };

    but = pkgs.writeShellScriptBin "but" ''
      exec /Users/davidpdrsn/code/gitbutler/gitbutler-git/target/release/but "$@"
    '';
  in
    [
      mas
      nxv
      resvg
      piMsg
      gitButlerPiMsg
      gitButlerNvimRemote
      webScreenshot
      tuiRecord
      ffmpeg
      imagemagick
      yt-dlp
      graphviz
      flarectl
      but
      btop
      chafa
    ]
    ++ [
      llmAgentPackages.codex
      llmAgentPackages.claude-code
      piWrapped
    ];

  fonts.packages = with pkgs; [
    nerd-fonts.iosevka
  ];

  homebrew = {
    enable = true;
    taps = [
      "homebrew/cask"
    ];
    brews = [
      # install things with nixpkgs if at all possible!
    ];

    casks = [
      "1password"
      "deckset"
      "discord"
      "ghostty"
      "keyboard-maestro"
      "keymapp"
      "obs"
      "obsidian"
      "raycast"
      "signal"
      "spotify"
      "steam"
      "vlc"
      "keycastr"
      "poedit"
      "linearmouse"
      "tuple"
      "zoom"
      "slack"
      "cameracontroller"
    ];

    inherit masApps;

    # mas needs root to install or upgrade an app, and `just switch` can't
    # type a password, so brew bundle skips these apps. The App Store's own
    # automatic updates keep them current. A missing one needs `mas install`.
    onActivation.extraEnv.HOMEBREW_BUNDLE_MAS_SKIP =
      builtins.concatStringsSep " " (map toString (builtins.attrValues masApps));

    onActivation.cleanup = "zap";
    onActivation.autoUpdate = true;
    onActivation.upgrade = true;
  };
}
