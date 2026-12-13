import AppKit
import IOKit.ps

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

  func applicationDidFinishLaunching(_: Notification) {
    item.button?.target = self
    item.button?.action = #selector(clicked)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
    tick()
  }

  func tick() {
    let b = battery()
    let d = decide(readEnabled() ? .always : .off, b.onBattery, b.percent, false, 0)
    if !d.block && readEnabled() { setEnabled(false) }
    refresh()
  }

  var steam: CGFloat = -1
  var animation: Timer?

  func refresh() {
    let on = readEnabled()
    item.button?.toolTip = on ? "Lid closed: stays awake (click to turn off)" : "Lid closed: sleeps (click to keep awake)"
    item.button?.setAccessibilityLabel(on ? "Double Espresso on" : "Double Espresso off")
    let target: CGFloat = on ? 1 : 0
    guard steam >= 0 else { steam = target; item.button?.image = espressoIcon(steam); return }
    animation?.invalidate()
    animation = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
      guard let self else { return t.invalidate() }
      steam += (target > steam ? 1 : -1) / 15
      if abs(steam - target) < 0.05 { steam = target; t.invalidate() }
      item.button?.image = espressoIcon(steam)
    }
  }

  @objc func clicked() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      let menu = NSMenu()
      menu.addItem(withTitle: "Quit Double Espresso", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
      item.menu = menu
      item.button?.performClick(nil)
      item.menu = nil
      return
    }
    setEnabled(!readEnabled())
    refresh()
  }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
