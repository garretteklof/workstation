# Workstation

One Mise checkout for Rashard and Rashan (Apple Silicon macOS) and Firebat (Fedora x86-64). Mise owns packages, tools, dotfiles, directories and clone declarations. Git owns the repositories; GitButler is a tool, not a provisioning backend. Bun and strict TypeScript verify the actual Mise behavior; there is no provisioning loader or Python implementation. Python itself remains a development tool from the old config.

## Preview and apply

Install [Mise 2026.12.6 or later](https://mise.jdx.dev/installing-mise.html) before bootstrap using the official standalone installer on all three machines. Mise itself is not managed through Homebrew or DNF. Install or update the standalone binary with `curl -fsSL https://mise.run | sh` and ensure `~/.local/bin` is on your `PATH`. When migrating from Homebrew Mise on macOS, verify `~/.local/bin/mise --version` before running `brew uninstall mise`, then start a new shell and run `mise reshim` and `mise doctor`. Existing Mise configuration and installed tools are retained. Mise’s native `brew`/`brew-cask` managers do not require the Homebrew CLI. Put this checkout at `~/💻dev/🔬homelab/workstation`. Run commands from the checkout so Mise reads its `.miserc.toml`. On macOS, have the Xcode Command Line Tools available. Provision GitHub credentials and known-host trust independently before cloning private repositories.

```sh
cd ~/💻dev/🔬homelab/workstation
mise trust                         # review the checkout first
mise -E firebat bootstrap --dry-run # on the Macs: rashard or rashan
mise -E firebat bootstrap status
```

The dry run makes no configuration changes. After reviewing it and completing the cutover checklist below, use `mise -E <host> bootstrap --skip repos` for the initial machine setup where the existing Git trees are synchronized. For a fresh checkout tree, review `mise -E <host> bootstrap repos apply --dry-run` before running `repos apply` separately. Do not use `--update` on synced repositories by default: it can fast-forward them. No branches are pinned; plain `repos apply` leaves an existing matching checkout at its current commit and refuses dirty checkouts. A dirty or wrong-origin checkout can stop the entire repos phase before any clone. `--skip-dirty` skips dirty ones, not origin conflicts.

### Existing machines: before the first live apply

- Back up `.zshrc`, the Mise global config, Starship config, SSH config and Hammerspoon config. Preserve any local extras outside Git. Bootstrap is not transactional: earlier changes remain after a later refusal. Before applying, move conflicting regular `.zshrc` and Starship files aside, and move the old shared Mise `config.toml` symlink aside so it cannot keep loading the legacy source. Preserve a regular local Mise config if it contains your own settings. Do not use `--force-dotfiles` as a shortcut.
- On the Macs, retire the old `local.env.homebrew-sync` LaunchAgent before switching package owners. No bootstrap command here installs, unloads, or deletes that agent. Leave the old source intact for rollback.
- Make `~/.ssh/config` a regular file if it is still the old symlink. Keep local rules, but do not duplicate the shared host entries. Mise appends an Include block that resets the match to `Host *`, then loads the shared aliases. Local host rules come first; the migrated identity defaults are limited to the three workstation aliases. OpenSSH can accumulate `IdentityFile` entries, with local ones tried first. Inspect the resulting selection with `ssh -G <host>`. Never copy keys or agent state into the repo.
- Make `~/.hammerspoon` a real directory with real layout directories. Bring over the old `layouts/` privately if you want exact saved sessions, including browser tabs and titles. Do not copy the old runtime modules into the new real directory; Mise will link them. Each selected profile seeds missing layouts only and never replaces a saved layout. Review Hammerspoon’s config location and Accessibility permission on first launch.
- On Firebat, Tailscale, Resilio, systemd services and any host credentials stay operator-managed. The existing Starship COPR package remains installed; Mise’s Starship takes precedence in activated shells. Firebat’s profile declares its existing `/usr/bin/zsh` login shell and would select it on a fresh account.

To roll back the dotfile step, inspect `mise -E <host> dotfiles unapply --dry-run` first, then remove the managed links/edits and restore your backups. Keep your local layout copies. Packages, checkouts and login-shell changes have separate rollback steps; do not use blanket bootstrap unapply as rollback.

### Configuration map

- `mise.toml` and `.miserc.toml` compose the native `mise.<env>.toml` profiles. Select one host. `config/common.toml` is included by the checkout and copied to `~/.config/mise/conf.d/workstation.toml`, so tools are available outside the checkout. Global commands that target `config.toml` do not write back into Git. The shell uses `mise activate` before initializing Starship. Local tool overrides belong in `~/.config/mise/config.local.toml`.
- `config/macos.toml` holds shared Homebrew formulae and casks. `config/hosts/{rashard,rashan}.toml` adds each Mac’s packages. The `gitbutler` cask provides `but`; Firebat gets a pinned, SHA-256-checked standalone `but` via Mise's HTTP backend. `config/linux.toml` and `config/hosts/firebat.toml` declare the observed Fedora package baseline via DNF.
- `config/repositories.toml` is the path inventory. It preserves exact spelling, case and emoji, including the empty `🎓tutorials` group. `pennygaffe` retains the existing `garretteklof/prohibition.git` origin. `2622mo.land`, `immich`, `tv-outpaint` and this checkout have no verified origin: Mise creates the paths only. Move existing Git histories via a separately authorized transfer or add a verified origin later. A provisioned empty directory is not a backup.
- `dotfiles/` preserves the migrated Zsh and Starship setup, SSH aliases, Hammerspoon Lua modules and utilities, referenced AIFF sound, and the Mac layout presets. The committed desktop Dev seed keeps app and display geometry but omits mutable session identifiers and browser data. Actual saved layouts are regular, machine-local files. Edits to the linked Lua modules change the checkout; make shared edits there deliberately.

### Package synchronization

Shared installs are reviewed changes to `config/macos.toml`; single-machine installs belong in `config/hosts/<host>.toml`. For an ad hoc install that should never propagate, use `brew` or `dnf` directly and leave it undeclared. `mise -E <host> bootstrap packages apply` reconciles declared packages, and `packages upgrade` upgrades declared packages when explicitly requested. Unlisted packages are not removed.

The legacy watcher inferred shared additions from live inventories, handled `brew install --local`, and reconciled in the background. Mise does not recreate that bidirectional capture or peer scheduling here. Tap-qualified entries no longer need separate Brewfile tap declarations; they do not reproduce Homebrew’s tap-trust database. The extra unqualified Rashard `turso` request competed for the same executable as the shared Turso tap; the shared tap is the one declared. Review third-party tap installability on a fresh Mac before cutover; dry runs on these Macs found the legacy packages already installed.

## Checks

```sh
mise run check
```

This installs the frozen Bun dependencies, checks TypeScript, and runs `bun:test`. Tests use temporary homes, do not clone remote repositories or install system packages, and check the exact paths/remotes for each profile. The platform-native preview is still the check for package availability and host-specific deployment.