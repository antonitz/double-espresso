# Double Espresso user guide

Double Espresso is a free, open-source menu bar app for macOS. It keeps your Mac awake with the lid closed, so your coding agents keep working after you close the laptop and walk away.

**Contents**

- [What it does (and what it doesn't)](#what-it-does-and-what-it-doesnt)
- [What you need](#what-you-need)
- [Install](#install)
- [Use the panel](#use-the-panel)
- [Connect Claude Code and Codex](#connect-claude-code-and-codex)
- [Get alerts on your phone](#get-alerts-on-your-phone)
- [Approve prompts from your phone](#approve-prompts-from-your-phone)
- [gcloud sign-ins from your phone (advanced)](#gcloud-sign-ins-from-your-phone-advanced)
- [Settings and files](#settings-and-files)
- [Troubleshooting](#troubleshooting)
- [Privacy and security](#privacy-and-security)
- [Uninstall](#uninstall)

## What it does (and what it doesn't)

`caffeinate` and most "keep awake" apps only stop *idle* sleep. Closing the lid still puts the Mac to sleep. Double Espresso turns on `pmset disablesleep`, a system setting that also blocks sleep when you close the lid.

It does four things:

- **Keeps the Mac awake** with the lid closed, in one of two modes:
  - **Always**, until you turn it off or for 1, 2, 4 or 8 hours.
  - **While an agent is working**: only while a Claude Code or Codex session is working. When they finish, the Mac sleeps as normal.
- **Tracks your agents** through small hooks added to Claude Code and Codex (only after you agree).
- **Sends alerts to your phone** through ntfy: agents done, an agent needs permission, the Mac got hot, the battery got low, a timer ended.
- **Lets you answer permission prompts from your phone** (Codex, and optionally Claude Code) through a private page on your own Tailscale network.

It does **not**:

- keep the Mac awake when the battery drops below 15%, or when the Mac reports it's too hot;
- answer permission prompts for you. You always decide.

## What you need

| What | Needed for | Notes |
|---|---|---|
| macOS 11 or later | Everything | The visible keyboard focus ring in the panel needs macOS 12 or later. |
| [Homebrew](https://brew.sh) | Installing | Not needed if you build from source. |
| Apple Command Line Tools | Installing | Run `xcode-select --install`. The Homebrew formula builds from source, and on recent macOS Homebrew refuses to build with Xcode alone. |
| Claude Code and/or Codex CLI | "While an agent is working" mode | Optional. "Always" works without them. |
| [ntfy](https://ntfy.sh) app on your phone (iOS or Android) | Phone alerts and phone approvals | Free. No account needed. |
| [Tailscale](https://tailscale.com/download) on the Mac and your phone | Phone approvals | Free for personal use. Both devices signed in to the same account, with HTTPS certificates turned on (see [Set up phone approvals](#set-up-phone-approvals)). |
| The Claude app with Remote Control | Answering Claude Code prompts from your phone | Optional. This is Anthropic's own feature, not part of Double Espresso. |

## Install

### With Homebrew (recommended)

1. Install the Command Line Tools if you don't have them:

   ```bash
   xcode-select --install
   ```

2. Install Double Espresso:

   ```bash
   brew install antonitz/tap/double-espresso
   ```

3. Run setup:

   ```bash
   double-espresso-setup
   ```

   Setup asks for your password once. It:
   - installs a sudoers rule so the app can turn lid-close sleep on and off without asking for your password (see [Privacy and security](#privacy-and-security));
   - installs a small watchdog that runs as root and turns sleep back on if the app stops;
   - adds Double Espresso to your login items, so it starts when you log in;
   - opens the app.

4. Look for the espresso cup in your menu bar.

### From source

```bash
git clone https://github.com/antonitz/double-espresso.git
cd double-espresso
./install.sh
```

`install.sh` runs the tests, builds the app, copies it to `~/Applications`, and runs the same setup as above.

### Upgrade

```bash
brew upgrade double-espresso
```

- **From 1.1:** run `double-espresso-setup` again after upgrading.
- **From 1.2:** later versions added one hook per agent. When the panel shows a "Claude Code · Update…" or "Codex · Update…" row, click it.

## Use the panel

Click the cup in the menu bar to open the panel. Click outside it or press Esc to close it.

The cup shows the state at a glance:

| Cup | Meaning |
|---|---|
| No steam | Off. Closing the lid puts the Mac to sleep. |
| Full steam | Awake. The Mac stays awake with the lid closed. |
| Short wisps | On, but the Mac can sleep right now: waiting for an agent, or paused because the Mac is hot. |

<img src="images/panel-off-light.png" width="300" alt="The panel switched off"> <img src="images/panel-always-light.png" width="300" alt="The panel in Always mode">

### Turn it on or off

The switch at the top turns keeping awake on or off. It turns back on in the mode you used last.

Below the switch, the panel says what is happening now and what closing the lid will do:

| Status | What it means |
|---|---|
| Off | Closing the lid puts the Mac to sleep. |
| Awake with lid closed | The Mac stays awake with the lid closed. |
| Waiting for an agent | The Mac can sleep. It stays awake while an agent is working. |
| 1 session working, 2 sessions working, ... | The Mac stays awake with the lid closed until they finish. |
| Paused: Mac is hot | The Mac can sleep. It resumes when it cools down. |
| Turned off: battery below 15% | Plug in, then turn it back on. |
| Couldn't keep the Mac awake | See [Troubleshooting](#troubleshooting). |
| Couldn't let the Mac sleep | See [Troubleshooting](#troubleshooting). |

### Choose a mode

Under **Keep awake**, pick one. Picking a mode while the switch is off also turns it on.

- **Always** ("Stays awake until you turn it off"). A menu below it sets how long: **Until I turn it off**, **1 hour**, **2 hours**, **4 hours** or **8 hours**. With a timer, the panel shows when the Mac will sleep again, for example "Sleeps again in 1 h 59 min (at 3:40 PM)." When the timer ends, Double Espresso turns off.
- **While an agent is working** ("Claude Code or Codex · sleeps when done"). The Mac stays awake only while a Claude Code or Codex session is working. The first time you pick it, Double Espresso asks to add hooks to your agent (see [Connect Claude Code and Codex](#connect-claude-code-and-codex)).

### See your agents

In "While an agent is working" mode, the **Agents** section lists each working session: its project folder, which agent it is, and how long it has been working. It says "No agents working" when there are none.

<img src="images/panel-agents-2-sessions-light.png" width="300" alt="The Agents section listing two working sessions">

### Battery and temperature

Near the bottom, the panel shows the battery level and the cutoff, for example "82% on battery · turns off below 15%". Macs without a battery don't show this line. The next line shows "Normal temperature", "Mac is warm" or "Mac is hot".

- **Low battery:** on battery below 15%, Double Espresso turns itself off. It doesn't turn back on by itself. Plug in, then turn it on again.
- **Heat:** a closed, awake laptop in a bag can get hot. When macOS reports serious heat, Double Espresso lets the Mac sleep, and resumes when it cools down.

### Quit

**Quit Double Espresso** (⌘Q) turns lid-close sleep back on. Your mode is kept and resumes the next time the app starts.

## Connect Claude Code and Codex

"While an agent is working" mode needs to know when an agent is working. Double Espresso finds out through hooks: small commands that Claude Code and Codex run at certain moments. Each hook runs `~/.double-espresso/hook.sh`, which only creates or removes small marker files. It never blocks the agent.

### What gets added

| Agent | File | Hooks |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | `UserPromptSubmit`, `PreToolUse`, `Stop`, `SessionEnd`, `Notification` (only for `permission_prompt`) |
| Codex | `~/.codex/hooks.json` | `UserPromptSubmit`, `PreToolUse`, `Stop`, `Interrupt`, `SessionEnd`, `PermissionRequest` |

If you turn on [Also Claude Code](#also-claude-code) for phone approvals, Claude Code also gets a `PermissionRequest` hook.

Your other hooks are left alone. Double Espresso doesn't touch Codex's `config.toml`.

### Connect

1. Pick **While an agent is working**. If no agent is connected yet, a dialog explains what will be added.
2. Click **Add hooks**. A backup of the file is saved first, as `settings.json.double-espresso-backup` or `hooks.json.double-espresso-backup` next to the original.
3. To connect the other agent, click its row in the **Agents** section: "Codex · Connect…" or "Claude Code · Connect…".
4. **Codex only:** the next time Codex starts, it asks you to trust the new hooks. Accept, or the hooks won't run.

A row only appears for an agent that is installed (its `~/.claude` or `~/.codex` folder exists) and not fully connected. If some hooks are missing, for example after an upgrade, the row says "Update…" instead of "Connect…".

<img src="images/panel-agents-update-light.png" width="300" alt="The Agents section with a Claude Code Update row">

### How sessions are detected

- When you send a prompt, or the agent uses a tool, the hook writes a marker file for that session in `~/.double-espresso/active/`. The marker holds the session's project folder path.
- When the agent stops or the session ends, the hook deletes the marker.
- A marker that hasn't been touched for 30 minutes counts as finished and is removed.

Claude Code has no hook for an interrupted turn. If you press Esc to stop Claude mid-turn, its marker can stay until the 30-minute limit, so the Mac can stay awake up to 30 minutes longer than needed.

## Get alerts on your phone

Double Espresso can send push notifications to your phone through [ntfy](https://ntfy.sh), a free notification service. You don't need an account.

<img src="images/panel-alerts-on-light.png" width="300" alt="The Phone alerts section turned on">

### Set up alerts

1. Install the free ntfy app on your phone (App Store or Google Play).
2. In the panel, turn on **Send alerts to my phone**.
3. A dialog shows a random topic: `de-` followed by 26 letters and digits. Click **Copy topic & turn on**.
4. In the ntfy app, subscribe to that topic. Double Espresso sends a test alert ("Phone alerts are on.") so you can check it works.

Later, **Copy topic** copies the topic again and **Send test** sends another test alert.

Treat the topic like a password. Anyone who knows it can read your alerts.

### What you get alerts for

| Alert | When |
|---|---|
| All agents are done | In "While an agent is working" mode, the last working session finished. |
| Claude Code needs permission | Claude Code is waiting for you. Tapping it opens that session in the Claude app if it has Remote Control on. Otherwise it opens Claude Code in the Claude app. |
| Codex needs permission | Codex is waiting for you. Answer it at your Mac, or turn on [phone approvals](#approve-prompts-from-your-phone). |
| Paused: your Mac is hot | Double Espresso let the Mac sleep until it cools down. |
| Turned off: battery below 15% | Plug in, then turn it back on. |
| Timer ended | An "Always" timer ran out. |

If an alert can't be sent, the panel says "Last alert didn't send".

### Privacy

- Alerts only say which agent and which folder. They never include code or prompts.
- By default they go over HTTPS to the public server `ntfy.sh`, which keeps messages for a while (about 12 hours). That means your folder names pass through a public server. If your folder names are confidential, run your own ntfy server and point Double Espresso at it:

  ```bash
  defaults write io.github.antonitz.double-espresso ntfyServer https://ntfy.example.com
  ```

  The address must start with `https://`. Otherwise the panel says "Alert server must use https".
- The topic is stored in `~/.double-espresso/alerts-topic`, readable only by you.

### Turn alerts off

Switch **Send alerts to my phone** off. The topic is kept, so turning alerts on again needs no new setup. Uninstalling deletes it.

## Approve prompts from your phone

When you're away from the Mac and Codex asks permission to run a command, you can see the full command on your phone and tap **Allow** or **Deny**. You can do the same for Claude Code, though the Claude app's own Remote Control is the better way for Claude (see [Also Claude Code](#also-claude-code)).

### How it works

1. An agent asks permission.
2. Its hook checks three things: phone approvals are on, Double Espresso is running, and you are **away**, meaning there has been no keyboard or mouse input on the Mac for 2 minutes.
3. If any of them is false, nothing changes: the normal prompt shows at the Mac. **At your desk, nothing changes.**
4. Otherwise you get an alert such as "Codex wants approval: Run a command in my-repo. Tap to review."
5. Tapping it opens a private page served by your Mac. It shows the agent, the folder, the tool, and the full command or file path, with **Deny** and **Allow**.
6. Your answer goes straight back to the agent.

If you don't answer within 9 minutes, or you come back to the Mac, or Double Espresso quits, the normal prompt takes over at the Mac.

<img src="images/phone-approval-light.png" width="280" alt="The approval page on a phone, light mode"> <img src="images/phone-approval-dark.png" width="280" alt="The approval page on a phone, dark mode">

### Set up phone approvals

1. Install [Tailscale](https://tailscale.com/download) on the Mac and on your phone. Sign in to the **same account** on both.
2. In the Tailscale admin console, open the **DNS** page and turn on **MagicDNS** and **HTTPS Certificates**. The approval page needs a certificate.

   Turning on HTTPS certificates publishes your machines' `ts.net` names in public certificate-transparency logs. Pick machine names you're happy for others to see.
3. In the panel, turn on **Approve from my phone**. A dialog explains what happens. Click **Turn on**.
4. If phone alerts are off, Double Espresso turns them on first. Follow [Set up alerts](#set-up-alerts).
5. Double Espresso runs `tailscale serve` on port 8443. This makes the page reachable only on your own Tailscale network, never on the public internet.
6. If Codex is installed and isn't fully connected, a dialog asks to add or update its hooks. Click **Add hooks** or **Update hooks**.
7. A QR code for your ntfy topic appears. Scan it with your phone's camera, then subscribe in the ntfy app (if you haven't already).

When it's ready, the panel says "Ready · prompts reach your phone when you're away". After each answer it shows the last one, for example "Last: allowed git commit in my-repo · 3:40 PM".

<img src="images/panel-approvals-ready-light.png" width="300" alt="The Phone approvals section, ready">

### What you can never approve from the phone

These can be denied from the phone, but only approved at the Mac. The page shows "Approve this at your Mac." and only a **Deny** button.

- commands containing `sudo`;
- `rm` with both recursive and force flags (`rm -rf`, `rm -fr`, `rm -r -f`, `rm --recursive --force`, ...);
- force pushes: `git push --force`, `git push -f`, `git push origin +branch`;
- `curl` or `wget` piped into a shell, or run through `sh -c "$(curl ...)"`;
- anything that mentions `.ssh`, `.claude/settings.json` (or `settings.local.json`), `.codex` or `.double-espresso`.

This list is a safety net, not a guarantee or a sandbox. A command written to hide what it does can get past it. **Read what you approve.** Keep network access off in Codex's sandbox (the default).

### Also Claude Code

When phone approvals are on, an **Also Claude Code** switch appears ("Only if you don't use the Claude app"). It adds a `PermissionRequest` hook to `~/.claude/settings.json`, so Claude Code prompts reach your phone the same way as Codex prompts.

For Claude Code, the recommended way is Claude's own Remote Control in the Claude app, with "Push when actions required" turned on in `/config`. If you use that, leave **Also Claude Code** off. Otherwise you get two notifications for each prompt (whichever you answer first wins).

### Who can approve

- The page is only reachable on your Tailscale network. The server itself listens on 127.0.0.1 only.
- It only answers requests that `tailscale serve` marks as coming from the same Tailscale account as the Mac. Other people on a shared tailnet, and anyone who reads your ntfy topic, can't use it.
- It refuses requests addressed to any name other than your Mac's Tailscale name, and requests started by another website.
- Each request has a random, one-time link. Each page has a one-time form token. Once answered, the link stops working.
- The ntfy alert carries only the agent, the folder name and the link. The command itself never goes through ntfy.
- Every answer is logged to `~/.double-espresso/approvals.log` (readable only by you): time, agent, folder, tool, allow or deny, and the Tailscale login that answered.

### Turn it off

Switch **Approve from my phone** off. Double Espresso runs `tailscale serve --https=8443 off`, denies any request still waiting, and stops the page.

Quitting Double Espresso also turns the private page off. Starting the app again with phone approvals on turns it back on. If that fails, the panel says why.

## gcloud sign-ins from your phone (advanced)

This is optional and only useful if you have a personal helper script named `reauth` that starts a `gcloud auth login --no-launch-browser` sign-in. That helper is **not included** with Double Espresso; you need to write or bring your own compatible one.

If phone approvals are on and a compatible helper is installed, the panel shows "gcloud sign-ins via reauth too". When the helper is waiting for a sign-in:

1. You get one alert, "gcloud sign-in needed", that names only the account.
2. Tapping it opens a private page on the same Tailscale address, with the same identity checks as approvals.
3. The page shows the account and the time left, an **Open Google sign-in** button, and a **Code from Google** field.
4. Sign in, paste the code, and tap **Send code**. The page tells you whether you're signed in.

Double Espresso only relays gcloud's own Google sign-in link. The code goes from your phone over Tailscale straight into the waiting gcloud process. It's never stored or sent anywhere else. `approvals.log` records only the time, the account, signed in or failed, and the Tailscale login.

<img src="images/phone-signin-light.png" width="280" alt="The gcloud sign-in page on a phone">

## Settings and files

### Settings

Settings live in the macOS defaults domain `io.github.antonitz.double-espresso`. The panel manages all of them except `ntfyServer`, which you set by hand.

| Key | Type | Set by | Meaning |
|---|---|---|---|
| `ntfyServer` | string | **You** | ntfy server for alerts. Default `https://ntfy.sh`. Must be `https://`. |
| `mode` | string | Panel | `off`, `always` or `agents`. |
| `lastOnMode` | string | Panel | The mode the switch turns back on (`always` or `agents`). |
| `alwaysFor` | integer | Panel | "Always" timer in minutes: 0 (until you turn it off), 60, 120, 240 or 480. |
| `alwaysUntil` | date | Panel | When the current "Always" timer ends. |
| `batteryOff` | boolean | Panel | Double Espresso turned itself off because of low battery. |
| `alertsOn` | boolean | Panel | Phone alerts on. |
| `approvalsOn` | boolean | Panel | Phone approvals on. |
| `approvalsClaude` | boolean | Panel | "Also Claude Code" on. |

To go back to the default ntfy server:

```bash
defaults delete io.github.antonitz.double-espresso ntfyServer
```

### Files in `~/.double-espresso`

| Path | What it is |
|---|---|
| `heartbeat` | Touched every 10 seconds while the app runs. The watchdog checks how old it is. |
| `hook.sh` | The hook script that Claude Code and Codex run. |
| `active/` | One marker per working session, holding its project folder path. |
| `asks/` | Short-lived markers for "needs permission" alerts. |
| `requests/` | Approval requests waiting for an answer from your phone. Readable only by you. |
| `away` | Exists while there has been no keyboard or mouse input for 2 minutes. |
| `approvals-on` | Exists while phone approvals are on. Lists which agents use them. |
| `alerts-topic` | Your ntfy topic. Readable only by you. |
| `approvals.log` | One line per phone approval or sign-in. Readable only by you. |

### System files (installed by setup)

| Path | What it is |
|---|---|
| `/etc/sudoers.d/double-espresso` | Lets your user run exactly `pmset -a disablesleep 0` and `pmset -a disablesleep 1` without a password. |
| `/Library/LaunchDaemons/io.github.antonitz.double-espresso.watchdog.plist` | Runs the watchdog as root every 30 seconds and at startup. |
| `/Library/PrivilegedHelperTools/double-espresso-watchdog` | The watchdog script. |

### Network

| Address | When | What |
|---|---|---|
| `127.0.0.1:47816` | Phone approvals on | The approval page. Only reachable from the Mac itself. |
| Your Mac's Tailscale name, port 8443 | Phone approvals on | `tailscale serve` forwards this to the local page. Only reachable on your tailnet. |
| Your ntfy server (HTTPS) | Phone alerts on | Outgoing alerts. |

## Troubleshooting

**The panel says "Couldn't keep the Mac awake".**
Double Espresso couldn't change the sleep setting, usually because the sudoers rule is missing. Run `double-espresso-setup` (or `./install.sh` from a clone) again.

**The panel says "Couldn't let the Mac sleep".**
Run this in Terminal, then try again:

```bash
sudo pmset -a disablesleep 0
```

This is also how you reset lid-close sleep by hand at any time.

**`brew install` fails with "Xcode alone is not sufficient".**
Install the Command Line Tools with `xcode-select --install`, then run `brew install` again.

**I don't get alerts.**
- Click **Send test** in the panel.
- Check that the ntfy app is subscribed to the exact topic. Click **Copy topic** and compare.
- If the panel says "Last alert didn't send", check your internet connection.
- If you set your own server, its address must start with `https://`.

**Turning on phone approvals says "Phone approvals need Tailscale".**
Double Espresso can't find the Tailscale command-line tool. It looks in `/opt/homebrew/bin`, `/usr/local/bin` and the Tailscale app in `/Applications`. Install Tailscale, then turn it on again.

**"Couldn't start tailscale serve" or "Couldn't start the private page: …"**
The usual cause is that HTTPS certificates aren't turned on for your tailnet. Turn them on in the Tailscale admin console (DNS page), then try again.

**The approval alert opens nothing, or the page doesn't load.**
- Tailscale must be running and connected on your phone.
- The phone and the Mac must be signed in to the same Tailscale account. Otherwise the page says "Not allowed."
- Check the panel's status line under **Approve from my phone**: "Tailscale isn't running", "Couldn't start the private page: …" or "Couldn't open port 47816" tells you what to fix.
- "This request has expired or was already answered." means the 9 minutes ran out, you came back to the Mac, or someone already answered.

**Codex hooks don't fire.**
- Codex asks you to trust new hooks the next time it starts. If you skipped that, start Codex again and accept.
- `codex exec` never asks for permission, so phone approvals only happen in interactive Codex.

**A Claude Code alert opens the wrong session, or just opens the app.**
Opening the exact session needs Remote Control on for that session. Without it, the alert opens Claude Code in the Claude app.

**My Mac slept anyway.**
- If the app stops (crash, force quit) for about 90 seconds, the watchdog turns sleep back on. This is on purpose, so a dead app never leaves your Mac unable to sleep. The same happens after a restart until the app is running again.
- The Mac got hot ("Paused: Mac is hot") or the battery dropped below 15%.
- In "While an agent is working" mode, the last session finished, or its marker passed the 30-minute limit.

**My Mac stays awake with the lid closed even when Double Espresso is off.**
With an external display connected and the Mac on power, macOS's own clamshell mode keeps it awake. That isn't Double Espresso.

## Privacy and security

- **Password-free toggle:** the sudoers rule allows exactly two commands, `pmset -a disablesleep 0` and `pmset -a disablesleep 1`, and nothing else. Setup checks it with `visudo` before installing it.
- **Root watchdog:** every 30 seconds, if lid-close sleep is disabled and `~/.double-espresso/heartbeat` is more than 90 seconds old, it turns sleep back on. It only reads the file's modification time. It never reads the file's contents or runs anything from your home folder.
- **Hooks** are added only after you agree, and the original file is backed up first. They only create and remove marker files. See [Connect Claude Code and Codex](#connect-claude-code-and-codex).
- **Alerts** carry the agent and folder name, never code or prompts. See [Privacy](#privacy).
- **Phone approvals** are only reachable on your tailnet and only by your Tailscale account. See [Who can approve](#who-can-approve).
- **gcloud sign-in codes** are never stored. See [gcloud sign-ins](#gcloud-sign-ins-from-your-phone-advanced).

## Uninstall

```bash
double-espresso-uninstall     # Homebrew
./uninstall.sh                # from a clone
```

With an older Homebrew formula that has no `double-espresso-uninstall`, run `./uninstall.sh` from a clone.

This:

- removes Double Espresso's hooks from `~/.claude/settings.json` and `~/.codex/hooks.json` (your other hooks stay);
- turns off the `tailscale serve` setting for phone approvals (`tailscale serve --https=8443 off`);
- removes the watchdog;
- quits the app and turns lid-close sleep back on;
- removes the login item, the app, `~/.double-espresso` (including your ntfy topic and the approvals log), the Homebrew package and the sudoers rule.

The backups (`~/.claude/settings.json.double-espresso-backup` and `~/.codex/hooks.json.double-espresso-backup`) are left in place. Delete them if you don't need them.

If the hooks couldn't be removed, the script tells you which file to clean up by hand.
