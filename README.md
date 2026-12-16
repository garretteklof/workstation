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
- Keep `~/.hammerspoon` a real directory. Before replacing an existing `layouts/` directory, compare it against `dotfiles/hammerspoon/layouts/` and reconcile differences without dropping saved Crest or Zed data. Quit Hammerspoon during cutover, move the old directory to a dated backup outside the checkout, then run `mise -E <host> dotfiles apply "$HOME/.hammerspoon/layouts"` from the checkout. Verify the link points into this checkout before relaunching Hammerspoon. Do not force the link over the old directory.
- On Firebat, Tailscale, Resilio, systemd services and any host credentials stay operator-managed. The existing Starship COPR package remains installed; Mise’s Starship takes precedence in activated shells. Firebat’s profile declares its existing `/usr/bin/zsh` login shell and would select it on a fresh account.

To roll back the dotfile step, inspect `mise -E <host> dotfiles unapply --dry-run` first, then remove the managed links/edits and restore your backups. For layouts, remove only the symlink, not its repository target, before moving the backup back. Packages, checkouts and login-shell changes have separate rollback steps; do not use blanket bootstrap unapply as rollback.

### Configuration map

- `.miserc.toml` selects each host’s native environment set. Mise discovers `mise/config.toml` and `mise/config.<env>.toml`; the base file includes `mise/common.toml` and `mise/repositories.toml`. Shared tools are copied to `~/.config/mise/conf.d/workstation.toml`, so they remain available outside the checkout. Global commands that target `config.toml` do not write back into Git. The shell uses `mise activate` before initializing Starship. Local tool overrides belong in `~/.config/mise/config.local.toml`.
- `mise/config.macos.toml` holds shared Homebrew formulae and casks, with host-only additions in `mise/config.rashard.toml` and `mise/config.rashan.toml`. The `gitbutler` cask provides `but`; Firebat gets a pinned, SHA-256-checked standalone `but` via Mise's HTTP backend. `mise/config.linux.toml` holds the Fedora baseline, and `mise/config.firebat.toml` its host additions. On Firebat, `mise -E firebat bootstrap` also runs `tasks/firewall`, which idempotently converges scoped `FedoraServer` LAN rich rules for TCP `9191`, `8096`, and `8789` from `192.168.1.0/24` without restarting containers.
- `mise/repositories.toml` is the path inventory. It preserves exact spelling, case and emoji, including the empty `🎓tutorials` group. `pennygaffe` retains the existing `garretteklof/prohibition.git` origin. Workstation itself uses `garretteklof/workstation.git`. `2622mo.land` and `tv-outpaint` remain local-only repositories; Mise provisions their directories without cloning or synchronizing their contents. Immich is managed within Pennygaffe.
- `dotfiles/` preserves the migrated Zsh and Starship setup, SSH aliases, and Hammerspoon code, assets and saved layouts. Mise links the whole Hammerspoon `layouts/` directory like `modules/`, `utils/` and `assets/`. Hammerspoon still selects `desktop/` on Rashard and `laptop/` on Rashan. Desktop Plan and Surf are empty until configured; loading an empty layout leaves windows alone. Saving any layout writes to that Mac’s checkout. Review changes for private browser URLs or other sensitive data before committing or publishing; Mise does not synchronize checkouts.

### Package synchronization

Shared installs are reviewed changes to `mise/config.macos.toml`; single-machine installs belong in `mise/config.<host>.toml`. On macOS, the interactive Zsh wrapper captures explicit `brew install` requests into the shared file after successful installation. Use `brew install --local <package>` for host-specific capture, or `brew install --unmanaged <package>` / `command brew install <package>` for an ad hoc install that should never propagate. On Fedora use `dnf` directly for unmanaged installs. `mise -E <host> bootstrap packages apply` reconciles declared packages, and `packages upgrade` upgrades declared packages when explicitly requested. Unlisted packages are not removed.

The legacy watcher inferred shared additions from live inventories, handled `brew install --local`, and reconciled in the background. The Zsh wrapper restores explicit install capture only; there is no inventory watcher or peer scheduling. It accepts package names, `--formula`, `--cask`, and the two scope flags. For other install options use the unmanaged path. Ambiguous names require an explicit type. Local scope uses the macOS LocalHostName (Rashard or Rashan). Existing declarations in another scope are not moved automatically. Uninstall and upgrade remain native Homebrew operations; edit declarations separately when removing a managed package. Review and synchronize Git, then apply Mise on the peer. If capture fails after installation, review the config and retry. A stale `mise/.brew-capture.lock` directory may be removed only after confirming no capture process is active. Tap-qualified entries no longer need separate Brewfile tap declarations; they do not reproduce Homebrew’s tap-trust database. The extra unqualified Rashard `turso` request competed for the same executable as the shared Turso tap; the shared tap is the one declared. Review third-party tap installability on a fresh Mac before cutover; dry runs on these Macs found the legacy packages already installed.

## Checks

```sh
mise run check
```

This installs the frozen Bun dependencies, checks TypeScript, and runs `bun:test`. Tests use temporary homes, do not clone remote repositories or install system packages, and check the exact paths/remotes for each profile. The platform-native preview is still the check for package availability and host-specific deployment.
