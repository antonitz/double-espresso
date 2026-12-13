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
  let detail: String
}

let batteryOffDecision = Decision(
  block: false, mode: .off, status: "Turned off: battery below \(batteryCutoff)%",
  detail: "Plug in, then turn it back on.")

let decide = { (mode: Mode, onBattery: Bool, percent: Int, hot: Bool, working: Int, batteryOff: Bool) -> Decision in
  if mode == .off {
    if batteryOff { return batteryOffDecision }
    return Decision(block: false, mode: .off, status: "Off", detail: "Closing the lid puts the Mac to sleep.")
  }
  if onBattery && percent < batteryCutoff { return batteryOffDecision }
  if hot {
    return Decision(block: false, mode: mode, status: "Paused: Mac is hot", detail: "The Mac can sleep. It resumes when it cools down.")
  }
  if mode == .always {
    return Decision(block: true, mode: .always, status: "Awake with lid closed", detail: "The Mac stays awake with the lid closed.")
  }
  if working == 0 {
    return Decision(block: false, mode: .agents, status: "Waiting for an agent", detail: "The Mac can sleep. It stays awake while an agent is working.")
  }
  let label = working == 1 ? "1 session" : "\(working) sessions"
  return Decision(
    block: true, mode: .agents, status: "\(label) working",
    detail: "The Mac stays awake with the lid closed until they finish.")
}

let applied = { (d: Decision, actual: Bool) -> Decision in
  if !d.block && actual {
    return Decision(
      block: true, mode: d.mode, status: "Couldn't let the Mac sleep",
      detail: "Run sudo pmset -a disablesleep 0 in Terminal, then try again.")
  }
  guard d.block && !actual else { return d }
  return Decision(
    block: false, mode: d.mode, status: "Couldn't keep the Mac awake",
    detail: "Run double-espresso-setup (or ./install.sh) again, then try again.")
}

let nextBatteryOff = { (before: Mode, after: Mode, batteryOff: Bool, byUser: Bool) -> Bool in
  before == after ? batteryOff : !byUser && after == .off
}

let sessionName = { (cwd: String) -> String in
  let name = (cwd as NSString).lastPathComponent
  return name.isEmpty || name == "/" ? "Session" : name
}

let durationText = { (seconds: TimeInterval) -> String in
  if seconds < 60 { return "just now" }
  let minutes = Int(seconds / 60)
  if minutes < 60 { return "\(minutes) min" }
  let rest = minutes % 60
  return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
}

let timerExpired = { (until: Date?, now: Date) -> Bool in
  until.map { now >= $0 } ?? false
}

let timerDetail = { (until: Date, now: Date, clock: String) -> String in
  let left = until.timeIntervalSince(now)
  return "Sleeps again in \(left < 60 ? "less than a minute" : durationText(left)) (at \(clock))."
}

let workingText = { (age: TimeInterval) -> String in
  let duration = durationText(age)
  return duration == "just now" ? "working \u{00B7} just now" : "working \(duration)"
}

let heatText = { (state: ProcessInfo.ThermalState, running: Bool) -> String in
  switch state {
  case .nominal: return "Normal temperature"
  case .fair: return "Mac is warm"
  case .serious, .critical: return running ? "Paused: Mac is hot" : "Mac is hot"
  @unknown default: return "Normal temperature"
  }
}

let batteryText = { (onBattery: Bool, charging: Bool, percent: Int) -> String in
  if onBattery { return "\(percent)% on battery \u{00B7} turns off below \(batteryCutoff)%" }
  return charging ? "\(percent)% \u{00B7} charging" : "\(percent)% \u{00B7} on power adapter"
}

let sessionMaxAge: TimeInterval = 1800

struct Session: Identifiable {
  let id: String
  let name: String
  let agent: String
  let age: TimeInterval
}

typealias Marker = (id: String, contents: String, created: Date?, modified: Date)

