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

precondition(decide(.off, false, 100, false, 3) == Decision(block: false, mode: .off, status: "Off"))
precondition(decide(.always, false, 100, false, 0) == Decision(block: true, mode: .always, status: "Awake with lid closed"))
precondition(decide(.agents, false, 100, false, 0) == Decision(block: false, mode: .agents, status: "Waiting for Claude Code"))
precondition(decide(.agents, false, 100, false, 1) == Decision(block: true, mode: .agents, status: "Claude Code: 1 session working"))
precondition(decide(.agents, false, 100, false, 2).status == "Claude Code: 2 sessions working")
precondition(decide(.always, true, 14, false, 0) == Decision(block: false, mode: .off, status: "Turned off: battery below 15%"))
precondition(decide(.agents, true, 15, false, 1).block)
precondition(decide(.always, false, 5, false, 0).block)
precondition(decide(.always, false, 100, true, 0) == Decision(block: false, mode: .always, status: "Paused: Mac is hot"))
precondition(decide(.off, false, 100, true, 0).status == "Off")
precondition(decide(.always, true, 10, true, 0).mode == .off)

precondition(workingSessions([0, 1799, 1800, 5000]) == 2)
precondition(workingSessions([]) == 0)

precondition(toggled(.off, .agents) == .agents)
precondition(toggled(.off, .always) == .always)
precondition(toggled(.always, .always) == .off)
precondition(toggled(.agents, .agents) == .off)

precondition(steamLevel(.off, false) == 0)
precondition(steamLevel(.always, true) == 1)
precondition(steamLevel(.agents, false) == 0.35)
precondition(steamLevel(.always, false) == 0.35)

let p = "/Users/x/.double-espresso/hook.sh"
let existing: [String: Any] = ["model": "opus", "hooks": ["PostToolUse": [["matcher": "Edit", "hooks": [["type": "command", "command": "fmt"]]]]]]
let added = addingHooks(existing, p)
let hooks = added["hooks"] as! [String: [[String: Any]]]
precondition(added["model"] as? String == "opus")
precondition(hooks["PostToolUse"]!.count == 1)
precondition(Set(hooks.keys) == ["PostToolUse", "UserPromptSubmit", "PreToolUse", "Stop", "SessionEnd"])
precondition(((hooks["Stop"]![0]["hooks"] as! [[String: Any]])[0]["command"] as! String) == "sh '\(p)' stop")
precondition(hooks["PreToolUse"]![0]["matcher"] as? String == "*")
let twice = addingHooks(added, p)["hooks"] as! [String: [[String: Any]]]
precondition(twice["Stop"]!.count == 1)
let removed = removingHooks(added)
precondition(Set((removed["hooks"] as! [String: Any]).keys) == ["PostToolUse"])
precondition(removingHooks(addingHooks([:], p))["hooks"] == nil)
let mixed: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "sh '\(p)' stop"], ["type": "command", "command": "mine"]]]]]]
let mixedOut = (removingHooks(mixed)["hooks"] as! [String: [[String: Any]]])["Stop"]!
precondition(mixedOut.count == 1 && (mixedOut[0]["hooks"] as! [[String: Any]]).count == 1)
let odd: [String: Any] = ["hooks": "nope"]
precondition(removingHooks(odd)["hooks"] as? String == "nope")
precondition(addingHooks(odd, p)["hooks"] as? String == "nope")
let oddEvent: [String: Any] = ["hooks": ["Stop": "x"]]
precondition(((addingHooks(oddEvent, p)["hooks"] as! [String: Any])["Stop"] as? String) == "x")
precondition((addingHooks(oddEvent, p)["hooks"] as! [String: Any]).count == 1)
let userEmpty: [String: Any] = ["hooks": ["Notification": [[String: Any]](), "Stop": [["hooks": [[String: Any]]()]]]]
let keptEmpty = removingHooks(userEmpty)["hooks"] as! [String: [[String: Any]]]
precondition(keptEmpty["Notification"]!.isEmpty)
precondition((keptEmpty["Stop"]![0]["hooks"] as! [[String: Any]]).isEmpty)
precondition(parseSettings(nil)!.isEmpty)
precondition(parseSettings("{".data(using: .utf8)) == nil)
precondition(parseSettings("[]".data(using: .utf8)) == nil)
precondition(parseSettings("{\"a\":1}".data(using: .utf8))!["a"] as? Int == 1)

print("All tests passed")
