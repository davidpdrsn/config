# Config

Personal nix configuration.

## Commands

- `just check` - Validate the flake structure
- `just build` - Build the system configuration without activating
- `just switch` - Build and apply changes. It needs no password.

## Important

When running into configuration issues, never run random commands to try and fix it. Always consider if there is a way to change the nix configuration to make it work.

Never manually copy nix files onto the servers. Use the normal deployment workflow.

Never use GitButler (`but`) in this repo, even though `.git/gitbutler` exists. Commit to `main` with plain `git` and push it. Never create pull requests.
