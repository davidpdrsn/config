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

## Sites on the tailnet

Sites at https://<name>.tailbfde08.ts.net aren't part of this config. Publish one with `ax site publish` on a server, such as butbox, and see `ax site --help`. It needs no switch. An app that has to keep running, such as stonks or games, gets a systemd user service in its machine's `home.nix`, and `ax site publish NAME --port PORT` puts it on the tailnet.
