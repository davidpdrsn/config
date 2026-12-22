{config, inputs, lib, pkgs, ...}: let
  pi = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi;
in {
  programs."pi-agent" = {
    enable = true;
    keybindings = {
      "tui.select.up" = ["up" "ctrl+p"];
      "tui.select.down" = ["down" "ctrl+n"];
      "tui.editor.historyPrevious" = "ctrl+p";
      "tui.editor.historyNext" = "ctrl+n";
      # Reserve Ctrl+P/N for history and list navigation.
      "app.model.cycleForward" = [];
      "app.session.togglePath" = [];
      "app.session.toggleNamedFilter" = [];
      "app.models.toggleProvider" = [];
      # Reserve Ctrl+R for the prompt-history extension.
      "app.session.rename" = [];
    };
    settings = {
      lastChangelogVersion = pi.version;
      collapseChangelog = true;
      defaultTools = ["+codemode"];
      defaultProvider = "anthropic";
      defaultModel = "claude-opus-5-5";
      defaultThinkingLevel = "high";
      hideThinkingBlock = true;
      enabledModels = [
        "openai-codex/*"
        "anthropic/*"
      ];
      images = {
        blockImages = false;
      };
      warnings = {
        anthropicExtraUsage = false;
      };
      transport = "websocket";
      tuiMode = "fullscreen";
      terminal = {
        showTerminalProgress = true;
      };
      # Light theme first, dark theme second. Pi picks one from the
      # terminal's background and switches when the terminal changes.
      theme = "catppuccin-latte-contrast/catppuccin-mocha-contrast";
      packages = [
        "${config.home.homeDirectory}/config/pi"
      ];
      skills = [
        "${config.home.homeDirectory}/config/agents/skills"
      ];
    };
    # agents/mcp.json holds the servers of every agent. The Mac links to it (see
    # macbook-pro/home.nix). The Linux machines can't run Ardia or read Slack's
    # secret from 1Password, so they leave those two out.
    # Sign in once with `pi mcp login <name>`.
    mcpServers = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
      removeAttrs (lib.importJSON ../../agents/mcp.json).mcpServers ["ardia" "slack"]
    );
  };
}
