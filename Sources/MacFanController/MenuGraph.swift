#if BLOOD_UI
import AppKit
import BloodMenu
import FanCore

final class MenuGraph: NSView {
  private var points: [menu_Point] = []
  private var axis = menu_Axis()
  private var kind = 0
  private var title = ""
  private var hours = 1
  private var hover: CGFloat?
  override var isFlipped: Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways,.mouseMoved,.mouseEnteredAndExited],
                                   owner: self, userInfo: nil))
  }
  override func mouseMoved(with event: NSEvent) {
    hover = convert(event.locationInWindow, from: nil).x
    needsDisplay = true
  }
  override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

  func update(_ id: Int, _ text: String, _ model: AppModel) {
    kind = id
    title = text
    hours = model.historyHours
    if id == 3 {
      points = FanController.curve(model.mode).map {
        menu_Point(time: $0.temperature, value: $0.fraction*100, x: 0,y: 0, join: false)
      }
    } else {
      points = model.history.map {
        menu_Point(time: $0.date.timeIntervalSince1970, value: id == 1 ? ($0.temperature ?? -1) : $0.rpm,
                   x: 0,y: 0,join: false)
      }
    }
    let n = points.count
    axis = mfc_plot(&points, n, Int32(id), (model.snapshot?.date ?? Date()).timeIntervalSince1970,
                    Int32(hours), model.snapshot?.fans.map(\.maximum).max() ?? 0)
    setAccessibilityLabel(title)
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let box = NSRect(x: 49, y: 37, width: bounds.width-66, height: bounds.height-64)
    NSColor.secondaryLabelColor.withAlphaComponent(0.07).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ bold: Bool = false) {
      (text as NSString).draw(at: NSPoint(x: x,y: y), withAttributes: [
        .foregroundColor: bold ? NSColor.labelColor : NSColor.secondaryLabelColor,
        .font: NSFont.monospacedDigitSystemFont(ofSize: bold ? 13 : 11, weight: bold ? .semibold : .regular)])
    }
    label(title,14,10,true)
    for i in 0...2 {
      let fraction = Double(i)/2
      let y = box.maxY - box.height*fraction
      label(String(Int(axis.low + (axis.high-axis.low)*fraction)),9,y-7)
      NSColor.separatorColor.setStroke()
      NSBezierPath.strokeLine(from: NSPoint(x: box.minX,y: y),to: NSPoint(x: box.maxX,y: y))
    }
    label(kind == 3 ? "40 °C" : "\(hours) h ago",box.minX,box.maxY+6)
    label(kind == 3 ? "95 °C" : "Now",box.maxX-32,box.maxY+6)
    let line = NSBezierPath()
    let color: NSColor = kind == 1 ? .systemOrange : .systemTeal
    color.setFill()
    var nearest: (CGFloat,menu_Point,NSPoint)?
    for p in points where p.value >= 0 && p.x >= 0 && p.x <= 1 {
      let pt = NSPoint(x: box.minX+p.x*box.width,y: box.maxY-p.y*box.height)
      if p.join && !line.isEmpty { line.line(to: pt) }
      else {
        line.move(to: pt)
        NSBezierPath(ovalIn: NSRect(x: pt.x-1.5,y: pt.y-1.5,width: 3,height: 3)).fill()
      }
      if let hover, abs(pt.x-hover) < (nearest?.0 ?? 15) { nearest = (abs(pt.x-hover),p,pt) }
    }
    color.setStroke()
    line.lineWidth = 2
    line.stroke()
    if let (_,p,pt) = nearest {
      NSBezierPath(ovalIn: NSRect(x: pt.x-4,y: pt.y-4,width: 8,height: 8)).fill()
      let time = kind == 3 ? "\(Int(p.time)) °C" : Date(timeIntervalSince1970: p.time).formatted(date: .omitted,time: .shortened)
      label("\(Int(p.value.rounded())) · \(time)",270,11)
    }
  }
}
#endif