let sessionRows = { (markers: [Marker], now: Date) -> (rows: [Session], stale: [String]) in
  var rows: [Session] = []
  var stale: [String] = []
  for m in markers {
    if now.timeIntervalSince(m.modified) >= sessionMaxAge { stale.append(m.id); continue }
    let name = sessionName(m.contents.trimmingCharacters(in: .whitespacesAndNewlines))
    rows.append(Session(id: m.id, name: name, agent: m.id.hasPrefix("codex-") ? "Codex" : "Claude", age: now.timeIntervalSince(m.created ?? m.modified)))
  }
  return (rows.sorted { $0.age > $1.age }, stale)
}

let steamLevel = { (mode: Mode, block: Bool) -> Double in
  block ? 1 : (mode == .off ? 0 : 0.35)
}

let hookMarker = "/.double-espresso/hook.sh"

let parseSettings = { (data: Data?) -> [String: Any]? in
  guard let data = data else { return [:] }
  return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

let removingHooks = { (settings: [String: Any]) -> [String: Any] in
  guard let hooks = settings["hooks"] as? [String: Any] else { return settings }
  var changed = false
  var kept: [String: Any] = [:]
  for (event, value) in hooks {
    guard let groups = value as? [[String: Any]] else { kept[event] = value; continue }
    var eventChanged = false
    let cleaned = groups.compactMap { group -> [String: Any]? in
      guard let entries = group["hooks"] as? [[String: Any]] else { return group }
      let remaining = entries.filter { !(($0["command"] as? String) ?? "").contains(hookMarker) }
      if remaining.count == entries.count { return group }
      eventChanged = true
      if remaining.isEmpty { return nil }
      var copy = group
      copy["hooks"] = remaining
      return copy
    }
    if !eventChanged { kept[event] = value; continue }
    changed = true
    if !cleaned.isEmpty { kept[event] = cleaned }
  }
  if !changed { return settings }
  var result = settings
  result["hooks"] = kept.isEmpty ? nil : kept
  return result
}

struct HookTarget {
  let name: String
  let path: String
  let arg: String
  let note: String
  let entries: [(event: String, matcher: String?, action: String, timeout: Int?)]
}

let claudeHooks = HookTarget(
  name: "Claude Code", path: "/.claude/settings.json", arg: "", note: "",
  entries: [
    ("UserPromptSubmit", nil, "start", nil), ("PreToolUse", "*", "start", nil),
    ("Stop", nil, "stop", nil), ("SessionEnd", nil, "stop", nil), ("Notification", nil, "ask", nil),
  ])

let codexHooks = HookTarget(
  name: "Codex", path: "/.codex/hooks.json", arg: " codex", note: " Codex will ask you to trust them the next time it starts.",
  entries: [
    ("UserPromptSubmit", nil, "start", 5), ("PreToolUse", nil, "start", 5),
    ("Stop", nil, "stop", 5), ("Interrupt", nil, "stop", 3), ("SessionEnd", nil, "stop", 3),
    ("PermissionRequest", nil, "ask", 5),
  ])

enum HookState { case none, partial, complete }

let hookCommand = { (hookPath: String, target: HookTarget, action: String) -> String in
  "sh '\(hookPath)' \(action)\(target.arg)"
}

let hookState = { (settings: [String: Any], hookPath: String, target: HookTarget) -> HookState in
  let hooks = settings["hooks"] as? [String: Any] ?? [:]
  let present = target.entries.filter { entry in
    let command = hookCommand(hookPath, target, entry.action)
    let groups = hooks[entry.event] as? [[String: Any]] ?? []
    return groups.contains { group in
      (group["hooks"] as? [[String: Any]] ?? []).contains {
        $0["command"] as? String == command && $0["timeout"] as? Int == entry.timeout
      }
    }
  }.count
  return present == target.entries.count ? .complete : present == 0 ? .none : .partial
}

let addingHooks = { (settings: [String: Any], hookPath: String, target: HookTarget) -> [String: Any] in
  if let raw = settings["hooks"] {
    guard let existing = raw as? [String: Any] else { return settings }
    for entry in target.entries {
      if let value = existing[entry.event], !(value is [[String: Any]]) { return settings }
    }
  }
  var result = settings
  var hooks = settings["hooks"] as? [String: Any] ?? [:]
  for entry in target.entries {
    let command = hookCommand(hookPath, target, entry.action)
    let groups = hooks[entry.event] as? [[String: Any]] ?? []
    let current = groups.contains { group in
      (group["hooks"] as? [[String: Any]] ?? []).contains {
        $0["command"] as? String == command && $0["timeout"] as? Int == entry.timeout
      }
    }
    if current { continue }
    let kept = (removingHooks(["hooks": [entry.event: groups]])["hooks"] as? [String: Any])?[entry.event] as? [[String: Any]] ?? []
    var hook: [String: Any] = ["type": "command", "command": command]
    if let timeout = entry.timeout { hook["timeout"] = timeout }
    var group: [String: Any] = ["hooks": [hook]]
    if let matcher = entry.matcher { group["matcher"] = matcher }
    hooks[entry.event] = kept + [group]
  }
  result["hooks"] = hooks
  return result
}

let settingsData = { (settings: [String: Any]) -> Data? in
  try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
}

let hookedSettings = { (settings: [String: Any], hookPath: String, target: HookTarget) -> Data? in
  guard let out = settingsData(addingHooks(settings, hookPath, target)),
        String(decoding: out, as: UTF8.self).contains(hookMarker) else { return nil }
  return out
}

struct Alert: Equatable {
  let title: String
  let body: String
  let priority: Int
  let tags: String
}

struct AlertState: Equatable {
  let mode: Mode
  let working: Int
  let pausedHot: Bool
  let batteryOff: Bool
  let timerEnded: Bool
}

let alerts = { (before: AlertState?, after: AlertState) -> [Alert] in
  guard let before = before else { return [] }
  var result: [Alert] = []
  if before.mode == .agents && after.mode == .agents && before.working > 0 && after.working == 0 {
    result.append(Alert(title: "All agents are done", body: "Your Mac can sleep now.", priority: 3, tags: "white_check_mark"))
  }
  if !before.pausedHot && after.pausedHot {
    result.append(Alert(title: "Paused: your Mac is hot", body: "Double Espresso let the Mac sleep until it cools down.", priority: 4, tags: "fire"))
  }
  if !before.batteryOff && after.batteryOff {
    result.append(Alert(title: "Turned off: battery below \(batteryCutoff)%", body: "Plug in, then turn it back on.", priority: 4, tags: "battery"))
  }
  if after.timerEnded {
    result.append(Alert(title: "Timer ended", body: "Your Mac can sleep now.", priority: 3, tags: "alarm_clock"))
  }
  return result
}

let askAlert = { (id: String, cwd: String) -> Alert in
  let agent = id.hasPrefix("codex-") ? "Codex" : "Claude Code"
  return Alert(title: "\(agent) needs your input", body: "In \(sessionName(cwd.trimmingCharacters(in: .whitespacesAndNewlines))).", priority: 4, tags: "raising_hand")
}

let ntfyTopic = { (bytes: [UInt8]) -> String in
  let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
  var out = "de-"
  var buffer = 0
  var bits = 0
  for byte in bytes {
    buffer = (buffer << 8) | Int(byte)
    bits += 8
    while bits >= 5 {
      out.append(alphabet[(buffer >> (bits - 5)) & 31])
      bits -= 5
    }
    buffer &= (1 << bits) - 1
  }
  if bits > 0 { out.append(alphabet[(buffer << (5 - bits)) & 31]) }
  return out
}

let alertURL = { (server: String, topic: String) -> URL? in
  var base = server
  while base.hasSuffix("/") { base.removeLast() }
  guard let url = URL(string: base + "/" + topic), url.scheme?.lowercased() == "https",
        !(url.host ?? "").isEmpty else { return nil }
  return url
}
