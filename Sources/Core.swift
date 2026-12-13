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

let hookMarker = "/.double-espresso/hook.sh"

let parseSettings = { (data: Data?) -> [String: Any]? in
  guard let data = data else { return [:] }
  return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

let removingHooks = { (settings: [String: Any]) -> [String: Any] in
  guard let hooks = settings["hooks"] as? [String: Any] else { return settings }
  var result = settings
  var kept: [String: Any] = [:]
  for (event, value) in hooks {
    guard let groups = value as? [[String: Any]] else { kept[event] = value; continue }
    let cleaned = groups.compactMap { group -> [String: Any]? in
      guard let entries = group["hooks"] as? [[String: Any]] else { return group }
      let remaining = entries.filter { !(($0["command"] as? String) ?? "").contains(hookMarker) }
      if remaining.isEmpty { return nil }
      var copy = group
      copy["hooks"] = remaining
      return copy
    }
    if !cleaned.isEmpty { kept[event] = cleaned }
  }
  result["hooks"] = kept.isEmpty ? nil : kept
  return result
}

let addingHooks = { (settings: [String: Any], hookPath: String) -> [String: Any] in
  var result = removingHooks(settings)
  var hooks = result["hooks"] as? [String: Any] ?? [:]
  let entries: [(String, String?, String)] = [
    ("UserPromptSubmit", nil, "start"), ("PreToolUse", "*", "start"),
    ("Stop", nil, "stop"), ("SessionEnd", nil, "stop"),
  ]
  for (event, matcher, action) in entries {
    var group: [String: Any] = ["hooks": [["type": "command", "command": "sh '\(hookPath)' \(action)"]]]
    if let matcher = matcher { group["matcher"] = matcher }
    hooks[event] = ((hooks[event] as? [[String: Any]]) ?? []) + [group]
  }
  result["hooks"] = hooks
  return result
}
