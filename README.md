# Double Espresso

A small macOS menu bar app that keeps your Mac awake **with the lid closed**, so your Claude Code and Codex sessions keep working after you walk away.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-agents-2-sessions-dark.png">
  <img src="docs/images/panel-agents-2-sessions-light.png" width="320" alt="The Double Espresso panel showing two agent sessions working">
</picture>

## Why not `caffeinate`?

`caffeinate` and most "keep awake" apps only stop *idle* sleep. Closing the lid puts the Mac to sleep anyway. Double Espresso turns on `pmset disablesleep`, the system setting that also blocks sleep when you close the lid.

## Features

- **Always**, for a set time or until you turn it off.
- **While an agent is working:** stays awake only while a Claude Code or Codex session is working, then lets the Mac sleep as normal.
- **Phone alerts** through the free ntfy app when agents finish or need permission.
- **Phone approvals:** answer Codex (and optionally Claude Code) permission prompts from your phone over your private Tailscale network.
- **Safety:** turns itself off below 15% battery, pauses when the Mac gets hot, and a watchdog turns sleep back on if the app stops.

## Quick start

You need macOS 11 or later, [Homebrew](https://brew.sh) and Apple's Command Line Tools (`xcode-select --install`).

```bash
brew install antonitz/tap/double-espresso
double-espresso-setup
```

Setup asks for your password once, then the espresso cup appears in your menu bar.

Read the **[user guide](docs/guide.md)** for everything else: modes, connecting agents, phone alerts and approvals, settings, troubleshooting, and the security model.

## Uninstall

```bash
double-espresso-uninstall     # Homebrew
./uninstall.sh                # from a clone
```

This restores normal sleep and removes everything setup added. See [Uninstall](docs/guide.md#uninstall) for the details.

## Develop

```bash
./build.sh     # runs tests, builds build/Double Espresso.app
./install.sh   # builds, installs to ~/Applications, runs setup
```

- `Sources/Core.swift`: pure logic (parsing `pmset`, modes, the battery and heat rules, editing hooks)
- `Sources/Icon.swift`: the espresso cup icon and its steam
- `Sources/Panel.swift`: the SwiftUI panel that opens from the cup
- `Sources/main.swift`: the menu bar app
- `Sources/Server.swift`: the phone approval page (a small HTTP server on 127.0.0.1) and its request files
- `Sources/hook.sh`: the Claude Code and Codex hook; touches or removes a session marker, or waits for a phone approval
- `Sources/watchdog.sh`: the root watchdog script
- `setup.sh`: installs the sudoers rule, the watchdog and the login item
- `Tests/main.swift`, `Tests/scripts.sh`: tests
- `Tests/snapshot.swift`: renders the panel in each state, light and dark, to PNGs (no menu bar needed):

```bash
swiftc Sources/Core.swift Sources/Panel.swift Tests/snapshot.swift -o /tmp/snapshot && /tmp/snapshot /tmp/panel-shots
```

## License

MIT
