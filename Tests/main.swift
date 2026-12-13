import Foundation

let on = """
System-wide power settings:
 SleepDisabled\t\t1
Currently in use:
 sleep                0
"""
let off = on.replacingOccurrences(of: "SleepDisabled\t\t1", with: "SleepDisabled\t\t0")

precondition(isSleepDisabled(on))
precondition(!isSleepDisabled(off))
precondition(!isSleepDisabled(" sleep 1\n"))

precondition(decide(.off, false, 100, false, 3, false) == Decision(block: false, mode: .off, status: "Off", detail: "Closing the lid puts the Mac to sleep."))
precondition(decide(.always, false, 100, false, 0, false) == Decision(block: true, mode: .always, status: "Awake with lid closed", detail: "The Mac stays awake with the lid closed."))
precondition(decide(.agents, false, 100, false, 0, false) == Decision(block: false, mode: .agents, status: "Waiting for an agent", detail: "The Mac can sleep. It stays awake while an agent is working."))
precondition(decide(.agents, false, 100, false, 1, false) == Decision(block: true, mode: .agents, status: "1 session working", detail: "The Mac stays awake with the lid closed until they finish."))
precondition(decide(.agents, false, 100, false, 2, false).status == "2 sessions working")
precondition(decide(.agents, false, 100, false, 2, false).detail == "The Mac stays awake with the lid closed until they finish.")
precondition(decide(.always, true, 14, false, 0, false) == Decision(block: false, mode: .off, status: "Turned off: battery below 15%", detail: "Plug in, then turn it back on."))
precondition(decide(.off, false, 100, false, 0, true) == Decision(block: false, mode: .off, status: "Turned off: battery below 15%", detail: "Plug in, then turn it back on."))
precondition(decide(.off, false, 100, false, 0, false).status == "Off")
precondition(decide(.agents, true, 15, false, 1, false).block)
precondition(decide(.always, false, 5, false, 0, false).block)
precondition(decide(.always, false, 100, true, 0, false) == Decision(block: false, mode: .always, status: "Paused: Mac is hot", detail: "The Mac can sleep. It resumes when it cools down."))
precondition(decide(.off, false, 100, true, 0, false).status == "Off")
precondition(decide(.always, true, 10, true, 0, false).mode == .off)

precondition(sessionName("/Users/a/Projects/wreckon") == "wreckon")
precondition(sessionName("/Users/a/My Proj/") == "My Proj")
precondition(sessionName("") == "Session")
precondition(sessionName("/") == "Session")

precondition(durationText(0) == "just now")
precondition(durationText(59) == "just now")
precondition(durationText(60) == "1 min")
precondition(durationText(720) == "12 min")
precondition(durationText(3599) == "59 min")
precondition(durationText(3600) == "1 h")
precondition(durationText(3900) == "1 h 5 min")
precondition(durationText(7200) == "2 h")

precondition(workingText(5) == "working \u{00B7} just now")
precondition(workingText(720) == "working 12 min")

precondition(heatText(.nominal, true) == "Normal temperature")
precondition(heatText(.fair, true) == "Mac is warm")
precondition(heatText(.serious, true) == "Paused: Mac is hot")
precondition(heatText(.critical, true) == "Paused: Mac is hot")
precondition(heatText(.serious, false) == "Mac is hot")
precondition(heatText(.nominal, false) == "Normal temperature")

let awake = decide(.always, false, 100, false, 0, false)
precondition(applied(awake, true) == awake)
precondition(applied(awake, false) == Decision(
  block: false, mode: .always, status: "Couldn't keep the Mac awake",
  detail: "Run double-espresso-setup (or ./install.sh) again, then try again."))
let waiting = decide(.agents, false, 100, false, 0, false)
precondition(applied(waiting, false) == waiting)
precondition(applied(waiting, true) == Decision(
  block: true, mode: .agents, status: "Couldn't let the Mac sleep",
  detail: "Run sudo pmset -a disablesleep 0 in Terminal, then try again."))
let offWanted = decide(.off, false, 100, false, 0, false)
precondition(applied(offWanted, true).mode == .off && applied(offWanted, true).block)

precondition(nextBatteryOff(.always, .off, false, false))
precondition(nextBatteryOff(.off, .off, true, false))
precondition(!nextBatteryOff(.off, .always, true, true))
precondition(!nextBatteryOff(.always, .off, false, true))
precondition(nextBatteryOff(.agents, .agents, true, true))

precondition(batteryText(true, false, 82) == "82% on battery \u{00B7} turns off below 15%")
precondition(batteryText(false, true, 82) == "82% \u{00B7} charging")
precondition(batteryText(false, false, 100) == "100% \u{00B7} on power adapter")

