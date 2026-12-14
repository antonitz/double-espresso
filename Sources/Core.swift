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
    ("Stop", nil, "stop", nil), ("SessionEnd", nil, "stop", nil), ("Notification", "permission_prompt", "ask", nil),
  ])

let codexHooks = HookTarget(
  name: "Codex", path: "/.codex/hooks.json", arg: " codex", note: " Codex will ask you to trust them the next time it starts.",
  entries: [
    ("UserPromptSubmit", nil, "start", 5), ("PreToolUse", nil, "start", 5),
    ("Stop", nil, "stop", 5), ("Interrupt", nil, "stop", 3), ("SessionEnd", nil, "stop", 3),
    ("PermissionRequest", nil, "approve", 600),
  ])

let claudeApproveHooks = HookTarget(
  name: claudeHooks.name, path: claudeHooks.path, arg: claudeHooks.arg, note: claudeHooks.note,
  entries: claudeHooks.entries + [("PermissionRequest", nil, "approve", 600)])

enum HookState { case none, partial, complete }

let hookCommand = { (hookPath: String, target: HookTarget, action: String) -> String in
  "sh '\(hookPath)' \(action)\(target.arg)"
}

let hookCurrent = { (group: [String: Any], command: String, matcher: String?, timeout: Int?) -> Bool in
  group["matcher"] as? String == matcher && (group["hooks"] as? [[String: Any]] ?? []).contains {
    $0["command"] as? String == command && $0["timeout"] as? Int == timeout
  }
}

