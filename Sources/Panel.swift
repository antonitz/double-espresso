import SwiftUI

struct HookRow: Identifiable {
  let name: String
  let partial: Bool
  var id: String { name }
}

final class PanelModel: ObservableObject {
  @Published var mode: Mode = .off
  @Published var lastOn: Mode = .always
  @Published var decision = decide(.off, false, 100, false, 0, false)
  @Published var sessions: [Session] = []
  @Published var hooks: [HookRow] = []
  @Published var hasBattery = true
  @Published var onBattery = false
  @Published var charging = false
  @Published var percent = 100
  @Published var thermal: ProcessInfo.ThermalState = .nominal
  @Published var alwaysFor = 0
  @Published var alertsOn = false
  @Published var alertError: String?
  @Published var approvalsOn = false
  @Published var approvalsClaude = false
  @Published var approvalStatus = approvalStatusText(true, true, nil, nil)
  @Published var reauth = false
  var setMode: (Mode) -> Void = { _ in }
  var setTimer: (Int) -> Void = { _ in }
  var connect: (String) -> Void = { _ in }
  var setAlerts: (Bool) -> Void = { _ in }
  var copyTopic: () -> Void = {}
  var sendTest: () -> Void = {}
  var setApprovals: (Bool) -> Void = { _ in }
  var setApprovalsClaude: (Bool) -> Void = { _ in }
  var quit: () -> Void = {}

  var batteryLine: String { batteryText(onBattery, charging, percent) }
  var heatLine: String { heatText(thermal, mode != .off) }
}

private struct RowStyle: ButtonStyle {
  @State private var hovering = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hovering ? 0.07 : 0))
      )
      .contentShape(Rectangle())
      .onHover { hovering = $0 }
  }
}

private struct FocusRing: ViewModifier {
  @ViewBuilder func body(content: Content) -> some View {
    if #available(macOS 12, *) { content.modifier(Ring()) } else { content }
  }

  @available(macOS 12, *)
  private struct Ring: ViewModifier {
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
      content
        .focused($focused)
        .overlay(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Color.accentColor, lineWidth: 2)
            .opacity(focused ? 1 : 0)
        )
    }
  }
}

private struct Caption: View {
  let text: String

  var body: some View {
    Text(text.uppercased())
      .font(.system(size: 10, weight: .semibold))
      .foregroundColor(.secondary)
      .padding(.horizontal, 8)
      .accessibilityAddTraits(.isHeader)
  }
}

private struct InfoRow: View {
  let symbol: String
  let text: String
  var tint: Color = .secondary

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: symbol)
        .font(.system(size: 12))
        .foregroundColor(tint)
        .frame(width: 20)
      Text(text)
        .font(.system(size: 12))
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 8)
    .frame(minHeight: 24)
    .accessibilityElement(children: .combine)
  }
}

struct PanelView: View {
  @ObservedObject var model: PanelModel