let now = Date()
let rows = sessionRows([
  ("fresh", "/a/young", nil, now.addingTimeInterval(-1799)),
  ("stale", "/a/old", nil, now.addingTimeInterval(-1800)),
  ("trim", "  /a/b/wreckon\n", now.addingTimeInterval(-3600), now.addingTimeInterval(-10)),
  ("codex-9", "/a/cx", nil, now.addingTimeInterval(-5)),
], now)
precondition(rows.stale == ["stale"])
precondition(rows.rows.map(\.id) == ["trim", "fresh", "codex-9"])
precondition(rows.rows.map(\.agent) == ["Claude", "Claude", "Codex"])
precondition(rows.rows[0].name == "wreckon" && rows.rows[0].age == 3600)
precondition(rows.rows[1].name == "young" && rows.rows[1].age == 1799)

precondition(steamLevel(.off, false) == 0)
precondition(steamLevel(.always, true) == 1)
precondition(steamLevel(.agents, false) == 0.35)
precondition(steamLevel(.always, false) == 0.35)
precondition(steamLevel(.off, true) == 1)

let p = "/Users/x/.double-espresso/hook.sh"
let existing: [String: Any] = ["model": "opus", "hooks": ["PostToolUse": [["matcher": "Edit", "hooks": [["type": "command", "command": "fmt"]]]]]]
let added = addingHooks(existing, p, claudeHooks)
let hooks = added["hooks"] as! [String: [[String: Any]]]
precondition(added["model"] as? String == "opus")
precondition(hooks["PostToolUse"]!.count == 1)
precondition(Set(hooks.keys) == ["PostToolUse", "UserPromptSubmit", "PreToolUse", "Stop", "SessionEnd", "Notification"])
precondition(((hooks["Stop"]![0]["hooks"] as! [[String: Any]])[0]["command"] as! String) == "sh '\(p)' stop")
precondition(hooks["PreToolUse"]![0]["matcher"] as? String == "*")
let twice = addingHooks(added, p, claudeHooks)["hooks"] as! [String: [[String: Any]]]
precondition(twice["Stop"]!.count == 1)
let removed = removingHooks(added)
precondition(Set((removed["hooks"] as! [String: Any]).keys) == ["PostToolUse"])
precondition(removingHooks(addingHooks([:], p, claudeHooks))["hooks"] == nil)
let mixed: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "sh '\(p)' stop"], ["type": "command", "command": "mine"]]]]]]
let mixedOut = (removingHooks(mixed)["hooks"] as! [String: [[String: Any]]])["Stop"]!
precondition(mixedOut.count == 1 && (mixedOut[0]["hooks"] as! [[String: Any]]).count == 1)
let odd: [String: Any] = ["hooks": "nope"]
precondition(removingHooks(odd)["hooks"] as? String == "nope")
precondition(addingHooks(odd, p, claudeHooks)["hooks"] as? String == "nope")
let oddEvent: [String: Any] = ["hooks": ["Stop": "x"]]
precondition(((addingHooks(oddEvent, p, claudeHooks)["hooks"] as! [String: Any])["Stop"] as? String) == "x")
precondition((addingHooks(oddEvent, p, claudeHooks)["hooks"] as! [String: Any]).count == 1)
let userEmpty: [String: Any] = ["hooks": ["Notification": [[String: Any]](), "Stop": [["hooks": [[String: Any]]()]]]]
let keptEmpty = removingHooks(userEmpty)["hooks"] as! [String: [[String: Any]]]
precondition(keptEmpty["Notification"]!.isEmpty)
precondition((keptEmpty["Stop"]![0]["hooks"] as! [[String: Any]]).isEmpty)
let hooked = String(decoding: hookedSettings(existing, p, claudeHooks)!, as: UTF8.self)
precondition(hooked.contains("\"sh '\(p)' start\"") && hooked.contains("\"model\" : \"opus\""))
precondition(hookedSettings(odd, p, claudeHooks) == nil)
precondition(hookedSettings(oddEvent, p, claudeHooks) == nil)
precondition(parseSettings(settingsData(["a": "/b"]))!["a"] as? String == "/b")
precondition(parseSettings(nil)!.isEmpty)
precondition(parseSettings("{".data(using: .utf8)) == nil)
precondition(parseSettings("[]".data(using: .utf8)) == nil)
precondition(parseSettings("{\"a\":1}".data(using: .utf8))!["a"] as? Int == 1)

