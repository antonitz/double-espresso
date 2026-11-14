# Double Espresso ☕☕

A one-click macOS menu bar toggle that keeps your Mac awake **with the lid closed**.

Built for developers who run long AI coding sessions, SSH connections or builds and need to close the laptop to move rooms or get in the car without dropping the connection.

## Why not `caffeinate`?

`caffeinate` (and most "keep awake" apps) stops *idle* sleep. Closing the lid forces sleep anyway. Double Espresso toggles `pmset disablesleep`, the system setting that also blocks lid-close sleep.

## Install

Requires macOS 11+ and the Xcode Command Line Tools (`xcode-select --install`).

### Homebrew

```bash
brew install antonitz/tap/double-espresso
double-espresso-setup
```

### From source

```bash
git clone https://github.com/antonitz/double-espresso.git
cd double-espresso
./install.sh
```

Setup asks for your password once to install a sudoers rule (see [Security](#security)).

## Use

| Icon | Meaning |
|---|---|
| ☕ cup, no steam | Normal: closing the lid sleeps the Mac |
| ☕ cup with rising steam | Double Espresso: the Mac stays awake with the lid closed |

- **Left-click** to toggle.
- **Right-click** to quit.

## Safety

- **Battery cutoff:** when on battery below 15%, it switches itself off automatically.
- **Heat:** a closed, awake laptop in a bag can get hot. Turn it off once you're done.
- **The setting persists.** Quitting the app or restarting the Mac does *not* turn it off. Toggle it off first, or run `sudo pmset -a disablesleep 0`.

## Security

To toggle without a password prompt, `install.sh` adds `/etc/sudoers.d/double-espresso`:

```
<you> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

The rule allows exactly those two commands and nothing else. It is validated with `visudo` before it's installed.

## Uninstall

```bash
./uninstall.sh
```

This restores normal sleep and removes the app, the login item and the sudoers rule.

## Develop

```bash
./build.sh   # runs tests, builds build/Double Espresso.app
```

- `Sources/Core.swift`: pure logic (parsing `pmset`, the battery cutoff)
- `Sources/Icon.swift`: the espresso cup icon and its steam
- `Sources/main.swift`: the menu bar app
- `Tests/main.swift`: tests

## License

MIT
