#if BLOOD_UI
import AppKit
import BloodMenu
import FanCore

// Blood calls this synchronously during one main-thread render.
@MainActor @_cdecl("mfc_ui_item")
public func menuItem(_ kind: Int32, _ id: Int32, _ x: Int32, _ y: Int32, _ w: Int32, _ h: Int32,
                     _ value: Double, _ bytes: UnsafePointer<UInt8>?, _ length: Int) {
  let text = String(decoding: UnsafeBufferPointer(start: bytes, count: length), as: UTF8.self)
  BloodPanel.rendering?.place(Int(kind), Int(id),
    NSRect(x: Int(x), y: Int(y), width: Int(w), height: Int(h)), value, text)
}

private final class FlippedView: NSView {
  override var isFlipped: Bool { true }
}

@MainActor final class BloodPanel: NSView {
  fileprivate static weak var rendering: BloodPanel?
  private let model: AppModel
  private let onQuit: () -> Void
  private var tab: Int32 = 1
  private let scroll = NSScrollView()
  private let body = FlippedView()
  private let header = FlippedView()
  private var nodes = [String: NSView]()
  private var used = Set<String>()
  override var isFlipped: Bool { true }

  init(model: AppModel, onQuit: @escaping () -> Void) {
    self.model = model
    self.onQuit = onQuit
    super.init(frame: NSRect(x: 0, y: 0, width: 440, height: 610))
    header.frame = NSRect(x: 0, y: 0, width: 440, height: 106)
    scroll.frame = NSRect(x: 0, y: 106, width: 440, height: 504)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    scroll.documentView = body
    addSubview(header)
    addSubview(scroll)
    refresh()
  }
  static func checkMenu() {
    guard let path = ProcessInfo.processInfo.environment["MFC_DATA_DIR"] else {
      fatalError("A temporary MFC_DATA_DIR is required")
    }
    let model = AppModel()
    let panel = BloodPanel(model: model, onQuit: {})
    let window = NSWindow(contentRect: panel.bounds, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = panel
    func save(_ name: String) {
      panel.layoutSubtreeIfNeeded()
      let bitmap = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
      panel.cacheDisplay(in: panel.bounds, to: bitmap)
      try! bitmap.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
    }
    func node(_ id: Int) -> NSControl {
      guard let c = panel.nodes.values.compactMap({ $0 as? NSControl }).first(where: {
        $0.identifier?.rawValue == "menu-\(id)"
      }) else { fatalError("Missing menu control \(id)") }
      return c
    }
    func tap(_ id: Int) {
      let c = node(id)
      precondition(c.isEnabled)
      panel.activate(c)
    }
    for i in 0..<6 {
      tap(10+i)
      precondition(model.mode == ControlMode.allCases[i])
      if i == 1 { save("performance") }
    }
    tap(29)
    let slider = node(21)
    slider.doubleValue = 0.72
    panel.activate(slider)
    precondition(model.settings.manualFractions[1] == 0.72)
    save("manual")
    tap(2)
    tap(31)
    precondition(model.historyHours == 6 && !model.history.isEmpty)
    tap(30)
    save("history")
    tap(3)
    precondition(!node(50).isEnabled && !node(51).isEnabled && !node(52).isEnabled)
    tap(41)
    precondition(!node(42).isEnabled)
    tap(41)
    tap(44)
    precondition(model.settings.historyDays == 1)
    save("settings")
    tap(2)
    precondition(!node(33).isEnabled)
    tap(1)
    tap(10)
    model.recoveryUnconfirmed = true
    panel.refresh()
    precondition(node(10).isEnabled && !node(11).isEnabled)
    print("Blood menu demo passed. Captures in \(path)")
  }

  required init?(coder: NSCoder) { fatalError("Programmatic view") }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.windowBackgroundColor.setFill()
    bounds.fill()
  }

