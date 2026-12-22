# Default: show recipe picker
default:
    @just --list --unsorted | tail -n +2 | awk '{print $1}' | grep -v '^default$' | fzf --no-sort | xargs -r just || true

# Build and apply changes (passwordless sudo, see security.sudo in the machine configs)
switch:
    #!/usr/bin/env bash
    if [ "$(uname)" = "Darwin" ]; then
        sudo -H /run/current-system/sw/bin/darwin-rebuild switch --flake '.#macos'
    else
        sudo nixos-rebuild switch --flake ".#$(hostname)"
    fi

# Activate config locally and on both Hetzner servers
switch-all:
    ./scripts/switch-all

# Build the system configuration without activating (no sudo required)
build:
    #!/usr/bin/env bash
    if [ "$(uname)" = "Darwin" ]; then
        nix run '.#darwin-rebuild' -- build --flake '.#macos'
    else
        nixos-rebuild build --flake ".#$(hostname)"
    fi

# Build CI NixOS targets explicitly
ci-build:
    nix build .#nixosConfigurations.nix-4gb-nbg1-1.config.system.build.toplevel
    nix build .#nixosConfigurations.nix-4gb-nbg1-2.config.system.build.toplevel
    nix build .#nixosConfigurations.butbox.config.system.build.toplevel

# Validate the flake structure
check:
    nix flake check --all-systems --no-build

# Install local Pi extension dependencies
install:
    bun install --cwd pi

# Copy the skills that ship with the installed Ardia into agents/skills
update-ardia-skills:
    ./scripts/update-ardia-skills

# Update a flake input (interactive picker)
update:
    ./scripts/nix-update-input

# Compare available updates
compare-updates:
    ./scripts/nix-compare-updates

# Clone personal dev tool repos
clone-dev-tools:
    ./scripts/clone-dev-tools

# Regenerate clone script from local dev-tools repos
update-clone-dev-tools:
    ./scripts/update-clone-dev-tools

# SSH into Hetzner VPS 2
ssh:
    ssh hetzner-2

# Deploy latest config to VPS 1
switch-vps-1:
    ./scripts/deploy-vps 1

# Deploy latest config to VPS 2
switch-vps-2:
    ./scripts/deploy-vps 2

# Deploy latest config to butbox
switch-butbox:
    ./scripts/deploy-vps butbox

# Copy the Tailscale OAuth client's secret from 1Password to a server, so it joins the tailnet tagged tag:server
tailscale-auth-key host:
    #!/usr/bin/env bash
    set -euo pipefail
    op read --account my.1password.com "op://Personal/Tailscale OAuth client/credential" \
      | ssh "{{host}}" 'umask 077; mkdir -p ~/.config/tailscale; cat > ~/.config/tailscale/auth-key'
    echo "wrote ~/.config/tailscale/auth-key on {{host}}. It joins at the next boot, or after 'sudo systemctl restart tailscaled-autoconnect'."

# Run Nix garbage collection locally and on both VPSes in parallel
gc:
    #!/usr/bin/env bash
    set -euo pipefail

    gc_cmd="set -euo pipefail; if sudo -n true >/dev/null 2>&1; then sudo nix-collect-garbage -d; else nix-collect-garbage -d; fi; nix store gc || true; df -h /nix /"

    source ./scripts/lib/parallel-tasks.sh

    start_task "local" bash -lc "$gc_cmd"
    start_task "vps-1" ssh hetzner-1 "bash -lc '$gc_cmd'"
    start_task "vps-2" ssh hetzner-2 "bash -lc '$gc_cmd'"

    wait_for_tasks

# Deploy the pinned D&D version: build on VPS 2, copy to VPS 1, and restart
deploy-dnd-pinned:
    ./scripts/deploy-dnd

# Update D&D to latest, commit and land the lock file, then deploy
update-and-deploy-dnd:
    nix flake update "dnd-character-sheet" --no-warn-dirty
    /Users/davidpdrsn/code/gitbutler/gitbutler-git/target/release/but commit flake.lock -b update-dnd -m 'update dnd'
    /Users/davidpdrsn/code/gitbutler/gitbutler-git/target/release/but land update-dnd --yes
    just deploy-dnd-pinned
