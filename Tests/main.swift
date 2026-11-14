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

precondition(shouldAutoDisable(true, true, 14))
precondition(!shouldAutoDisable(true, true, 15))
precondition(!shouldAutoDisable(true, false, 5))
precondition(!shouldAutoDisable(false, true, 5))

print("All tests passed")
