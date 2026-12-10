# Config

Personal nix configuration.

## Commands

- `just check` - Validate the flake structure
- `just build` - Build the system configuration without activating
- `just switch` - Build and apply changes

## Important

Always run `just check && just build` after making changes to nix files.

When running into configuration issues, never run random commands to try and fix it. Always consider if there is a way to change the nix configuration to make it work.

Never manually copy nix files onto the servers. Use the normal deployment workflow.

Don't open pull requests in this repo. Land a branch with `but merge <branch> --yes`, then `but pull`.

## Sites on the tailnet

Sites at https://<name>.tailbfde08.ts.net aren't part of this config. Publish one with `ax site publish` on a server, such as butbox, and see `ax site --help`. It needs no switch. `ax site list` shows where each site runs and what it serves.

Apps such as stonks (hetzner-1) and games (butbox) run with `ax site publish NAME --command`, from `~/.local/share/NAME`, which holds their data. Each runs `./app/bin/...`, a `nix build --out-link app` of its repo. To update one, rebuild `app` there and run the same `ax site publish` again.
