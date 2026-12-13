// Dev-only: renders PanelView states to PNGs without the menu bar.
// swiftc Sources/Core.swift Sources/Panel.swift Tests/snapshot.swift -o /tmp/snapshot && /tmp/snapshot <folder>
import AppKit
import SwiftUI

@main
enum Snapshot {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      FileHandle.standardError.write(Data("usage: snapshot <output folder>\n".utf8))
      exit(1)
    }
    let folder = CommandLine.arguments[1]
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    _ = NSApplication.shared

    let state = { (mode: Mode, configure: (PanelModel) -> Void) -> PanelModel in
      let m = PanelModel()
      m.mode = mode
      m.lastOn = mode == .off ? .always : mode
      m.onBattery = true
      m.percent = 82
      configure(m)
      let hot = [.serious, .critical].contains(m.thermal)
      m.decision = decide(m.mode, m.onBattery, m.percent, hot, m.sessions.count, mode == .off && m.percent < batteryCutoff)
      return m
    }

    let states: [(String, PanelModel)] = [
      ("off", state(.off) { _ in }),
      ("always", state(.always) { $0.onBattery = false; $0.percent = 100 }),
      ("always-charging", state(.always) { $0.onBattery = false; $0.charging = true; $0.percent = 64 }),
      ("agents-idle", state(.agents) { _ in }),
      ("agents-2-sessions", state(.agents) {
        $0.sessions = [
          Session(id: "a", name: "double-espresso", agent: "Claude", age: 4200),
          Session(id: "codex-b", name: "a-very-long-project-folder-name-that-truncates", agent: "Codex", age: 20),
        ]
        $0.hooks = [HookRow(name: "Codex", partial: false)]
      }),
      ("agents-update", state(.agents) { $0.hooks = [HookRow(name: "Claude Code", partial: true)] }),
      ("hot", state(.always) { $0.thermal = .serious }),
      ("off-hot", state(.off) { $0.thermal = .serious }),
      ("battery-off", state(.off) { $0.lastOn = .agents; $0.percent = 12 }),
      ("alerts-on", state(.agents) { $0.alertsOn = true }),
      ("alerts-error", state(.always) { $0.alertsOn = true; $0.alertError = "Last alert didn't send" }),
      ("approvals-ready", state(.agents) { $0.alertsOn = true; $0.approvalsOn = true }),
      ("approvals-last", state(.agents) {
        $0.alertsOn = true; $0.approvalsOn = true; $0.approvalsClaude = true
        $0.approvalStatus = approvalStatusText(true, true, nil, "Last: allowed git commit in my-repo \u{00B7} 5:02 PM")
      }),
      ("approvals-reauth", state(.agents) {
        $0.alertsOn = true; $0.approvalsOn = true; $0.reauth = true
        $0.approvalStatus = approvalStatusText(true, true, nil, signInLastText("antoni@smilingbowtie.com", true, "5:02 PM"))
      }),
      ("approvals-serve-failed", state(.agents) {
        $0.alertsOn = true; $0.approvalsOn = true
        $0.approvalStatus = approvalStatusText(true, true, "serve config denied", nil)
      }),
      ("approvals-no-tailscale", state(.always) {
        $0.alertsOn = true; $0.approvalsOn = true; $0.approvalStatus = approvalStatusText(false, true, nil, nil)
      }),
      ("no-battery", state(.always) { $0.hasBattery = false; $0.thermal = .fair }),
    ]
    let failed = state(.always) { $0.onBattery = false; $0.percent = 100 }
    failed.decision = applied(failed.decision, false)
    let stuck = state(.off) { _ in }
    stuck.decision = applied(stuck.decision, true)

    for (name, model) in states + [("couldnt-keep-awake", failed), ("couldnt-let-sleep", stuck)] {
      for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        let host = NSHostingView(rootView: PanelView(model: model))
        let size = host.fittingSize
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        host.frame = effect.bounds
        effect.addSubview(host)
        let window = NSWindow(contentRect: effect.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = effect
        effect.layoutSubtreeIfNeeded()
        effect.display()

        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        effect.cacheDisplay(in: effect.bounds, to: rep)
        let path = "\(folder)/\(name)-\(suffix).png"
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print(path)
      }
    }
  }
}
