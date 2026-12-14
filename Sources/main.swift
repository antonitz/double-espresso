import AppKit
import CoreImage
import IOKit.ps
import SwiftUI

let homeDir = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
let stateDir = homeDir + "/.double-espresso"
let hookTargets = [claudeHooks, codexHooks]
let settingsFile = { (target: HookTarget) -> URL in URL(fileURLWithPath: homeDir + target.path).resolvingSymlinksInPath() }
let isInstalled = { (target: HookTarget) -> Bool in
  FileManager.default.fileExists(atPath: (homeDir + target.path as NSString).deletingLastPathComponent)
}
let shownPath = { (target: HookTarget) -> String in "~" + target.path }
let hookStateOf = { (target: HookTarget) -> HookState in
  let data = FileManager.default.contents(atPath: settingsFile(target).path)
  return hookState(parseSettings(data) ?? [:], stateDir + "/hook.sh", target)
}

let writeSettings = { (target: URL, out: Data, backup: Data?) throws -> Void in
  let fm = FileManager.default
  let perms = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions]
  let mask = umask(0o077)
  defer { umask(mask) }
  try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
  if let backup = backup { try backup.write(to: URL(fileURLWithPath: target.path + ".double-espresso-backup"), options: .atomic) }
  try out.write(to: target, options: .atomic)
  if let perms = perms { try fm.setAttributes([.posixPermissions: perms], ofItemAtPath: target.path) }
}

if CommandLine.arguments.contains("--remove-hooks") {
  var status: Int32 = 0
  for hookTarget in hookTargets {
    let target = settingsFile(hookTarget)
    guard let data = FileManager.default.contents(atPath: target.path),
          String(decoding: data, as: UTF8.self).contains(hookMarker) else { continue }
    guard let parsed = parseSettings(data), let out = settingsData(removingHooks(parsed)) else {
      FileHandle.standardError.write(Data("\(target.lastPathComponent) is not valid JSON; left unchanged\n".utf8))
      status = 1
      continue
    }
    do { try writeSettings(target, out, nil) } catch {
      FileHandle.standardError.write(Data("could not write \(target.lastPathComponent): \(error.localizedDescription)\n".utf8))
      status = 1
    }
  }
  exit(status)
}

let run = { (args: [String]) -> String in
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: args[0])
  p.arguments = Array(args.dropFirst())
  p.standardOutput = pipe
  try? p.run()
  p.waitUntilExit()
  return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
}

let topicPath = stateDir + "/alerts-topic"

let storedTopic = { () -> String? in
  (try? String(contentsOfFile: topicPath, encoding: .utf8)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
}

let saveTopic = { (topic: String) -> Bool in
  let mask = umask(0o077)
  defer { umask(mask) }
  try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
  return FileManager.default.createFile(atPath: topicPath, contents: Data(topic.utf8), attributes: [.posixPermissions: 0o600])
}

let clock = { (date: Date) -> String in
  let f = DateFormatter()
  f.timeStyle = .short
  return f.string(from: date)
}

let readEnabled = { () -> Bool in isSleepDisabled(run(["/usr/bin/pmset", "-g"])) }
let setEnabled = { (on: Bool) -> Void in
  _ = run(["/usr/bin/sudo", "-n", "/usr/bin/pmset", "-a", "disablesleep", on ? "1" : "0"])
}

let battery = { () -> (present: Bool, onBattery: Bool, charging: Bool, percent: Int) in
  let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
  let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
  guard let d = list.lazy
    .compactMap({ IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] })
    .first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType })
  else { return (false, false, false, 100) }
  return (true, d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
          d[kIOPSIsChargingKey] as? Bool ?? false, d[kIOPSCurrentCapacityKey] as? Int ?? 100)
}

let setFlag = { (path: String, contents: String?) -> Void in
  guard let contents = contents else { try? FileManager.default.removeItem(atPath: path); return }
  if (try? String(contentsOfFile: path, encoding: .utf8)) != contents {
    FileManager.default.createFile(atPath: path, contents: Data(contents.utf8), attributes: [.posixPermissions: 0o600])
  }
}

let idleSeconds = { () -> TimeInterval in
  CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

let qrImage = { (text: String) -> NSImage? in
  guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
  filter.setValue(Data(text.utf8), forKey: "inputMessage")
  guard let code = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)) else { return nil }
  let rep = NSCIImageRep(ciImage: code.composited(over: CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -24, dy: -24))))
  let image = NSImage(size: rep.size)
  image.addRepresentation(rep)
  return image
}