precondition(hookState(added, p, claudeHooks) == .complete)
precondition(hookState(existing, p, claudeHooks) == .none)
precondition(hookState([:], p, codexHooks) == .none)
let claudeInstall: [String: Any] = ["hooks": [
  "UserPromptSubmit": [["hooks": [["type": "command", "command": "sh '\(p)' start"]]]],
  "PreToolUse": [["matcher": "*", "hooks": [["type": "command", "command": "sh '\(p)' start"]]]],
  "Stop": [["hooks": [["type": "command", "command": "sh '\(p)' stop"]]]],
  "SessionEnd": [["hooks": [["type": "command", "command": "sh '\(p)' stop"]]]],
]]
precondition(hookState(claudeInstall, p, claudeHooks) == .partial)
var claudeFull = claudeInstall["hooks"] as! [String: Any]
claudeFull["Notification"] = [["hooks": [["type": "command", "command": "sh '\(p)' ask"]]]]
precondition(hookState(["hooks": claudeFull], p, claudeHooks) == .complete)
precondition(hookState(addingHooks(claudeInstall, p, claudeHooks), p, claudeHooks) == .complete)
precondition(hookState(claudeInstall, p, codexHooks) == .none)
var halfHooks = claudeFull
halfHooks["SessionEnd"] = nil
precondition(hookState(["hooks": halfHooks], p, claudeHooks) == .partial)

let other: [String: Any] = ["hooks": ["UserPromptSubmit": [["hooks": [["type": "command", "command": "other-tool prompt", "timeout": 10]]]], "SessionStart": [["hooks": [["type": "command", "command": "other-tool start"]]]]]]
let cx = addingHooks(other, p, codexHooks)
let cxHooks = cx["hooks"] as! [String: [[String: Any]]]
precondition(Set(cxHooks.keys) == ["SessionStart", "UserPromptSubmit", "PreToolUse", "Stop", "Interrupt", "SessionEnd", "PermissionRequest"])
precondition(cxHooks["UserPromptSubmit"]!.count == 2)
precondition(((cxHooks["UserPromptSubmit"]![0]["hooks"] as! [[String: Any]])[0]["command"] as! String) == "other-tool prompt")
let cxCommand = (cxHooks["Interrupt"]![0]["hooks"] as! [[String: Any]])[0]
precondition(cxCommand["command"] as! String == "sh '\(p)' stop codex" && cxCommand["timeout"] as! Int == 3)
precondition(cxHooks["PreToolUse"]![0]["matcher"] == nil)
precondition(((cxHooks["PermissionRequest"]![0]["hooks"] as! [[String: Any]])[0]["command"] as! String) == "sh '\(p)' ask codex")
precondition(hookState(cx, p, codexHooks) == .complete)
precondition(hookState(cx, p, claudeHooks) == .none)
let cxTwice = addingHooks(cx, p, codexHooks)["hooks"] as! [String: [[String: Any]]]
precondition(cxTwice["UserPromptSubmit"]!.count == 2 && cxTwice["Stop"]!.count == 1)
var cxHalf = cx["hooks"] as! [String: Any]
cxHalf["Interrupt"] = nil
precondition(hookState(["hooks": cxHalf], p, codexHooks) == .partial)
let cxRepaired = addingHooks(["hooks": cxHalf], p, codexHooks)
precondition(hookState(cxRepaired, p, codexHooks) == .complete)
var cxOld = cx["hooks"] as! [String: Any]
cxOld["SessionEnd"] = [["hooks": [["type": "command", "command": "sh '\(p)' stop codex", "timeout": 5]]]]
precondition(hookState(["hooks": cxOld], p, codexHooks) == .partial)
var cxShared = cx["hooks"] as! [String: Any]
cxShared["PreToolUse"] = (cxShared["PreToolUse"] as! [[String: Any]]) + [["hooks": [["type": "command", "command": "other-tool pre"]]]]
cxShared["Interrupt"] = nil
let cxUpdated = addingHooks(["hooks": cxShared], p, codexHooks)["hooks"] as! [String: Any]
precondition(NSDictionary(dictionary: ["v": cxUpdated["PreToolUse"]!]).isEqual(to: ["v": cxShared["PreToolUse"]!]))
precondition(hookState(["hooks": cxUpdated], p, codexHooks) == .complete)
let cxFixed = addingHooks(["hooks": cxOld], p, codexHooks)["hooks"] as! [String: [[String: Any]]]
precondition(cxFixed["SessionEnd"]!.count == 1 && ((cxFixed["SessionEnd"]![0]["hooks"] as! [[String: Any]])[0]["timeout"] as! Int) == 3)
let cxRemoved = removingHooks(cx)["hooks"] as! [String: [[String: Any]]]
precondition(Set(cxRemoved.keys) == ["SessionStart", "UserPromptSubmit"] && cxRemoved["UserPromptSubmit"]!.count == 1)

