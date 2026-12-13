# Config

Personal nix configuration.

## Commands

- `just check` - Validate the flake structure
- `just build` - Build the system configuration without activating
- `just switch` - Build and apply changes. It needs no password.

## Important

When running into configuration issues, never run random commands to try and fix it. Always consider if there is a way to change the nix configuration to make it work.

Never manually copy nix files onto the servers. Use the normal deployment workflow.

Never create pull requests to merge. Use `but merge`.
