{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: {
  # Mac-specific SSH: UseKeychain
  programs.ssh.settings."*".UseKeychain = "yes";

  # The Tubecast worker's key has no passphrase, so it works from launchd.
  # On hetzner-1 it can only run the worker's commands. Make a new one with:
  #   ssh-keygen -t ed25519 -N "" -C tubecast-worker -f ~/.ssh/tubecast-worker
  # and put its public key in hetzner-1's configuration.
  programs.ssh.settings."tubecast-worker" = {
    HostName = "46.225.16.43";
    User = "tubecast";
    IdentityFile = "~/.ssh/tubecast-worker";
    IdentitiesOnly = true;
    StrictHostKeyChecking = "yes";
    UserKnownHostsFile = "~/.ssh/known_hosts_hetzner";
  };

  # Mac-specific env vars
  home.sessionVariables = {
    TERMINAL = "ghostty";
    NO_BG_TASKS = 1;
    # The 1Password CLI uses the personal account unless told otherwise.
    OP_ACCOUNT = "my.1password.com";
  };

  # Make user-local executables available in interactive shells and launchd jobs
  home.sessionPath = [
    "${config.home.homeDirectory}/.local/bin"
  ];

  # Pi's system prompt is every .md file in agents/system, sorted by name and
  # joined with a blank line. This reads the working tree at switch time rather
  # than the flake source, because the flake only sees files git tracks, and a
  # new part should be included before it is committed.
  home.activation.piSystemPrompt = lib.hm.dag.entryAfter ["linkGeneration"] ''
    (
      export LC_ALL=C
      parts=("${config.home.homeDirectory}/config/agents/system"/*.md)
      dest="${config.home.homeDirectory}/.pi/agent/SYSTEM.md"
      tmp="$(mktemp)"
      ${pkgs.gawk}/bin/awk 'FNR == 1 && NR != 1 { print "" } { print }' "''${parts[@]}" > "$tmp"
      run mkdir -p "$(dirname "$dest")"
      # Remove first: an older generation linked this path into the repo.
      run rm -f "$dest"
      run mv "$tmp" "$dest"
    )
  '';

  # The Agent app reads ~/.agents. Everything it shares with other agents lives in
  # this repo's agents/ folder, so ~/.agents only has links to it.
  home.file.".agents/SYSTEM.md".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/.pi/agent/SYSTEM.md";
  home.file.".agents/settings.json".source =
    (pkgs.formats.json {}).generate "agents-settings.json" {
      skills = ["${config.home.homeDirectory}/config/agents/skills"];
    };

  # Pi and the Agent app share one list of MCP servers. The app's settings write
  # through the link, so servers added there end up in this repo.
  #
  # Slack's server has no dynamic client registration, so its entry uses the
  # "Pi MCP" app (A0CJJJYAV7G) in the GitButler workspace. That app's redirect URL
  # is http://127.0.0.1:8765/callback, and its user scopes must match `scope`.
  # /usr/local/bin/op comes from programs._1password in configuration.nix.
  home.file.".agents/mcp.json".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/mcp.json";
  home.file.".pi/agent/mcp.json".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/mcp.json";

  # The skills that ship with Ardia, for Codex (~/.agents) and Claude Code. Ardia
  # doesn't update copies behind a link, so run `just update-ardia-skills` after
  # an Ardia update.
  home.file.".agents/skills/ardia".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/skills/ardia";
  home.file.".agents/skills/cua-driver".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/skills/cua-driver";
  home.file.".claude/skills/ardia".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/skills/ardia";
  home.file.".claude/skills/cua-driver".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/config/agents/skills/cua-driver";

  home.file."Library/Application Support/gitbutler/programs.json".source =
    (pkgs.formats.json {}).generate
    "gitbutler-programs.json"
    (import ./gitbutler-programs.nix);

  # A locally patched cargo that garbage collects target directories. A dangling
  # link (it isn't built) is skipped by PATH lookup, which finds the flake's cargo.
  home.file.".local/share/patched-cargo/bin/cargo".source =
    config.lib.file.mkOutOfStoreSymlink
    "${config.home.homeDirectory}/code/cargo/target/release/cargo";

  # How long the patched cargo keeps build artifacts that no build has used,
  # and shared builds, which clone the units of a build from other target dirs
  # that built them, see ~/code/cargo/FORK.md. Stock cargo ignores both.
  home.file.".cargo/config.toml".text = ''
    [cache.target-clean]
    max-age = "4 days"

    [shared-builds]
    clone-units = true
    stats-log = "${config.home.homeDirectory}/.cargo/target-gc/shared-builds.jsonl"
  '';

  # Use the patched cargo in these projects, and in everything below them such
  # as worktrees, without changing the repos. `use flake` prepends the dev shell
  # to PATH, so the patched cargo has to be added after it, hence the wrapper.
  programs.direnv.stdlib = let
    patchedCargoDirs = [
      "code/gitbutler/gitbutler-git"
      ".gitbutler-worktrees/gitbutler-git"
      "code/foreverapp"
      ".forever-worktrees/foreverapp"
      "code/yet-another-slob-multiplexer"
      "code/agent"
      ".agent-worktrees/agent"
      ".agent-dev-worktrees/agent"
      "code/pi-durable-rust"
      "code/pi-durable-rust-slots"
      "code/gitbutler/hasi"
      ".agent-worktrees/hasi"
      ".agent-dev-worktrees/hasi"
      "code/dnd-next"
      ".gitbutler-worktrees/dnd-next"
      # The fork itself. If a change breaks it, delete target/release/cargo
      # and the flake's cargo takes over.
      "code/cargo"
    ];
    patterns =
      lib.concatMapStringsSep " | "
      (dir: ''"${config.home.homeDirectory}/${dir}/"*'')
      patchedCargoDirs;
  in ''
    if declare -F use_flake >/dev/null; then
      eval "_patched_cargo_$(declare -f use_flake)"

      use_flake() {
        _patched_cargo_use_flake "$@" || return

        case "$PWD/" in
          ${patterns})
            PATH_add "${config.home.homeDirectory}/.local/share/patched-cargo/bin"
            ;;
        esac
      }
    fi
  '';

  # Records the size of every target dir once an hour, so that the Target GC
  # app's charts have history while the app isn't open. The app is built from
  # ~/code/cargo/target-gc-app and installed with `just install`.
  launchd.agents.target-gc-snapshot = {
    enable = true;
    config = {
      Label = "com.davidpdrsn.targetgc.snapshot";
      ProgramArguments = ["/Applications/Target GC.app/Contents/MacOS/TargetGC" "--snapshot"];
      StartInterval = 3600;
      RunAtLoad = true;
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/target-gc-snapshot.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/target-gc-snapshot.err.log";
    };
  };

  # Downloads the videos queued on https://tubecast.davidpdrsn.com and
  # uploads their audio. It runs here because YouTube blocks downloads from
  # datacenter IPs. Jobs wait on the server while the Mac sleeps.
  launchd.agents.tubecast-worker = {
    enable = true;
    config = {
      Label = "com.davidpdrsn.tubecast-worker";
      ProgramArguments = [
        "${inputs.tubecast.packages.${pkgs.stdenv.hostPlatform.system}.worker}/bin/tubecast-worker"
        "-ssh-destination"
        "tubecast-worker"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/tubecast-worker.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/tubecast-worker.log";
    };
  };

  # Mac-specific shell aliases
  programs.fish.shellAliases = {
    o = "open .";
  };

  # Mac-specific activation
  home.activation.createMacFolders = ''
    mkdir -p ~/Desktop/screenshots
    mkdir -p ~/code/dev-tools
    mkdir -p ~/Library/Logs
  '';

  # The ssh-agent starts empty after a restart, and ssh with BatchMode, as agents
  # run it, can't ask for a passphrase. So at login this loads every key whose
  # passphrase is in the login keychain. Store a key's passphrase there once with
  # Apple's ssh-add, which asks for it:
  #   /usr/bin/ssh-add --apple-use-keychain ~/.ssh/servers ~/.ssh/id_ed25519
  launchd.agents.ssh-add-keychain = {
    enable = true;
    config = {
      Label = "com.davidpdrsn.ssh-add-keychain";
      ProgramArguments = ["/usr/bin/ssh-add" "--apple-load-keychain"];
      RunAtLoad = true;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/ssh-add-keychain.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/ssh-add-keychain.err.log";
    };
  };

  launchd.agents.obsidian-auto-commit-push = {
    enable = true;
    config = {
      Label = "com.davidpdrsn.obsidian-auto-commit-push";
      ProgramArguments = [
        "/run/current-system/sw/bin/bash"
        "${config.home.homeDirectory}/config/scripts/obsidian-auto-commit-push"
      ];
      StartCalendarInterval = [
        {Minute = 0;}
        {Minute = 30;}
      ];
      RunAtLoad = true;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/obsidian-auto-commit-push.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/obsidian-auto-commit-push.err.log";
    };
  };

  programs.btop = {
    enable = true;
    # btop is installed in the system package set.
    package = null;
    settings.color_theme = "catppuccin_mocha";
  };

  xdg.configFile."btop/themes/catppuccin_mocha.theme".source = let
    theme = pkgs.catppuccin.override {
      variant = "mocha";
      themeList = ["btop"];
    };
  in "${theme}/btop/catppuccin_mocha.theme";

  programs.lazygit = {
    enable = true;
    settings = {
      # https://github.com/catppuccin/lazygit
      gui.theme = {
        activeBorderColor = ["#89b4fa" "bold"];
        inactiveBorderColor = ["#a6adc8"];
        optionsTextColor = ["#89b4fa"];
        selectedLineBgColor = ["#313244"];
        cherryPickedCommitBgColor = ["#45475a"];
        cherryPickedCommitFgColor = ["#89b4fa"];
        unstagedChangesColor = ["#f38ba8"];
        defaultFgColor = ["#cdd6f4"];
        searchingActiveBorderColor = ["#f9e2af"];
      };
    };
  };
}
