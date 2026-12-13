# Double Espresso ☕☕

A small macOS menu bar app that keeps your Mac awake **with the lid closed**.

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

Setup asks for your password once to install a sudoers rule and a root watchdog (see [Security](#security)).

## Use

| Icon | Meaning |
|---|---|
| ☕ cup, no steam | Off: closing the lid sleeps the Mac |
| ☕ cup with rising steam | Awake: the Mac stays awake with the lid closed |
| ☕ cup with short wisps | Waiting: "while an agent is working" mode with nothing running, or paused because the Mac is hot |

Click the cup (either button) to open the panel. Click outside it or press Esc to close it.

- **Top:** the switch turns keeping awake on or off. Below it, what is happening now and what closing the lid will do, for example "2 sessions working".
- **Keep awake:** pick how it stays awake. Picking one while the switch is off also turns it on.
  - **Always:** stays awake until you turn it off.
  - **While an agent is working:** the Mac stays awake only while a Claude Code or Codex session is working, then sleeps as normal. The first time you pick it, a dialog asks before adding 5 small hooks to `~/.claude/settings.json` (a backup is saved as `settings.json.double-espresso-backup`).
- **Agents** (only in that mode): each working session by project folder, which agent it is, and how long it has been working. "No agents working" when there are none. If Codex is installed (`~/.codex` exists) but not connected, a "Codex · Connect…" row adds 6 small hooks to `~/.codex/hooks.json` after you confirm (backup: `hooks.json.double-espresso-backup`). Codex asks you to trust them the next time it starts. Your other Codex hooks and `config.toml` are left alone. A "· Update…" row appears if some hooks are missing.
- **Phone alerts:** off by default. See [Phone alerts](#phone-alerts).
- **Battery and temperature:** the battery level and the cutoff (hidden on Macs without a battery), and whether the Mac is warm or too hot.
- **Quit Double Espresso** (⌘Q): sleep goes back to normal.

## Phone alerts

Turn on "Send alerts to my phone" in the panel to get a push notification through [ntfy](https://ntfy.sh) when:

- all agents are done (in "While an agent is working" mode);
- Claude Code or Codex needs your input (this uses one extra hook per agent);
- Double Espresso paused because the Mac is hot;
- it turned itself off because the battery is below 15%;
- an "Always" timer ended.

The first time, a dialog shows a random topic (`de-` plus 26 letters and digits). Install the free ntfy app on your phone and subscribe to it. The topic is kept in `~/.double-espresso/alerts-topic`, readable only by you, and is never logged. Anyone who knows the topic can read your alerts, so don't share it. "Copy topic" in the panel copies it again, and "Send test" sends a test alert.

Alerts only say which agent and which folder, never code or prompts. They are sent over HTTPS to `https://ntfy.sh`, which keeps them for a while, so folder names end up on a public server. If your folder names are confidential, use your own server. To use your own ntfy server: `defaults write io.github.antonitz.double-espresso ntfyServer https://ntfy.example.com` (https only). If an alert can't be sent, the panel says "Last alert didn't send".

To turn it off, switch it off in the panel. The topic is kept, so turning it on again needs no new setup. `./uninstall.sh` deletes it.

## Safety

- **Battery cutoff:** when on battery below 15%, it switches itself off automatically.
- **Heat:** a closed, awake laptop in a bag can get hot. When the Mac reports serious heat, Double Espresso lets it sleep, and resumes when it cools down.
- **Quitting turns sleep back on.** If the app crashes or is force-quit, a small watchdog turns sleep back on within about 2 minutes. This also covers a restart. Your chosen mode is kept and resumes when the app starts again.
- To reset by hand: `sudo pmset -a disablesleep 0`.

## Security

To toggle without a password prompt, setup (`double-espresso-setup`, or `setup.sh` via `./install.sh`) adds `/etc/sudoers.d/double-espresso`:

```
<you> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

The rule allows exactly those two commands and nothing else. It is validated with `visudo` before it's installed.

Setup also installs a watchdog that runs as root:

- `/Library/PrivilegedHelperTools/double-espresso-watchdog` (a short shell script) and `/Library/LaunchDaemons/io.github.antonitz.double-espresso.watchdog.plist`, both owned by root.
- Every 30 seconds it checks whether sleep is disabled. If it is, and `~/.double-espresso/heartbeat` hasn't been touched for 90 seconds, it runs `pmset -a disablesleep 0`.
- It only reads the file's modification time. It never reads the file's contents or runs anything from your home folder.

Claude Code hooks (`~/.claude/settings.json`) and Codex hooks (`~/.codex/hooks.json`) are added only after you confirm a dialog, and a backup is saved first as `settings.json.double-espresso-backup`. The hooks only create and remove marker files in `~/.double-espresso/active/` and `~/.double-espresso/asks/`; each marker holds the session's project folder path, readable only by you. `./uninstall.sh` removes them from both files (other hooks are left alone).

## Uninstall

```bash
./uninstall.sh                # from a clone
double-espresso-uninstall     # Homebrew (older formula versions: run ./uninstall.sh from a clone)
```

This restores normal sleep and removes the app, the login item, the Claude Code and Codex hooks, the watchdog, `~/.double-espresso` and the sudoers rule. The backups (`~/.claude/settings.json.double-espresso-backup`, `~/.codex/hooks.json.double-espresso-backup`) are left in place; delete it if you don't need it.

## Develop

```bash
./build.sh   # runs tests, builds build/Double Espresso.app
```

- `Sources/Core.swift`: pure logic (parsing `pmset`, modes, the battery and heat rules, editing hooks)
- `Sources/Icon.swift`: the espresso cup icon and its steam
- `Sources/Panel.swift`: the SwiftUI panel that opens from the cup
- `Sources/main.swift`: the menu bar app
- `Sources/hook.sh`: the Claude Code and Codex hook; touches or removes a session marker
- `Sources/watchdog.sh`: the root watchdog script
- `Tests/main.swift`, `Tests/scripts.sh`: tests
- `Tests/snapshot.swift`: renders the panel in each state, light and dark, to PNGs (no menu bar needed):

```bash
swiftc Sources/Core.swift Sources/Panel.swift Tests/snapshot.swift -o /tmp/snapshot && /tmp/snapshot /tmp/panel-shots
```

## License

MIT