  private var isOn: Binding<Bool> {
    Binding(get: { model.mode != .off }, set: { model.setMode($0 ? model.lastOn : .off) })
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
        .padding(.horizontal, 8)
        .padding(.bottom, 12)
      Divider().padding(.horizontal, 8)
      modes.padding(.vertical, 8)
      if model.mode == .agents {
        Divider().padding(.horizontal, 8)
        sessions.padding(.vertical, 8)
      }
      Divider().padding(.horizontal, 8)
      phoneAlerts.padding(.vertical, 8)
      Divider().padding(.horizontal, 8)
      phoneApprovals.padding(.vertical, 8)
      Divider().padding(.horizontal, 8)
      conditions.padding(.vertical, 10)
      Divider().padding(.horizontal, 8)
      quit.padding(.top, 6)
    }
    .padding(8)
    .padding(.vertical, 4)
    .frame(width: 300)
  }

  private var header: some View {
    let tint: Color = model.mode == .off ? .gray : .accentColor
    return HStack(alignment: .top, spacing: 10) {
      Image(systemName: "cup.and.saucer.fill")
        .font(.system(size: 15, weight: .medium))
        .foregroundColor(.white)
        .frame(width: 30, height: 30)
        .background(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(tint.opacity(model.mode != .off && !model.decision.block ? 0.55 : 1))
        )
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack {
          Text("Double Espresso")
            .font(.system(size: 13, weight: .semibold))
          Spacer(minLength: 8)
          Toggle("", isOn: isOn)
            .toggleStyle(SwitchToggleStyle())
            .labelsHidden()
            .accessibilityLabel("Keep the Mac awake with the lid closed")
        }
        .frame(height: 30)
        Text(model.decision.status)
          .font(.system(size: 12, weight: .medium))
        Text(model.decision.detail)
          .font(.system(size: 11))
          .foregroundColor(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var modes: some View {
    VStack(alignment: .leading, spacing: 2) {
      Caption(text: "Keep awake").padding(.bottom, 2)
      modeRow(.always, "Always", "Stays awake until you turn it off")
      if model.lastOn == .always { timerPicker }
      modeRow(.agents, "While an agent is working", "Claude Code or Codex · sleeps when done")
    }
  }

  private var timerPicker: some View {
    Picker("Keep awake for", selection: Binding(get: { model.alwaysFor }, set: { model.setTimer($0) })) {
      Text("Until I turn it off").tag(0)
      Text("1 hour").tag(60)
      Text("2 hours").tag(120)
      Text("4 hours").tag(240)
      Text("8 hours").tag(480)
    }
    .pickerStyle(MenuPickerStyle())
    .labelsHidden()
    .fixedSize()
    .accessibilityLabel("Keep awake for")
    .padding(.leading, 36)
  }

  private func modeRow(_ mode: Mode, _ title: String, _ detail: String) -> some View {
    let selected = model.lastOn == mode
    let on = model.mode != .off
    return Button(action: { model.setMode(mode) }) {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .font(.system(size: 13))
          .foregroundColor(selected && on ? .accentColor : .secondary)
          .frame(width: 20, height: 16)
        VStack(alignment: .leading, spacing: 1) {
          Text(title)
            .font(.system(size: 13))
            .foregroundColor(on ? .primary : .secondary)
          Text(detail)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
        Spacer(minLength: 0)
      }
    }
    .buttonStyle(RowStyle())
    .modifier(FocusRing())
    .accessibilityLabel("\(title): \(detail)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private var sessions: some View {
    VStack(alignment: .leading, spacing: 2) {
      Caption(text: "Agents").padding(.bottom, 2)
      if model.sessions.isEmpty {
        Text("No agents working")
          .font(.system(size: 12))
          .foregroundColor(.secondary)
          .padding(.leading, 36)
          .frame(minHeight: 24)
      }
      ForEach(model.sessions) { session in
        HStack(spacing: 8) {
          Image(systemName: "circle.fill")
            .font(.system(size: 7))
            .foregroundColor(.green)
            .frame(width: 20)
          VStack(alignment: .leading, spacing: 0) {
            Text(session.name)
              .font(.system(size: 12))
              .lineLimit(1)
              .truncationMode(.middle)
            Text(session.agent)
              .font(.system(size: 10))
              .foregroundColor(.secondary)
          }
          Spacer(minLength: 8)
          Text(workingText(session.age))
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
      }
      ForEach(model.hooks) { hook in
        let verb = hook.partial ? "Update" : "Connect"
        Button(action: { model.connect(hook.name) }) {
          HStack(spacing: 8) {
            Image(systemName: "link")
              .font(.system(size: 12))
              .foregroundColor(.secondary)
              .frame(width: 20)
            Text("\(hook.name) \u{00B7} \(verb)\u{2026}")
              .font(.system(size: 12))
            Spacer(minLength: 0)
          }
        }
        .buttonStyle(RowStyle())
        .modifier(FocusRing())
        .accessibilityLabel("\(verb) \(hook.name) hooks")
      }
    }
  }

  private var phoneAlerts: some View {
    VStack(alignment: .leading, spacing: 2) {
      Caption(text: "Phone alerts").padding(.bottom, 2)
      HStack {
        Text("Send alerts to my phone")
          .font(.system(size: 13))
        Spacer(minLength: 8)
        Toggle("", isOn: Binding(get: { model.alertsOn }, set: { model.setAlerts($0) }))
          .toggleStyle(SwitchToggleStyle())
          .labelsHidden()
          .accessibilityLabel("Send alerts to my phone")
      }
      .padding(.horizontal, 8)
      .frame(minHeight: 28)
      if model.alertsOn {
        HStack(spacing: 4) {
          Text("Via ntfy")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .padding(.leading, 8)
          Spacer(minLength: 8)
          smallButton("Copy topic", model.copyTopic)
          smallButton("Send test", model.sendTest)
        }
      }
      if model.alertsOn, let error = model.alertError {
        InfoRow(symbol: "exclamationmark.triangle", text: error, tint: .orange)
      }
    }
  }

  private var phoneApprovals: some View {
    VStack(alignment: .leading, spacing: 2) {
      Caption(text: "Phone approvals").padding(.bottom, 2)
      HStack {
        Text("Approve from my phone")
          .font(.system(size: 13))
        Spacer(minLength: 8)
        Toggle("", isOn: Binding(get: { model.approvalsOn }, set: { model.setApprovals($0) }))
          .toggleStyle(SwitchToggleStyle())
          .labelsHidden()
          .accessibilityLabel("Approve from my phone")
      }
      .padding(.horizontal, 8)
      .frame(minHeight: 28)
      if model.approvalsOn {
        HStack {
          VStack(alignment: .leading, spacing: 1) {
            Text("Also Claude Code")
              .font(.system(size: 12))
            Text("Only if you don't use the Claude app")
              .font(.system(size: 11))
              .foregroundColor(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 8)
          Toggle("", isOn: Binding(get: { model.approvalsClaude }, set: { model.setApprovalsClaude($0) }))
            .toggleStyle(SwitchToggleStyle())
            .labelsHidden()
            .accessibilityLabel("Also Claude Code. Only if you don't use the Claude app")
        }
        .padding(.leading, 36)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        InfoRow(
          symbol: model.approvalStatus.warning ? "exclamationmark.triangle" : "checkmark.shield",
          text: model.approvalStatus.text,
          tint: model.approvalStatus.warning ? .orange : .secondary)
        if model.reauth {
          InfoRow(symbol: "key", text: "gcloud sign-ins via reauth too", tint: .secondary)
        }
      }
    }
  }

  private func smallButton(_ title: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 11))
    }
    .buttonStyle(RowStyle())
    .modifier(FocusRing())
    .fixedSize()
    .accessibilityLabel(title)
  }

  private var conditions: some View {
    VStack(alignment: .leading, spacing: 2) {
      if model.hasBattery {
        InfoRow(
          symbol: model.onBattery ? (model.percent < 30 ? "battery.25" : "battery.100") : model.charging ? "bolt.fill" : "power",
          text: model.batteryLine,
          tint: model.onBattery && model.percent < batteryCutoff ? .red : .secondary)
      }
      InfoRow(
        symbol: "thermometer", text: model.heatLine,
        tint: [.serious, .critical].contains(model.thermal) ? .orange : .secondary)
    }
  }

  private var quit: some View {
    Button(action: model.quit) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 1) {
          Text("Quit Double Espresso").font(.system(size: 13))
          Text("Sleep goes back to normal")
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
        Spacer(minLength: 8)
        Text("\u{2318}Q")
          .font(.system(size: 12))
          .foregroundColor(.secondary)
      }
    }
    .buttonStyle(RowStyle())
    .modifier(FocusRing())
    .keyboardShortcut("q")
    .accessibilityLabel("Quit Double Espresso. Sleep goes back to normal")
  }
}
