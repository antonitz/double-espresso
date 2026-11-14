import AppKit

// Espresso cup on a saucer; `steam` (0...1) controls how far the steam has risen.
let espressoIcon = { (steam: CGFloat) -> NSImage in
  let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
    NSColor.black.set()

    let saucer = NSBezierPath()
    saucer.move(to: NSPoint(x: 2.5, y: 2.5))
    saucer.line(to: NSPoint(x: 15.5, y: 2.5))
    saucer.lineWidth = 1.5
    saucer.lineCapStyle = .round
    saucer.stroke()

    let cup = NSBezierPath()
    cup.move(to: NSPoint(x: 3.5, y: 10))
    cup.line(to: NSPoint(x: 12.5, y: 10))
    cup.curve(to: NSPoint(x: 8, y: 4), controlPoint1: NSPoint(x: 12.5, y: 6.5), controlPoint2: NSPoint(x: 10.5, y: 4))
    cup.curve(to: NSPoint(x: 3.5, y: 10), controlPoint1: NSPoint(x: 5.5, y: 4), controlPoint2: NSPoint(x: 3.5, y: 6.5))
    cup.fill()

    let handle = NSBezierPath()
    handle.appendArc(withCenter: NSPoint(x: 12.3, y: 7.8), radius: 1.9, startAngle: -90, endAngle: 90)
    handle.lineWidth = 1.3
    handle.stroke()

    guard steam > 0 else { return true }
    NSColor.black.withAlphaComponent(steam).set()
    for x in [6.2, 9.8] as [CGFloat] {
      let h = 6 * steam
      let wisp = NSBezierPath()
      wisp.move(to: NSPoint(x: x, y: 11.5))
      wisp.curve(to: NSPoint(x: x, y: 11.5 + h),
                 controlPoint1: NSPoint(x: x - 1.6, y: 11.5 + h / 3),
                 controlPoint2: NSPoint(x: x + 1.6, y: 11.5 + 2 * h / 3))
      wisp.lineWidth = 1.2
      wisp.lineCapStyle = .round
      wisp.stroke()
    }
    return true
  }
  img.isTemplate = true
  return img
}
