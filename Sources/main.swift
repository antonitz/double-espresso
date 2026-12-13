import AppKit
import IOKit.ps
import SwiftUI

let homeDir = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
let stateDir = homeDir + "/.double-espresso"
let backupPath = homeDir + "/.claude/settings.json.double-espresso-backup"
let settingsFile = { () -> URL in URL(fileURLWithPath: homeDir + "/.claude/settings.json").resolvingSymlinksInPath() }

let writeSettings = { (target: URL, out: Data, backup: Data?) throws -> Void in
  let fm = FileManager.default
  let perms = (try? fm.attributesOfItem(atPath: target.path))?[.posixPermissions]
  let mask = umask(0o077)
  defer { umask(mask) }
  try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
  if let backup = backup { try backup.write(to: URL(fileURLWithPath: backupPath), options: .atomic) }
  try out.write(to: target, options: .atomic)
  if let perms = perms { try fm.setAttributes([.posixPermissions: perms], ofItemAtPath: target.path) }
}

if CommandLine.arguments.contains("--remove-hooks") {
  let target = settingsFile()
  guard let data = FileManager.default.contents(atPath: target.path),
        String(decoding: data, as: UTF8.self).contains(hookMarker) else { exit(0) }
  guard let parsed = parseSettings(data), let out = settingsData(removingHooks(parsed)) else {
    FileHandle.standardError.write(Data("settings.json is not valid JSON; left unchanged\n".utf8))
    exit(1)
  }
  do { try writeSettings(target, out, nil) } catch {
    FileHandle.standardError.write(Data("could not write settings.json: \(error.localizedDescription)\n".utf8))
    exit(1)
  }
  exit(0)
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
    model.quit = { NSApp.terminate(nil) }
    popover.behavior = .transient
    popover.delegate = self
    popover.contentViewController = NSHostingController(rootView: PanelView(model: model))
    let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer, forMode: .common)
    if mode == .agents { _ = installHook() }
    tick()
  }

  func applicationWillTerminate(_: Notification) {
    if readEnabled() { setEnabled(false) }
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

  var steam: CGFloat = -1
  var animation: Timer?
  var level: CGFloat = 0

  func tick() {
    try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: stateDir + "/heartbeat", contents: nil)
    let b = battery()
    let thermal = ProcessInfo.processInfo.thermalState
    let hot = [.serious, .critical].contains(thermal)
    let working = sessions()
    if mode == .always && timerExpired(alwaysUntil, Date()) { mode = .off }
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
    level = CGFloat(steamLevel(mode, d.block))
    model.mode = mode
    model.lastOn = lastOn
    model.decision = d
    model.sessions = working
    model.hasBattery = b.present
    model.onBattery = b.onBattery
    model.charging = b.charging
    model.percent = b.percent
    model.thermal = thermal
    model.alwaysFor = alwaysFor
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

  func alert(_ title: String, _ text: String, buttons: [String] = ["OK"]) -> Bool {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = text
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

  func hooksReady() -> Bool {
    guard installHook() else {
      _ = alert("Couldn't add hooks", "Double Espresso is missing a file. Reinstall it, then try again.")
      return false
    }
    let hookPath = stateDir + "/hook.sh"
    let read = { () -> (target: URL, data: Data?, out: Data?)? in
      let target = settingsFile()
      let data = FileManager.default.contents(atPath: target.path)
      if let text = data.map({ String(decoding: $0, as: UTF8.self) }), text.contains(hookMarker) { return (target, data, nil) }
      guard let parsed = parseSettings(data) else {
        _ = self.alert("Couldn't read settings", "~/.claude/settings.json isn't valid JSON. Nothing was changed.")
        return nil
      }
      guard let out = hookedSettings(parsed, hookPath) else {
        _ = self.alert("Couldn't add hooks", "~/.claude/settings.json has an unexpected hooks layout. Nothing was changed.")
        return nil
      }
      return (target, data, out)
    }
    guard let first = read() else { return false }
    if first.out == nil { return true }
    guard alert("Add Claude Code hooks?",
                "This adds 4 small hooks to ~/.claude/settings.json so Double Espresso can tell when Claude Code is working. A backup is saved as settings.json.double-espresso-backup.",
                buttons: ["Add hooks", "Cancel"]) else { return false }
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
    if new == .agents && mode != .agents && !hooksReady() { return tick() }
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