  private var input: menu_Model {
    let s = model.snapshot, p = model.settings
    let fans = s?.fans ?? []
    let ready = !fans.isEmpty && fans.allSatisfy(\.controllable) &&
      s?.completeSensorReadings == true && s?.hottest != nil
    return menu_Model(tab: tab, mode: Int32(ControlMode.allCases.firstIndex(of: model.mode)!),
      temp: Int32(s?.hottest?.rounded() ?? -1), rpm: Int32(fans.map(\.rpm).max()?.rounded() ?? -1),
      hours: Int32(model.historyHours), days: Int32(p.historyDays),
      show_temp: p.showTemperature, show_rpm: p.showRPM, both: p.showBothFans,
      login: model.loginEnabled, sync: p.syncFans, demo: model.demo, ready: ready,
      registered: model.helperRegistered, busy: model.busy, recovery: model.recoveryUnconfirmed,
      warning: model.error != nil, history: !model.history.isEmpty, pid: model.currentPIDTelemetry != nil)
  }

  func refresh() {
    guard Self.rendering == nil else { return }
    Self.rendering = self
    defer { Self.rendering = nil }
    var state = input
    let p = model.settings
    let fans = (model.snapshot?.fans ?? []).enumerated().map { i, f in
      let j = p.syncFans ? 0 : i
      return menu_Fan(rpm: Int32(f.rpm.rounded()), target: Int32(f.target.rounded()),
        low: Int32(f.minimum), high: Int32(f.maximum), controlled: f.mode == 1,
        fraction: p.manualFractions.indices.contains(j) ? p.manualFractions[j] : 0.5)
    }
    used.removeAll(keepingCapacity: true)
    let height = mfc_ui_render(&state, fans, fans.count)
    guard blood_last_trap_code() == 0, height > 0 else {
      NSLog("Blood menu render failed")
      return
    }
    for key in Set(nodes.keys).subtracting(used) { nodes.removeValue(forKey: key)?.removeFromSuperview() }
    body.setFrameSize(NSSize(width: 440, height: max(504, Int(height)-106)))
  }

  @objc private func activate(_ sender: NSControl) {
    var state = input
    let command = Int(mfc_ui_event(&state, Int32(sender.tag)))
    guard blood_last_trap_code() == 0 else { return }
    switch command {
    case 1...3:
      tab = Int32(command)
      if tab == 2 { model.loadHistory() }
      body.scroll(.zero)
    case 4: onQuit(); return
    case 5: model.cancelControlRequest()
    case 10...15: model.setMode(ControlMode.allCases[command-10])
    case 20...28:
      let i = model.settings.syncFans ? 0 : command-20
      while model.settings.manualFractions.count <= i { model.settings.manualFractions.append(0.5) }
      model.settings.manualFractions[i] = sender.doubleValue
      model.updateManual()
    case 29: model.settings.syncFans.toggle(); model.updateManual()
    case 40: model.settings.showTemperature.toggle(); model.saveSettings()
    case 41: model.settings.showRPM.toggle(); model.saveSettings()
    case 42: model.settings.showBothFans.toggle(); model.saveSettings()
    case 43: model.setLogin(!model.loginEnabled)
    case 50: model.installHelper()
    case 51: model.resetHelper()
    case 52: model.uninstallHelper()
    case 1001...1720: model.historyHours = command-1000; model.loadHistory()
    case 2001...2030: model.settings.historyDays = command-2000; model.saveSettings()
    default: break
    }
    refresh()
  }

  private func dynamic(_ id: Int, fallback: String) -> String {
    switch id {
    case 100: return model.error ?? "Apple control is unconfirmed. Retry Apple automatic."
    case 101:
      guard let p = model.currentPIDTelemetry else {
        return model.demo ? "Demo uses simulated sensors. PID feedback requires a live helper." : "Waiting for fresh readings from the helper…"
      }
      return String(format: "%.1f °C filtered   ·   %.0f °C setpoint   ·   %.0f%% demand\nP %+.3f    I %+.3f    D %+.3f\nGains %.3f / %.4f / %.3f   %@",
        p.temperature,p.setpoint,p.demand*100,p.proportional,p.integral,p.derivative,p.kp,p.ki,p.kd,
        p.emergency ? "Emergency" : (p.outputLimited || p.integrationLimited ? "Limited" : ""))
    case 102: return model.helperStatus
    case 103: return "Version " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Development")
    case 104: return model.controlProgress
    case 105: return model.snapshot.map { "Updated " + $0.date.formatted(date: .omitted, time: .standard) } ?? "Waiting for sensors"
    default: return fallback
    }
  }

