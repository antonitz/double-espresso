import Foundation

let batteryCutoff = 15

let isSleepDisabled = { (pmsetOutput: String) -> Bool in
  pmsetOutput.split(separator: "\n").contains { line in
    let parts = line.split(whereSeparator: \.isWhitespace)
    return parts.first == "SleepDisabled" && parts.last == "1"
  }
}

let shouldAutoDisable = { (enabled: Bool, onBattery: Bool, percent: Int) -> Bool in
  enabled && onBattery && percent < batteryCutoff
}
