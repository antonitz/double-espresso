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
- **Phone approvals:** off by default. See [Phone approvals](#phone-approvals).
- **Battery and temperature:** the battery level and the cutoff (hidden on Macs without a battery), and whether the Mac is warm or too hot.
- **Quit Double Espresso** (⌘Q): sleep goes back to normal.

## Phone alerts

Turn on "Send alerts to my phone" in the panel to get a push notification through [ntfy](https://ntfy.sh) when:

- all agents are done (in "While an agent is working" mode);
- Claude Code or Codex needs permission (this uses one extra hook per agent). Tapping a Claude Code alert opens the Claude app, where you answer it;
- Double Espresso paused because the Mac is hot;
- it turned itself off because the battery is below 15%;
- an "Always" timer ended.

The first time, a dialog shows a random topic (`de-` plus 26 letters and digits). Install the free ntfy app on your phone and subscribe to it. The topic is kept in `~/.double-espresso/alerts-topic`, readable only by you, and is never logged. Anyone who knows the topic can read your alerts, so don't share it. "Copy topic" in the panel copies it again, and "Send test" sends a test alert.

Alerts only say which agent and which folder, never code or prompts. They are sent over HTTPS to `https://ntfy.sh`, which keeps them for a while, so folder names end up on a public server. If your folder names are confidential, use your own server. To use your own ntfy server: `defaults write io.github.antonitz.double-espresso ntfyServer https://ntfy.example.com` (https only). If an alert can't be sent, the panel says "Last alert didn't send".

To turn it off, switch it off in the panel. The topic is kept, so turning it on again needs no new setup. `./uninstall.sh` deletes it.

## Phone approvals

Answer Codex's permission prompts (and, if you want, Claude Code's) from your phone while you're away from the Mac.

**How it works.** When an agent asks permission, its hook checks three things: phone approvals are on, Double Espresso is running, and there has been no keyboard or mouse input on the Mac for 2 minutes. If any of them is false, nothing changes and the normal prompt shows. Otherwise the hook saves the request in `~/.double-espresso/requests/` (readable only by you) under a random 128-bit id, and Double Espresso sends an ntfy alert such as "Codex wants approval: Run a command in my-repo. Tap to review." Tapping it opens a private page served by your Mac that shows the agent, the folder and the full command or file path, with **Allow** and **Deny**. Your answer goes back to the agent. If you don't answer within 9 minutes, come back to the Mac, or quit Double Espresso, the normal prompt takes over.

**Setup.** Turn on "Approve from my phone" in the panel.

1. You need [Tailscale](https://tailscale.com/download) on the Mac and on your phone, signed in to the same account. In the Tailscale admin console, on the DNS page, turn on **MagicDNS** and **HTTPS Certificates**; the approval page needs them.
2. Double Espresso runs `tailscale serve --bg --https=8443 http://127.0.0.1:47816`. This makes the page reachable only on your own Tailscale network, never on the public internet (it doesn't use Funnel).
3. It turns on phone alerts if they're off, and offers to update the Codex hooks (the `PermissionRequest` hook changes from `ask` to `approve`, with a 10-minute timeout).
4. It shows a QR code for your ntfy topic. Scan it with your phone's camera, then subscribe in the ntfy app.

"Also Claude Code" adds the same hook to `~/.claude/settings.json`. Leave it off if you use Claude's Remote Control in the Claude app, or you'll get two pings for each Claude prompt (whichever you answer first wins).

**Who can approve.** The page only answers requests that carry Tailscale's `Tailscale-User-Login` header for the same Tailscale account as the Mac. `tailscale serve` adds that header itself, so other people on a shared tailnet, and anyone who reads your ntfy topic, can't open it. It also refuses requests addressed to any name other than your Mac's Tailscale name, and requests that another site started. Each page has a one-time form token, the server listens on 127.0.0.1 only, and the page loads nothing from other sites.

**Only at the Mac.** These can be denied from the phone but only approved at the Mac:

- commands containing `sudo`;
- `rm` with both recursive and force flags (`rm -rf`, `rm -fr`, `rm -r -f`, `rm --recursive --force`, ...);
- `git push --force`, `git push -f` and `git push origin +branch`;
- `curl` or `wget` piped into a shell, or run through `sh -c "$(curl ...)"`;
- anything touching `~/.ssh`, `~/.claude/settings.json`, `~/.codex/` or `~/.double-espresso`.

This list is a safety net, not a guarantee or a sandbox: a command written to hide what it does can get past it. Read what you approve.

**Privacy.** The ntfy alert only carries the agent, the folder name and a link with the request id. The command never goes through ntfy.sh. Every answer is logged to `~/.double-espresso/approvals.log` (readable only by you): time, agent, folder, tool, allow or deny, and the Tailscale login that answered. The panel shows the last one.

**Turning it off** runs `tailscale serve --https=8443 off`, denies any request still waiting, and stops the page. Quitting Double Espresso also turns the `tailscale serve` setting off, and starting it again with phone approvals on turns it back on. If that fails, the panel says why. `./uninstall.sh` removes it too.

### gcloud sign-ins (reauth)

This part only works with `reauth`, a personal helper script that renews a gcloud login from anywhere. If phone approvals are on and `reauth` is in `~/.local/bin` or `~/.claude/scripts`, the panel says "gcloud sign-ins via reauth too".

When `reauth start` is waiting for a sign-in, Double Espresso checks its state in `~/Library/Application Support/reauth` (a private folder you own, with a live `gcloud auth login` for that exact account). It then sends one alert, "gcloud sign-in needed", that names only the account. Tapping it opens a private page on the same Tailscale address, with the same identity check. The page shows the account, the time left (10 minutes from `reauth start`), an **Open Google sign-in** button and a field for the code Google gives you. The link comes only from gcloud's own output, and only if it is gcloud's own Google sign-in link (the `accounts.google.com` sign-in page, gcloud's client id and its usual return address). Otherwise no alert is sent. **Send code** hands the code to the waiting gcloud through `reauth finish --from-app`, and the page shows whether you're signed in. Each page works once.

The code goes from your phone over Tailscale straight to the waiting gcloud. It's never stored, logged or sent anywhere else. `approvals.log` records only the time, the account, signed in or failed, and the Tailscale login.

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

Claude Code hooks (`~/.claude/settings.json`) and Codex hooks (`~/.codex/hooks.json`) are added only after you confirm a dialog, and a backup is saved first as `settings.json.double-espresso-backup`. The hooks only create and remove marker files in `~/.double-espresso/active/` and `~/.double-espresso/asks/`; each marker holds the session's project folder path, readable only by you. With phone approvals on, the `approve` hook also saves the pending request in `~/.double-espresso/requests/` while it waits, and deletes it when it's done. `./uninstall.sh` removes them from both files (other hooks are left alone).

## Uninstall

```bash
./uninstall.sh                # from a clone
double-espresso-uninstall     # Homebrew (older formula versions: run ./uninstall.sh from a clone)
```

This restores normal sleep and removes the app, the login item, the Claude Code and Codex hooks, the `tailscale serve` setting for phone approvals, the watchdog, `~/.double-espresso` and the sudoers rule. The backups (`~/.claude/settings.json.double-espresso-backup`, `~/.codex/hooks.json.double-espresso-backup`) are left in place; delete it if you don't need it.

## Develop

```bash
./build.sh   # runs tests, builds build/Double Espresso.app
```

- `Sources/Core.swift`: pure logic (parsing `pmset`, modes, the battery and heat rules, editing hooks)
- `Sources/Icon.swift`: the espresso cup icon and its steam
- `Sources/Panel.swift`: the SwiftUI panel that opens from the cup
- `Sources/main.swift`: the menu bar app
- `Sources/Server.swift`: the phone approval page (a small HTTP server on 127.0.0.1) and its request files
- `Sources/hook.sh`: the Claude Code and Codex hook; touches or removes a session marker, or waits for a phone approval
- `Sources/watchdog.sh`: the root watchdog script
- `Tests/main.swift`, `Tests/scripts.sh`: tests
- `Tests/snapshot.swift`: renders the panel in each state, light and dark, to PNGs (no menu bar needed):

```bash
swiftc Sources/Core.swift Sources/Panel.swift Tests/snapshot.swift -o /tmp/snapshot && /tmp/snapshot /tmp/panel-shots
```

## License

MIT
