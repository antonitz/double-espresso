import Foundation

let batteryCutoff = 15

let isSleepDisabled = { (pmsetOutput: String) -> Bool in
  pmsetOutput.split(separator: "\n").contains { line in
    let parts = line.split(whereSeparator: \.isWhitespace)
    return parts.first == "SleepDisabled" && parts.last == "1"
  }
}

enum Mode: String { case off, always, agents }

struct Decision: Equatable {
  let block: Bool
  let mode: Mode
  let status: String
}

let decide = { (mode: Mode, onBattery: Bool, percent: Int, hot: Bool, working: Int) -> Decision in
  if mode == .off { return Decision(block: false, mode: .off, status: "Off") }
  if onBattery && percent < batteryCutoff {
    return Decision(block: false, mode: .off, status: "Turned off: battery below \(batteryCutoff)%")
  }
  if hot { return Decision(block: false, mode: mode, status: "Paused: Mac is hot") }
  if mode == .always { return Decision(block: true, mode: .always, status: "Awake with lid closed") }
  if working == 0 { return Decision(block: false, mode: .agents, status: "Waiting for Claude Code") }
  let label = working == 1 ? "1 session" : "\(working) sessions"
  return Decision(block: true, mode: .agents, status: "Claude Code: \(label) working")
}

let sessionMaxAge: TimeInterval = 1800

let workingSessions = { (ages: [TimeInterval]) -> Int in
  ages.filter { $0 < sessionMaxAge }.count
}

let toggled = { (current: Mode, lastOn: Mode) -> Mode in
  current == .off ? lastOn : .off
}

let steamLevel = { (mode: Mode, block: Bool) -> Double in
  mode == .off ? 0 : (block ? 1 : 0.35)
}
