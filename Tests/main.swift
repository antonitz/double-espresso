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

print("All tests passed")