  fileprivate func place(_ kind: Int, _ id: Int, _ rect: NSRect, _ value: Double, _ text: String) {
    let fixed = rect.minY < 106
    let key = "\(kind)-\(id)-\(rect.minX)-\(rect.minY)-\(fixed ? 0 : tab)"
    used.insert(key)
    let view: NSView
    if let existing = nodes[key] { view = existing }
    else {
      switch kind {
      case 4,7: view = NSView()
      case 5: view = NSButton(title: text, target: self, action: #selector(activate))
      case 6: view = NSButton(checkboxWithTitle: text, target: self, action: #selector(activate))
      case 8:
        let slider = NSSlider(value: value, minValue: 0, maxValue: 1, target: self, action: #selector(activate))
        slider.isContinuous = false
        view = slider
      case 9: view = MenuGraph()
      case 11: view = NSImageView(image: NSImage(systemSymbolName: text, accessibilityDescription: nil) ?? NSImage())
      default: view = NSTextField(wrappingLabelWithString: "")
      }
      if let c = view as? NSControl, [5,6,8].contains(kind) {
        c.tag = id
        c.identifier = .init("menu-\(id)")
        c.setAccessibilityLabel(text)
      }
      nodes[key] = view
      (fixed ? header : body).addSubview(view)
    }
    view.frame = rect.offsetBy(dx: 0, dy: fixed ? 0 : -106)
    switch kind {
    case 4,7:
      view.wantsLayer = true
      view.layer?.cornerRadius = kind == 4 ? 13 : 3
      view.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.09).cgColor
      if kind == 7 {
        let fill = view.layer?.sublayers?.first ?? CALayer()
        if fill.superlayer == nil { view.layer?.addSublayer(fill) }
        fill.frame = NSRect(x: 0,y: 0,width: rect.width * min(1,max(0,value)),height: rect.height)
        fill.cornerRadius = 3
        fill.backgroundColor = NSColor.systemTeal.cgColor
      }
    case 5,6:
      let b = view as! NSButton
      b.isEnabled = value >= 0
      b.title = kind == 5 && value == 1 ? "✓  " + text : text
      if kind == 5 {
        b.bezelStyle = .rounded
        b.contentTintColor = value == 1 ? .systemTeal : nil
        b.bezelColor = value == 1 ? .systemTeal : nil
        b.font = .systemFont(ofSize: 13, weight: value == 1 ? .semibold : .regular)
        b.setAccessibilitySelected(value == 1)
      } else { b.state = value == 1 ? .on : .off }
    case 8:
      let slider = view as! NSSlider
      if !slider.isHighlighted { slider.doubleValue = value }
      slider.isEnabled = !model.busy && !model.recoveryUnconfirmed
    case 9: (view as! MenuGraph).update(id, text, model)
    case 11:
      let image = view as! NSImageView
      image.imageScaling = .scaleProportionallyUpOrDown
      image.contentTintColor = .systemTeal
    default:
      let t = view as! NSTextField
      t.stringValue = dynamic(id, fallback: text)
      t.toolTip = t.stringValue
      t.alignment = value == 1 ? .right : .left
      t.textColor = kind == 10 ? .systemOrange : (kind == 2 ? .secondaryLabelColor : .labelColor)
      switch kind {
      case 0: t.font = .systemFont(ofSize: 17, weight: .semibold)
      case 2: t.font = .systemFont(ofSize: 12, weight: .medium)
      case 3: t.font = .monospacedDigitSystemFont(ofSize: 26, weight: .semibold)
      default: t.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
      }
    }
  }
}
#endif