let t0 = Date(timeIntervalSince1970: 1_000_000)
precondition(timerExpired(t0, t0))
precondition(timerExpired(t0, t0.addingTimeInterval(1)))
precondition(!timerExpired(t0, t0.addingTimeInterval(-1)))
precondition(!timerExpired(nil, t0))
precondition(timerDetail(t0.addingTimeInterval(4800), t0, "6:40 PM") == "Sleeps again in 1 h 20 min (at 6:40 PM).")
precondition(timerDetail(t0.addingTimeInterval(30), t0, "6:40 PM") == "Sleeps again in less than a minute (at 6:40 PM).")

let idle = AlertState(mode: .agents, working: 0, pausedHot: false, batteryOff: false, timerEnded: false)
let busy = AlertState(mode: .agents, working: 2, pausedHot: false, batteryOff: false, timerEnded: false)
let doneAlert = Alert(title: "All agents are done", body: "Your Mac can sleep now.", priority: 3, tags: "white_check_mark")
precondition(alerts(nil, idle).isEmpty && alerts(nil, busy).isEmpty)
precondition(alerts(busy, idle) == [doneAlert])
precondition(alerts(busy, busy).isEmpty && alerts(idle, idle).isEmpty && alerts(idle, busy).isEmpty)
precondition(alerts(AlertState(mode: .always, working: 2, pausedHot: false, batteryOff: false, timerEnded: false),
                    AlertState(mode: .always, working: 0, pausedHot: false, batteryOff: false, timerEnded: false)).isEmpty)
precondition(alerts(busy, AlertState(mode: .off, working: 0, pausedHot: false, batteryOff: false, timerEnded: false)).isEmpty)
let hotNow = AlertState(mode: .always, working: 0, pausedHot: true, batteryOff: false, timerEnded: false)
let coolNow = AlertState(mode: .always, working: 0, pausedHot: false, batteryOff: false, timerEnded: false)
precondition(alerts(coolNow, hotNow) == [Alert(title: "Paused: your Mac is hot", body: "Double Espresso let the Mac sleep until it cools down.", priority: 4, tags: "fire")])
precondition(alerts(hotNow, hotNow).isEmpty && alerts(hotNow, coolNow).isEmpty)
let lowNow = AlertState(mode: .off, working: 0, pausedHot: false, batteryOff: true, timerEnded: false)
let offNow = AlertState(mode: .off, working: 0, pausedHot: false, batteryOff: false, timerEnded: false)
precondition(alerts(coolNow, lowNow) == [Alert(title: "Turned off: battery below 15%", body: "Plug in, then turn it back on.", priority: 4, tags: "battery")])
precondition(alerts(lowNow, lowNow).isEmpty && alerts(lowNow, offNow).isEmpty)
let endedNow = AlertState(mode: .off, working: 0, pausedHot: false, batteryOff: false, timerEnded: true)
precondition(alerts(coolNow, endedNow) == [Alert(title: "Timer ended", body: "Your Mac can sleep now.", priority: 3, tags: "alarm_clock")])
precondition(alerts(nil, endedNow).isEmpty)
precondition(alerts(hotNow, AlertState(mode: .always, working: 0, pausedHot: true, batteryOff: true, timerEnded: true)).count == 2)
precondition(askAlert("abc", "/Users/x/My Proj\n") == Alert(title: "Claude Code needs your input", body: "In My Proj.", priority: 4, tags: "raising_hand"))
precondition(askAlert("codex-abc", "").title == "Codex needs your input" && askAlert("codex-abc", "").body == "In Session.")

precondition(ntfyTopic([UInt8](repeating: 0, count: 16)) == "de-" + String(repeating: "a", count: 26))
precondition(ntfyTopic([UInt8](repeating: 255, count: 16)) == "de-" + String(repeating: "7", count: 25) + "4")
precondition(ntfyTopic(Array("foobar".utf8)) == "de-mzxw6ytboi")
precondition(ntfyTopic(Array(0..<16)).count == 29)
precondition(alertURL("https://ntfy.sh", "de-abc")?.absoluteString == "https://ntfy.sh/de-abc")
precondition(alertURL("https://ntfy.example.com/", "t")?.absoluteString == "https://ntfy.example.com/t")
precondition(alertURL("http://ntfy.sh", "t") == nil && alertURL("", "t") == nil && alertURL("https://", "t") == nil && alertURL("ftp://x.com", "t") == nil)

print("All tests passed")
