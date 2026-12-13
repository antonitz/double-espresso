import AppKit
import IOKit.ps

let homeDir = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
let settingsPath = homeDir + "/.claude/settings.json"
let stateDir = homeDir + "/.double-espresso"

let writeSettings = { (settings: [String: Any]) throws -> Void in
  let out = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
  try FileManager.default.createDirectory(atPath: (settingsPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
  try out.write(to: URL(fileURLWithPath: settingsPath), options: .atomic)
}

if CommandLine.arguments.contains("--remove-hooks") {
  guard let parsed = parseSettings(FileManager.default.contents(atPath: settingsPath)) else {
    FileHandle.standardError.write(Data("settings.json is not valid JSON; left unchanged\n".utf8))
    exit(1)
  }
  if FileManager.default.fileExists(atPath: settingsPath) {
    do { try writeSettings(removingHooks(parsed)) } catch {
      FileHandle.standardError.write(Data("could not write settings.json: \(error.localizedDescription)\n".utf8))
      exit(1)
    }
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

let readEnabled = { () -> Bool in isSleepDisabled(run(["/usr/bin/pmset", "-g"])) }
let setEnabled = { (on: Bool) -> Void in
  _ = run(["/usr/bin/sudo", "-n", "/usr/bin/pmset", "-a", "disablesleep", on ? "1" : "0"])
}

let battery = { () -> (onBattery: Bool, percent: Int) in
  let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
  let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
  guard let src = list.first,
        let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any]
  else { return (false, 100) }
  return (d[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
          d[kIOPSCurrentCapacityKey] as? Int ?? 100)
}

final class App: NSObject, NSApplicationDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let defaults = UserDefaults.standard
  var activity: NSObjectProtocol?
  var status = ""

  lazy var mode: Mode = {
    if let stored = defaults.string(forKey: "mode"), let m = Mode(rawValue: stored) { return m }
    return readEnabled() ? .always : .off
  }() {
    didSet { defaults.set(mode.rawValue, forKey: "mode") }
  }

  lazy var lastOn: Mode = Mode(rawValue: defaults.string(forKey: "lastOnMode") ?? "") ?? .always {
    didSet { defaults.set(lastOn.rawValue, forKey: "lastOnMode") }
  }

  func applicationDidFinishLaunching(_: Notification) {
    activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keep checking agent activity")
    item.button?.target = self
    item.button?.action = #selector(clicked)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
    tick()
  }

  func applicationWillTerminate(_: Notification) {
    if readEnabled() { setEnabled(false) }
  }

  func workingCount() -> Int {
    let fm = FileManager.default
    let dir = stateDir + "/active"
    let now = Date()
    var ages: [TimeInterval] = []
    for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] {
      let path = dir + "/" + name
      guard let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date else { continue }
      let age = now.timeIntervalSince(modified)
      if age >= sessionMaxAge { try? fm.removeItem(atPath: path) } else { ages.append(age) }
    }
    return workingSessions(ages)
  }

  var steam: CGFloat = -1
  var animation: Timer?
  var level: CGFloat = 0

  func tick() {
    try? FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: stateDir + "/heartbeat", contents: nil)
    let b = battery()
    let hot = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
    let d = decide(mode, b.onBattery, b.percent, hot, workingCount(), false)
    mode = d.mode
    if d.block != readEnabled() { setEnabled(d.block) }
    status = d.status
    level = CGFloat(steamLevel(mode, d.block))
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

  func hooksReady() -> Bool {
    let fm = FileManager.default
    let existing = fm.contents(atPath: settingsPath)
    if let text = existing.flatMap({ String(data: $0, encoding: .utf8) }), text.contains(hookMarker) { return true }
    guard let parsed = parseSettings(existing) else {
      _ = alert("Couldn't read settings", "Couldn't read ~/.claude/settings.json (it isn't valid JSON). Nothing was changed.")
      return false
    }
    guard alert("Add Claude Code hooks?",
                "This adds 4 small hooks to ~/.claude/settings.json so Double Espresso can tell when Claude Code is working. A backup is saved as settings.json.double-espresso-backup.",
                buttons: ["Add hooks", "Cancel"]) else { return false }
    let hookPath = stateDir + "/hook.sh"
    let updated = addingHooks(parsed, hookPath)
    guard let bundled = Bundle.main.path(forResource: "hook", ofType: "sh"),
          let out = try? JSONSerialization.data(withJSONObject: updated, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
          String(data: out, encoding: .utf8)?.contains(hookMarker) == true
    else {
      _ = alert("Couldn't add hooks", "Couldn't add hooks: ~/.claude/settings.json has an unexpected hooks layout. Nothing was changed.")
      return false
    }
    do {
      try fm.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
      try? fm.removeItem(atPath: hookPath)
      try fm.copyItem(atPath: bundled, toPath: hookPath)
      if existing != nil {
        let backup = settingsPath + ".double-espresso-backup"
        try? fm.removeItem(atPath: backup)
        try fm.copyItem(atPath: settingsPath, toPath: backup)
      }
      try writeSettings(updated)
      return true
    } catch {
      _ = alert("Couldn't add hooks", "Couldn't add hooks: \(error.localizedDescription) Nothing was changed.")
      return false
    }
  }

  func setMode(_ new: Mode) {
    if new == mode { return }
    if new == .agents && !hooksReady() { return }
    mode = new
    if new != .off { lastOn = new }
    tick()
  }

  @objc func pick(_ sender: NSMenuItem) {
    if let raw = sender.representedObject as? String, let m = Mode(rawValue: raw) { setMode(m) }
  }

  @objc func clicked() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      let menu = NSMenu()
      for (m, title) in [(Mode.off, "Off"), (.always, "Always awake with lid closed"), (.agents, "Awake while Claude Code is working")] {
        let mi = menu.addItem(withTitle: title, action: #selector(pick(_:)), keyEquivalent: "")
        mi.target = self
        mi.representedObject = m.rawValue
        mi.state = m == mode ? .on : .off
      }
      menu.addItem(.separator())
      let line = NSMenuItem(title: status, action: nil, keyEquivalent: "")
      line.isEnabled = false
      menu.addItem(line)
      menu.addItem(.separator())
      menu.addItem(withTitle: "Quit Double Espresso", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
      item.menu = menu
      item.button?.performClick(nil)
      item.menu = nil
      return
    }
    setMode(toggled(mode, lastOn))
  }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