let testAlert = Alert(title: "Double Espresso", body: "Phone alerts are on.", priority: 3, tags: "coffee")

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let defaults = UserDefaults.standard
  let model = PanelModel()
  let popover = NSPopover()
  var activity: NSObjectProtocol?
  var popoverClosed = Date.distantPast
  var status = ""
  var applyFailed = Date.distantPast

  lazy var mode: Mode = {
    if let stored = defaults.string(forKey: "mode"), let m = Mode(rawValue: stored) { return m }
    return readEnabled() ? .always : .off
  }() {
    didSet { if mode != oldValue { defaults.set(mode.rawValue, forKey: "mode") } }
  }

  lazy var lastOn: Mode = Mode(rawValue: defaults.string(forKey: "lastOnMode") ?? "") ?? .always {
    didSet { if lastOn != oldValue { defaults.set(lastOn.rawValue, forKey: "lastOnMode") } }
  }

  lazy var batteryOff: Bool = defaults.bool(forKey: "batteryOff") {
    didSet { if batteryOff != oldValue { defaults.set(batteryOff, forKey: "batteryOff") } }
  }

  lazy var alwaysUntil: Date? = defaults.object(forKey: "alwaysUntil") as? Date {
    didSet { if alwaysUntil != oldValue { defaults.set(alwaysUntil, forKey: "alwaysUntil") } }
  }

  lazy var alertsOn: Bool = defaults.bool(forKey: "alertsOn") {
    didSet { if alertsOn != oldValue { defaults.set(alertsOn, forKey: "alertsOn") } }
  }

  lazy var approvalsOn: Bool = defaults.bool(forKey: "approvalsOn") {
    didSet { if approvalsOn != oldValue { defaults.set(approvalsOn, forKey: "approvalsOn") } }
  }

  lazy var approvalsClaude: Bool = defaults.bool(forKey: "approvalsClaude") {
    didSet { if approvalsClaude != oldValue { defaults.set(approvalsClaude, forKey: "approvalsClaude") } }
  }

  let approvals = Approvals(stateDir: stateDir)
  var serveError: String?

  var lastAlertState: AlertState?

  lazy var alwaysFor: Int = defaults.integer(forKey: "alwaysFor") {
    didSet { if alwaysFor != oldValue { defaults.set(alwaysFor, forKey: "alwaysFor") } }
  }

  func applicationDidFinishLaunching(_: Notification) {
    activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keep checking agent activity")
    item.button?.target = self
    item.button?.action = #selector(clicked)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    model.setMode = { [weak self] in self?.setMode($0) }
    model.setTimer = { [weak self] in self?.setTimer($0) }
    model.connect = { [weak self] name in
      guard let self, let target = targets().first(where: { $0.name == name }) else { return }
      _ = hooksReady(target)
      tick()
    }
    model.setAlerts = { [weak self] in self?.setAlerts($0) }
    model.copyTopic = { [weak self] in self?.copyTopic() }
    model.sendTest = { [weak self] in self?.send(testAlert) }
    model.setApprovals = { [weak self] in self?.setApprovals($0) }
    model.setApprovalsClaude = { [weak self] in self?.setApprovalsClaude($0) }
    approvals.onNew = { [weak self] in
      guard let self else { return }
      send(approvalAlert($0, approvals.host))
    }
    approvals.onSignIn = { [weak self] in
      guard let self else { return }
      send(signInAlert($0.account, $0.id, approvals.host))
    }
    approvals.onDecision = { [weak self] in self?.showApprovals() }
    model.quit = { NSApp.terminate(nil) }
    popover.behavior = .transient
    popover.delegate = self
    popover.contentViewController = NSHostingController(rootView: PanelView(model: model))
    let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer, forMode: .common)
    if mode == .agents || approvalsOn { _ = installHook() }
    if approvalsOn {
      approvals.start()
      DispatchQueue.global().async { [weak self] in
        let served = serve()
        DispatchQueue.main.async {
          self?.serveError = served.status == 0 ? nil : shortReason(served.err.isEmpty ? String(decoding: served.out, as: UTF8.self) : served.err)
          self?.showApprovals()
        }
      }
    }
    tick()
  }

  func applicationWillTerminate(_: Notification) {
    if readEnabled() { setEnabled(false) }
    if approvalsOn, let cli = tailscaleCLI() { _ = runTool([cli, "serve", "--https=\(servePort)", "off"]) }
    approvals.stop()
  }

  func targets() -> [HookTarget] {
    [approvalsOn && approvalsClaude ? claudeApproveHooks : claudeHooks, codexHooks]
  }

  func sessions() -> [Session] {
    let fm = FileManager.default
    let dir = stateDir + "/active"
    let markers = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).compactMap { name -> Marker? in
      let path = dir + "/" + name
      guard let attributes = try? fm.attributesOfItem(atPath: path),
            let modified = attributes[.modificationDate] as? Date else { return nil }
      let contents = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
      return (name, contents, attributes[.creationDate] as? Date, modified)
    }
    let result = sessionRows(markers, Date())
    result.stale.forEach { try? fm.removeItem(atPath: dir + "/" + $0) }
    return result.rows
  }

  func claudeSessions() -> [[String: Any]] {
    let dir = homeDir + "/.claude/sessions"
    return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".json") }.compactMap { name in
      FileHandle(forReadingAtPath: dir + "/" + name).flatMap { (try? JSONSerialization.jsonObject(with: $0.readData(ofLength: 65536))) as? [String: Any] }
    }
  }

  func asks() -> [Alert] {
    let fm = FileManager.default
    let dir = stateDir + "/asks"
    let found = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).compactMap { name -> Alert? in
      let path = dir + "/" + name
      defer { try? fm.removeItem(atPath: path) }
      guard (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular else { return nil }
      let cwd = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
      return askAlert(name, cwd, name.hasPrefix("codex-") ? "" : claudeSessionLink(claudeSessions(), name))
    }
    return Array(found.prefix(5))
  }

  func send(_ alert: Alert) {
    guard let topic = storedTopic() else { return }
    guard let url = alertURL(defaults.string(forKey: "ntfyServer") ?? "https://ntfy.sh", topic) else {
      model.alertError = "Alert server must use https"
      return
    }
    var request = URLRequest(url: url, timeoutInterval: 10)
    request.httpMethod = "POST"
    request.setValue(alert.title, forHTTPHeaderField: "Title")
    request.setValue(String(alert.priority), forHTTPHeaderField: "Priority")
    request.setValue(alert.tags, forHTTPHeaderField: "Tags")
    if let click = alert.click { request.setValue(click, forHTTPHeaderField: "Click") }
    request.httpBody = Data(alert.body.utf8)
    URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
      let sent = error == nil && (response as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } == true
      DispatchQueue.main.async { self?.model.alertError = sent ? nil : "Last alert didn't send" }
    }.resume()
  }

  func setAlerts(_ on: Bool) {
    defer { tick() }
    guard on else { alertsOn = false; return }
    if storedTopic() != nil { alertsOn = true; return }
    var bytes = [UInt8](repeating: 0, count: 16)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return }
    let topic = ntfyTopic(bytes)
    guard alert("Turn on phone alerts?",
                "Install the free ntfy app on your phone and subscribe to this topic:\n\n\(topic)\n\nAnyone who knows the topic can read your alerts. Alerts only say which agent and folder, never code or prompts.",
                buttons: ["Copy topic & turn on", "Cancel"]) else { return }
    guard saveTopic(topic) else {
      _ = alert("Couldn't turn on phone alerts", "The topic couldn't be saved.")
      return
    }
    copyTopic()
    alertsOn = true
    send(testAlert)
  }

  func copyTopic() {
    guard let topic = storedTopic() else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
    NSPasteboard.general.setString(topic, forType: .string)
  }

  var steam: CGFloat = -1
  var animation: Timer?
  var level: CGFloat = 0

  func tick() {
    try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: stateDir + "/heartbeat", contents: nil)
    setFlag(stateDir + "/away", isAway(idleSeconds()) ? "" : nil)
    setFlag(stateDir + "/approvals-on", approvalsOn ? (approvalsClaude ? "codex claude\n" : "codex\n") : nil)
    if approvalsOn { approvals.tick() }
    let b = battery()
    let thermal = ProcessInfo.processInfo.thermalState
    let hot = [.serious, .critical].contains(thermal)
    let working = sessions()
    var timerEnded = false
    if mode == .always && timerExpired(alwaysUntil, Date()) { mode = .off; timerEnded = true }
    let wanted = decide(mode, b.onBattery, b.percent, hot, working.count, batteryOff)
    batteryOff = nextBatteryOff(mode, wanted.mode, batteryOff, false)
    mode = wanted.mode
    if mode != .always { alwaysUntil = nil; alwaysFor = 0 }
    var actual = readEnabled()
    if wanted.block != actual && Date().timeIntervalSince(applyFailed) >= 60 {
      setEnabled(wanted.block)
      actual = readEnabled()
      applyFailed = actual == wanted.block ? .distantPast : Date()
    }
    var d = applied(wanted, actual)
    if let until = alwaysUntil, d == wanted, d.block {
      d = Decision(block: true, mode: d.mode, status: d.status, detail: timerDetail(until, Date(), clock(until)))
    }
    status = d.status
    let state = AlertState(mode: mode, working: working.count, pausedHot: wanted.status == "Paused: Mac is hot", batteryOff: batteryOff, timerEnded: timerEnded)
    let pending = alerts(lastAlertState, state) + asks()
    lastAlertState = state
    if alertsOn { pending.forEach(send) }
    level = CGFloat(steamLevel(mode, d.block))
    model.mode = mode
    model.lastOn = lastOn
    model.decision = d
    model.sessions = working
    model.hooks = targets().filter(isInstalled).compactMap { target in
      let state = hookStateOf(target)
      return state == .complete ? nil : HookRow(name: target.name, partial: state == .partial)
    }
    model.hasBattery = b.present
    model.onBattery = b.onBattery
    model.charging = b.charging
    model.percent = b.percent
    model.thermal = thermal
    model.alwaysFor = alwaysFor
    model.alertsOn = alertsOn
    showApprovals()
    DispatchQueue.main.async { [self] in fitPopover() }
    refresh()
  }

  func refresh() {
    item.button?.toolTip = "Double Espresso: " + status
    item.button?.setAccessibilityLabel("Double Espresso: " + status)
    let target = level
    guard steam >= 0 else { steam = target; item.button?.image = espressoIcon(steam); return }
    animation?.invalidate()
    animation = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
      guard let self else { return t.invalidate() }
      steam += (target > steam ? 1 : -1) / 15
      if abs(steam - target) < 0.05 { steam = target; t.invalidate() }
      item.button?.image = espressoIcon(steam)
    }
  }

  func showApprovals() {
    model.approvalsOn = approvalsOn
    model.approvalsClaude = approvalsClaude
    model.approvalStatus = approvalStatusText(approvals.tailscaleOK, approvals.serverOK, serveError, approvals.last)
    model.reauth = approvals.reauth != nil
  }

  func setApprovals(_ on: Bool) {
    defer { tick() }
    guard on else {
      if let cli = tailscaleCLI() { _ = runTool([cli, "serve", "--https=\(servePort)", "off"]) }
      approvals.denyAll()
      approvals.stop()
      approvalsOn = false
      return
    }
    guard tailscaleCLI() != nil else {
      if alert("Phone approvals need Tailscale",
               "Tailscale is a free private network for your own devices. Install it on this Mac and on your phone, sign in to the same account on both, then turn this on again.",
               buttons: ["Get Tailscale", "Cancel"]) {
        NSWorkspace.shared.open(URL(string: "https://tailscale.com/download")!)
      }
      return
    }
    guard alert("Approve agent prompts from your phone?",
                "Double Espresso will serve a private approval page on your Tailscale network (tailscale serve, never public). When you've been away from the Mac for 2 minutes, Codex permission prompts go to your phone through ntfy; the command itself only appears on that private page. Commands with sudo, rm -rf, force pushes and similar can only be approved at the Mac. That list is a safety net, not a guarantee: read what you approve. Keep network access off in Codex's sandbox (the default).",
                buttons: ["Turn on", "Cancel"]) else { return }
    if !alertsOn { setAlerts(true) }
    guard alertsOn, let topic = storedTopic() else { return }
    let served = serve()
    guard served.status == 0 else {
      let output = served.err.isEmpty ? String(decoding: served.out, as: UTF8.self) : served.err
      _ = alert("Couldn't start tailscale serve",
                "\(output.trimmingCharacters(in: .whitespacesAndNewlines))\n\nThe usual cause is that HTTPS certificates aren't turned on for your tailnet. Turn them on in the Tailscale admin console (DNS page), then try again.")
      return
    }
    guard installHook() else {
      _ = alert("Couldn't turn on phone approvals", "Double Espresso is missing a file. Reinstall it, then try again.")
      return
    }
    if isInstalled(codexHooks) && hookStateOf(codexHooks) != .complete { _ = hooksReady(codexHooks) }
    serveError = nil
    approvalsOn = true
    approvals.start()
    if let url = alertURL(defaults.string(forKey: "ntfyServer") ?? "https://ntfy.sh", topic), let image = qrImage(url.absoluteString) {
      let view = NSImageView(frame: NSRect(origin: .zero, size: image.size))
      view.image = image
      view.setAccessibilityLabel("QR code for your ntfy topic")
      _ = alert("Phone approvals are on", "Scan with your phone's camera, then subscribe in the ntfy app.", accessory: view)
    }
  }

  func setApprovalsClaude(_ on: Bool) {
    defer { tick() }
    if on && isInstalled(claudeApproveHooks) && hookStateOf(claudeApproveHooks) != .complete && !hooksReady(claudeApproveHooks) { return }
    approvalsClaude = on
  }

  func alert(_ title: String, _ text: String, buttons: [String] = ["OK"], accessory: NSView? = nil) -> Bool {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = text
    a.accessoryView = accessory
    buttons.forEach { a.addButton(withTitle: $0) }
    NSApp.activate(ignoringOtherApps: true)
    return a.runModal() == .alertFirstButtonReturn
  }

  func installHook() -> Bool {
    let fm = FileManager.default
    let hookPath = stateDir + "/hook.sh"
    guard let bundled = Bundle.main.path(forResource: "hook", ofType: "sh") else { return false }
    let temp = stateDir + "/.hook.sh.\(ProcessInfo.processInfo.processIdentifier)"
    try? fm.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    try? fm.removeItem(atPath: temp)
    guard (try? fm.copyItem(atPath: bundled, toPath: temp)) != nil,
          rename(temp, hookPath) == 0 else { try? fm.removeItem(atPath: temp); return false }
    return true
  }

  func hooksReady(_ hookTarget: HookTarget) -> Bool {
    guard installHook() else {
      _ = alert("Couldn't add hooks", "Double Espresso is missing a file. Reinstall it, then try again.")
      return false
    }
    let hookPath = stateDir + "/hook.sh"
    let path = shownPath(hookTarget)
    let read = { () -> (target: URL, data: Data?, out: Data?, partial: Bool)? in
      let target = settingsFile(hookTarget)
      let data = FileManager.default.contents(atPath: target.path)
      guard let parsed = parseSettings(data) else {
        _ = self.alert("Couldn't read settings", "\(path) isn't valid JSON. Nothing was changed.")
        return nil
      }
      let state = hookState(parsed, hookPath, hookTarget)
      if state == .complete { return (target, data, nil, false) }
      guard let out = hookedSettings(parsed, hookPath, hookTarget) else {
        _ = self.alert("Couldn't add hooks", "\(path) has an unexpected hooks layout. Nothing was changed.")
        return nil
      }
      return (target, data, out, state == .partial)
    }
    guard let first = read() else { return false }
    if first.out == nil { return true }
    let file = settingsFile(hookTarget).lastPathComponent
    guard alert("\(first.partial ? "Update" : "Add") \(hookTarget.name) hooks?",
                "\(first.partial ? "This updates Double Espresso's hooks in" : "This adds \(hookTarget.entries.count) small hooks to") \(path) so Double Espresso can tell when \(hookTarget.name) is working or needs you.\(hookTarget.note) A backup is saved as \(file).double-espresso-backup.",
                buttons: [first.partial ? "Update hooks" : "Add hooks", "Cancel"]) else { return false }
    guard let fresh = read() else { return false }
    guard let out = fresh.out else { return true }
    do {
      try writeSettings(fresh.target, out, fresh.data)
      return true
    } catch {
      _ = alert("Couldn't add hooks", "\(error.localizedDescription) Nothing was changed.")
      return false
    }
  }

  func setMode(_ new: Mode) {
    if new == .agents && mode != .agents {
      let installed = targets().filter(isInstalled)
      let connected = installed.contains { hookStateOf($0) != .none }
      if !connected && !hooksReady(installed.first ?? claudeHooks) { return tick() }
    }
    if new != .off { lastOn = new }
    batteryOff = nextBatteryOff(mode, new, batteryOff, true)
    mode = new
    applyFailed = .distantPast
    tick()
  }

  func setTimer(_ minutes: Int) {
    alwaysFor = minutes
    alwaysUntil = minutes == 0 ? nil : Date().addingTimeInterval(TimeInterval(minutes * 60))
    if mode == .always { tick() } else { setMode(.always) }
  }

  func fitPopover() {
    guard let size = popover.contentViewController?.view.fittingSize, size != popover.contentSize else { return }
    popover.contentSize = size
  }

  func popoverWillShow(_: Notification) {
    fitPopover()
  }

  func popoverDidClose(_: Notification) {
    popoverClosed = Date()
  }

  @objc func clicked() {
    guard let button = item.button else { return }
    if popover.isShown { popover.performClose(nil); return }
    // The click that closed the transient popover (mouse-down) must not reopen it (mouse-up).
    if Date().timeIntervalSince(popoverClosed) < 0.3 { return }
    tick()
    NSApp.activate(ignoringOtherApps: true)
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
  }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