let hookState = { (settings: [String: Any], hookPath: String, target: HookTarget) -> HookState in
  let hooks = settings["hooks"] as? [String: Any] ?? [:]
  let present = target.entries.filter { entry in
    let command = hookCommand(hookPath, target, entry.action)
    let groups = hooks[entry.event] as? [[String: Any]] ?? []
    return groups.contains { hookCurrent($0, command, entry.matcher, entry.timeout) }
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
    if groups.contains(where: { hookCurrent($0, command, entry.matcher, entry.timeout) }) { continue }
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
  var click: String? = nil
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

let claudeSessionLink = { (records: [[String: Any]], sessionId: String) -> String in
  let remote = records.first { $0["sessionId"] as? String == sessionId }?["bridgeSessionId"] as? String
  guard let remote = remote, remote.range(of: "^session_[A-Za-z0-9]{10,64}$", options: .regularExpression) != nil else {
    return "https://claude.ai/code"
  }
  return "https://claude.ai/code/" + remote
}

let askAlert = { (id: String, cwd: String, link: String) -> Alert in
  let folder = sessionName(cwd.trimmingCharacters(in: .whitespacesAndNewlines))
  if id.hasPrefix("codex-") {
    return Alert(title: "Codex needs permission", body: "In \(folder). Answer it at your Mac.", priority: 4, tags: "raising_hand")
  }
  return Alert(
    title: "Claude Code needs permission", body: "In \(folder). Tap to answer in the Claude app.", priority: 4,
    tags: "raising_hand", click: link)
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

let awayAfter: TimeInterval = 120
let isAway = { (idle: TimeInterval) -> Bool in idle >= awayAfter }

let approvalWait: TimeInterval = 540
let approvalPort: UInt16 = 47816
let servePort = 8443
let maxRequestSize = 16384

enum ApprovalKind { case command, file, other }

struct ApprovalRequest: Equatable {
  let id: String
  let agent: String
  let folder: String
  let tool: String
  let kind: ApprovalKind
  let detail: String
  let blocked: Bool
}

let matches = { (pattern: String, text: String) -> Bool in
  text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
}

let blockedPatterns = [
  #"\bsudo\b"#,
  #"\bgit\b[^;&|\n]*\bpush\b[^;&|\n]*\s(--force|-[a-z]*f|\+\S)"#,
  #"\b(curl|wget)\b[^;\n]*\|\s*(\S*/)?(sudo\s+)?(ba|z|da|k)?sh\b"#,
  #"\b(ba|z|da|k)?sh\b[^;\n]*(\$\(|<\(|`)\s*(curl|wget)\b"#,
  #"(^|[^a-z0-9_.-])\.ssh\b"#,
  #"\.claude/settings(\.local)?\.json"#,
  #"(^|[^a-z0-9_.-])\.codex\b"#,
  #"(^|[^a-z0-9_.-])\.double-espresso\b"#,
]

let forcedRemove = { (text: String) -> Bool in
  let lower = text.lowercased()
  var rest = lower[...]
  while let found = rest.range(of: #"\brm\b[^;&|\n]*"#, options: .regularExpression) {
    let flags = lower[found].split(whereSeparator: \.isWhitespace).dropFirst().filter { $0.hasPrefix("-") }
    let long = flags.filter { $0.hasPrefix("--") }
    let short = flags.filter { !$0.hasPrefix("--") }.joined()
    if (long.contains("--recursive") || short.contains("r")) && (long.contains("--force") || short.contains("f")) { return true }
    rest = lower[found.upperBound...]
  }
  return false
}

let isBlocked = { (text: String) -> Bool in
  forcedRemove(text) || blockedPatterns.contains { matches($0, text) }
}

let compactJSON = { (value: Any) -> String in
  (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]))
    .map { String(decoding: $0, as: UTF8.self) } ?? ""
}

let fileTools: Set<String> = ["Write", "Edit", "MultiEdit", "NotebookEdit", "apply_patch"]

let approvalRequest = { (id: String, json: Data) -> ApprovalRequest? in
  guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
        let tool = root["tool_name"] as? String, !tool.isEmpty else { return nil }
  let input = root["tool_input"] as? [String: Any] ?? [:]
  let agent = id.hasPrefix("codex-") ? "Codex" : "Claude Code"
  let folder = sessionName((root["cwd"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
  let request = { (kind: ApprovalKind, detail: String, checked: String) in
    ApprovalRequest(id: id, agent: agent, folder: folder, tool: tool, kind: kind, detail: detail, blocked: isBlocked(checked))
  }
  if let command = input["command"] as? String ?? (input["command"] as? [String])?.joined(separator: " ") {
    return request(.command, command, command)
  }
  if let path = (input["file_path"] ?? input["notebook_path"] ?? input["path"]) as? String {
    return request(.file, path, path)
  }
  let full = compactJSON(input)
  return request(fileTools.contains(tool) ? .file : .other, String(full.prefix(2000)), full)
}

let htmlEscape = { (text: String) -> String in
  text.reduce(into: "") { out, c in
    switch c {
    case "&": out += "&amp;"
    case "<": out += "&lt;"
    case ">": out += "&gt;"
    case "\"": out += "&quot;"
    case "'": out += "&#39;"
    default: out.append(c)
    }
  }
}

let pageStyle = """
:root{color-scheme:light dark;--bg:#f5f5f7;--card:#fff;--text:#1d1d1f;--muted:#6e6e73;--line:#d2d2d7;--accent:#0a66d8;--on-accent:#fff;--warn:#b25000}
@media (prefers-color-scheme:dark){:root{--bg:#1c1c1e;--card:#2c2c2e;--text:#f5f5f7;--muted:#a1a1a6;--line:#48484a;--accent:#3d9bff;--on-accent:#000;--warn:#ff9f0a}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:16px/1.4 -apple-system,system-ui,sans-serif}
main{max-width:560px;margin:0 auto;padding:24px 16px}h1{font-size:22px;margin:4px 0 12px}
.meta,.time{color:var(--muted);font-size:14px;margin:0}.time{margin-top:8px}.tool{font-weight:600;margin:16px 0 6px}
pre{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:12px;margin:0;white-space:pre-wrap;word-break:break-all;font:14px/1.4 ui-monospace,Menlo,monospace;max-height:50vh;overflow:auto}
.warn{color:var(--warn);font-weight:600}form{display:flex;gap:12px;margin-top:20px}
button{flex:1;min-height:48px;border-radius:10px;font:600 17px -apple-system,system-ui,sans-serif;border:1px solid var(--line);background:var(--card);color:var(--text)}
button[value=allow],.go,.send{background:var(--accent);border-color:var(--accent);color:var(--on-accent)}:focus-visible{outline:3px solid var(--accent);outline-offset:2px}
.go{display:flex;align-items:center;justify-content:center;min-height:48px;margin-top:20px;border-radius:10px;font-weight:600;font-size:17px;text-decoration:none}
.note{color:var(--muted);font-size:14px;margin:8px 0 0}form.code{display:block}label{display:block;font-weight:600;margin-bottom:6px}
input{width:100%;min-height:48px;padding:0 12px;border-radius:10px;border:1px solid var(--line);background:var(--card);color:var(--text);font:16px ui-monospace,Menlo,monospace}
.send{width:100%;margin-top:12px}
"""

let page = { (title: String, body: String) -> String in
  "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
    + "<title>\(htmlEscape(title))</title><style>\(pageStyle)</style></head><body><main>\(body)</main></body></html>"
}

let messagePage = { (text: String) -> String in page(text, "<h1>\(htmlEscape(text))</h1>") }
let donePage = messagePage("Sent. You can close this.")

let timeLeftText = { (seconds: TimeInterval) -> String in
  seconds < 60 ? "Less than a minute left" : "About \(Int(seconds / 60)) min left"
}

let approvalAction = { (kind: ApprovalKind) -> String in
  switch kind {
  case .command: return "Run a command"
  case .file: return "Edit a file"
  case .other: return "Use a tool"
  }
}

let approvalPage = { (r: ApprovalRequest, token: String, secondsLeft: TimeInterval) -> String in
  let allow = r.blocked
    ? ""
    : "<button type=\"submit\" name=\"decision\" value=\"allow\">Allow</button>"
  let warning = r.blocked ? "<p class=\"warn\">Approve this at your Mac.</p>" : ""
  return page("\(r.agent) wants approval", """
    <p class="meta">\(htmlEscape(r.agent)) &middot; \(htmlEscape(r.folder))</p>\
    <h1>\(htmlEscape(approvalAction(r.kind)))?</h1>\
    <p class="tool">\(htmlEscape(r.tool))</p><pre>\(htmlEscape(r.detail))</pre>\
    <p class="time">\(timeLeftText(secondsLeft))</p>\(warning)\
    <form method="post" action="/r/\(htmlEscape(r.id))"><input type="hidden" name="token" value="\(htmlEscape(token))">\
    <button type="submit" name="decision" value="deny">Deny</button>\(allow)</form>
    """)
}

struct HTTPRequest: Equatable {
  let method: String
  let path: String
  let headers: [String: String]
  let body: Data
}

let httpRequest = { (raw: Data) -> HTTPRequest? in
  let data = Data(raw)
  guard data.count <= maxRequestSize, let end = data.range(of: Data("\r\n\r\n".utf8)),
        let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { return nil }
  var lines = head.components(separatedBy: "\r\n")
  let start = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
  guard start.count == 3, ["HTTP/1.1", "HTTP/1.0"].contains(start[2]), start[1].hasPrefix("/"),
        !start[0].isEmpty, start[0].allSatisfy({ $0.isUppercase }) else { return nil }
  var headers: [String: String] = [:]
  for line in lines {
    guard let colon = line.firstIndex(of: ":") else { return nil }
    let name = line[..<colon].lowercased()
    guard !name.isEmpty, !name.contains(where: \.isWhitespace), headers[name] == nil else { return nil }
    headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
  }
  guard headers["transfer-encoding"] == nil, let length = Int(headers["content-length"] ?? "0"), length >= 0 else { return nil }
  let body = data[end.upperBound...]
  guard body.count >= length else { return nil }
  return HTTPRequest(method: String(start[0]), path: String(start[1]), headers: headers, body: Data(body.prefix(length)))
}

let httpReasons = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"]

let httpResponse = { (status: Int, html: String) -> Data in
  let body = Data(html.utf8)
  let head = [
    "HTTP/1.1 \(status) \(httpReasons[status] ?? "Error")",
    "Content-Type: text/html; charset=utf-8",
    "Content-Length: \(body.count)",
    "Connection: close",
    "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options: nosniff",
    "Referrer-Policy: no-referrer",
    "Cache-Control: no-store",
  ].joined(separator: "\r\n")
  return Data((head + "\r\n\r\n").utf8) + body
}

let formValues = { (body: Data) -> [String: String] in
  var values: [String: String] = [:]
  var repeated: Set<String> = []
  for pair in String(decoding: body, as: UTF8.self).split(separator: "&") {
    let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    let decode = { (s: Substring) in s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding }
    guard let key = decode(parts[0]), let value = decode(parts.count == 2 ? parts[1] : "") else { continue }
    if values[key] != nil { repeated.insert(key) }
    values[key] = value
  }
  repeated.forEach { values[$0] = nil }
  return values
}

let routeFamilies: Set<String> = ["r", "s"]

let route = { (path: String) -> (family: String, id: String)? in
  let parts = path.split(separator: "/", omittingEmptySubsequences: false)
  guard parts.count == 3, parts[0].isEmpty, routeFamilies.contains(String(parts[1])),
        parts[2].range(of: "^(codex-)?[0-9a-f]{32}$", options: .regularExpression) != nil else { return nil }
  return (String(parts[1]), String(parts[2]))
}

let identityOK = { (header: String?, login: String?) -> Bool in
  guard let header = header, let login = login, !login.isEmpty else { return false }
  return header.caseInsensitiveCompare(login) == .orderedSame
}

let sameToken = { (a: String, b: String) -> Bool in
  let x = Array(a.utf8), y = Array(b.utf8)
  guard x.count == y.count, !x.isEmpty else { return false }
  return zip(x, y).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
}

let tailscaleSelf = { (data: Data) -> (login: String, host: String)? in
  guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
        root["BackendState"] as? String == "Running",
        let me = root["Self"] as? [String: Any], let uid = me["UserID"] as? Int,
        let user = (root["User"] as? [String: Any])?[String(uid)] as? [String: Any],
        let login = user["LoginName"] as? String, !login.isEmpty,
        var host = me["DNSName"] as? String else { return nil }
  while host.hasSuffix(".") { host.removeLast() }
  return host.isEmpty ? nil : (login, host)
}

let approvalAlert = { (r: ApprovalRequest, host: String?) -> Alert in
  Alert(title: "\(r.agent) wants approval", body: "\(approvalAction(r.kind)) in \(r.folder). Tap to review.",
        priority: 5, tags: "warning", click: host.map { "https://\($0):\(servePort)/r/\(r.id)" })
}

let approvalLogLine = { (date: Date, r: ApprovalRequest, allowed: Bool, login: String) -> String in
  let clean = { (s: String) in s.components(separatedBy: .controlCharacters).joined(separator: " ") }
  return [ISO8601DateFormatter().string(from: date), r.agent, r.folder, r.tool, allowed ? "allow" : "deny", login]
    .map(clean).joined(separator: "\t") + "\n"
}

let lastDecisionText = { (r: ApprovalRequest, allowed: Bool, clock: String) -> String in
  let what: String
  switch r.kind {
  case .command: what = r.detail.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ")
  case .file: what = "\(r.tool) \((r.detail as NSString).lastPathComponent)"
  case .other: what = r.tool
  }
  return "Last: \(allowed ? "allowed" : "denied") \(what.prefix(40)) in \(r.folder) \u{00B7} \(clock)"
}

let shortReason = { (output: String) -> String in
  let line = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
  return line.map { String($0.prefix(80)) } ?? "tailscale serve failed"
}

let approvalStatusText = { (tailscaleOK: Bool, serverOK: Bool, serveError: String?, last: String?) -> (text: String, warning: Bool) in
  if !tailscaleOK { return ("Tailscale isn't running", true) }
  if let serveError { return ("Couldn't start the private page: \(serveError)", true) }
  if !serverOK { return ("Couldn't open port \(approvalPort)", true) }
  return (last ?? "Ready \u{00B7} prompts reach your phone when you're away", false)
}

let reauthTTL: TimeInterval = 600

let reauthLink = { (out: String) -> String? in
  guard let link = out.split(whereSeparator: \.isNewline).lazy.map({ $0.trimmingCharacters(in: .whitespaces) })
          .first(where: { $0.range(of: #"^https://accounts\.google\.com/\S+$"#, options: .regularExpression) != nil }),
        let url = URLComponents(string: link), url.scheme == "https", url.host == "accounts.google.com",
        url.port == nil, url.user == nil, url.password == nil, url.fragment == nil, url.percentEncodedPath == "/o/oauth2/auth" else { return nil }
  let query = url.queryItems ?? []
  let only = { (name: String, value: String) in query.filter { $0.name == name }.map(\.value) == [value] }
  return only("client_id", "32555940559.apps.googleusercontent.com") && only("redirect_uri", "https://sdk.cloud.google.com/authcode.html")
    ? link : nil
}

let isAccount = { (account: String) -> Bool in
  account.range(of: #"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]+$"#, options: .regularExpression) != nil
}

let isReauthCommand = { (command: String, account: String) -> Bool in
  isAccount(account) && ["gcloud", "gcloud.py"].contains { command.contains("\($0) auth login \(account) --no-launch-browser") }
}

let hostOK = { (host: String?, dnsName: String?) -> Bool in
  guard let host = host?.lowercased(), let name = dnsName?.lowercased(), !name.isEmpty else { return false }
  return host == name || host == "\(name):\(servePort)"
}

let fetchSiteOK = { (site: String?) -> Bool in site.map { ["same-origin", "none"].contains($0.lowercased()) } ?? true }

let isSignInCode = { (code: String) -> Bool in
  code.range(of: "^[A-Za-z0-9/_.-]{10,255}$", options: .regularExpression) != nil
}

let signInPage = { (id: String, account: String, link: String, token: String, secondsLeft: TimeInterval, error: String?) -> String in
  page("gcloud sign-in", """
    <p class="meta">gcloud sign-in</p><h1>\(htmlEscape(account))</h1><p class="time">\(timeLeftText(secondsLeft))</p>\
    <a class="go" href="\(htmlEscape(link))" rel="noreferrer noopener" target="_blank">Open Google sign-in</a>\
    <p class="note">Only use a link that you opened from this page.</p>\
    \(error.map { "<p class=\"warn\" role=\"alert\">\(htmlEscape($0))</p>" } ?? "")\
    <form class="code" method="post" action="/s/\(htmlEscape(id))"><label for="code">Code from Google</label>\
    <input id="code" name="code" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" inputmode="text" required>\
    <input type="hidden" name="token" value="\(htmlEscape(token))"><button class="send" type="submit">Send code</button></form>
    """)
}

let signInResultPage = { (account: String, signedIn: Bool, error: String) -> String in
  if signedIn { return messagePage("Signed in as \(account). You can close this.") }
  let detail = error.trimmingCharacters(in: .whitespacesAndNewlines)
  return page("Sign-in didn't finish", """
    <h1>Sign-in didn't finish</h1><pre>\(htmlEscape(String((detail.isEmpty ? "No details from reauth." : detail).prefix(500))))</pre>\
    <p class="time">Start again with reauth start on the Mac.</p>
    """)
}

let signInAlert = { (account: String, id: String, host: String?) -> Alert in
  Alert(title: "gcloud sign-in needed", body: "\(account). Tap to sign in.", priority: 5, tags: "key",
        click: host.map { "https://\($0):\(servePort)/s/\(id)" })
}

let signInLogLine = { (date: Date, account: String, signedIn: Bool, login: String) -> String in
  [ISO8601DateFormatter().string(from: date), "gcloud sign-in", account, signedIn ? "signed in" : "failed", login]
    .map { $0.components(separatedBy: .controlCharacters).joined(separator: " ") }.joined(separator: "\t") + "\n"
}

let signInLastText = { (account: String, signedIn: Bool, clock: String) -> String in
  "Last: \(signedIn ? "signed in" : "sign-in failed for") \(account.prefix(40)) \u{00B7} \(clock)"
}
