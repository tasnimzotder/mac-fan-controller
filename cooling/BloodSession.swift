import Foundation

#if canImport(BloodCooling)
  import BloodCooling
#endif

// Only these operations touch macOS. Blood schedules each one and verifies its result.
protocol FanIO: AnyObject {
  var cancelled: Bool { get }
  var unlock: Double? { get }
  var fanCount: Double? { get }
  func snapshot() throws -> Snapshot
  func read(_ id: Int) -> cooling_Reading
  func manual(_ id: Int) throws
  func unlockFans() throws
  func target(_ id: Int, _ value: Double) throws
  func restore() throws
}

final class BloodSession {
  private enum Action: Int32 {
    case status = -3
    case disconnect, tick, command, done, sample, mark, readMode, manual,
      unlock, refresh, target, readTarget, restore, readRelease, clear
  }
  private static let modes: [ControlMode] = [
    .automatic, .performance, .balanced, .quiet, .turbo, .manual,
  ]
  private var state = cooling_Session()
  private var fans = [cooling_Fan]()
  private var fractions = [Double]()
  private let io: FanIO
  private let mark, clear: () throws -> Void
  private let clock: () -> Double
  private let sleep: (Double) -> Void
  private(set) var failure: String?
  var recoveryPending: Bool { state.recovery }
  var mode: ControlMode { Self.modes[Int(state.mode)] }

  init(
    hardware: FanIO, recoveryPending: Bool = false,
    beginOverride: @escaping () throws -> Void = {}, endOverride: @escaping () throws -> Void = {},
    clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime },
    sleep: @escaping (Double) -> Void = Thread.sleep(forTimeInterval:)
  ) {
    io = hardware
    mark = beginOverride
    clear = endOverride
    self.clock = clock
    self.sleep = sleep
    state.recovery = recoveryPending
    state.owned = recoveryPending
  }

  func command(_ request: HelperRequest) -> HelperReply {
    if request.statusOnly != true {
      fractions = request.fractions
      drive(.command, requested: request.mode)
    }
    return HelperReply(mode: mode, error: failure, pid: telemetry)
  }
  func tick() {
    if state.owned || state.recovery { drive(.tick) }
  }
  func release() { drive(.disconnect) }

  private var telemetry: PIDTelemetry? {
    let c = state.controller
    guard (1...3).contains(c.mode), !state.recovery else { return nil }
    return PIDTelemetry(
      date: Date(timeIntervalSinceReferenceDate: c.time), mode: mode,
      rawTemperature: c.raw, temperature: c.filtered, setpoint: c.setpoint,
      error: c.filtered - c.setpoint, sampleInterval: c.interval, kp: c.kp, ki: c.ki, kd: c.kd,
      proportional: c.proportional, integral: c.integral, derivative: c.derivative,
      temperatureRate: c.rate, baseline: c.baseline, correction: c.correction,
      demand: c.requested,
      appliedTargets: Dictionary(
        uniqueKeysWithValues:
          fans.enumerated().map { ($0.offset, $0.element.target) }),
      integrationLimited: c.integration_limited, outputLimited: c.output_limited,
      emergency: c.emergency)
  }

  private func drive(_ event: Action, requested: ControlMode = .automatic) {
    var input = cooling_Input()
    input.reply = event.rawValue
    input.ok = true
    var readings = [cooling_Reading]()
    var temps = [Double]()
    var cause: String?
    let modeID = UInt32(Self.modes.firstIndex(of: requested)!)
    while true {
      input.unlock = io.unlock ?? -1
      input.manual_count = UInt64(fractions.count)
      let count = io.fanCount ?? -1
      input.cancelled = io.cancelled
      input.now = clock()
      let size = fans.count
      let result = mfc_session(
        &state, &input, modeID, &fans, size, temps, temps.count,
        readings, readings.count, count)
      guard blood_last_trap_code() == 0, let action = Action(rawValue: result), result > 0 else {
        state = cooling_Session()
        state.recovery = true
        failure = "Blood session fault. Apple automatic restoration failed to confirm."
        try? io.restore()
        return
      }
      if action == .done {
        if state.recovery {
          failure = [cause, "Apple automatic restoration failed. Recovery pending."].compactMap {
            $0
          }.joined(separator: " ")
        } else if state.failed {
          failure = cause ?? "Control request failed validation or timed out."
        } else {
          failure = nil
        }
        return
      }
      input.reply = result
      input.ok = true
      let id = Int(state.index)
      if state.wait > 0 { sleep(state.wait) }
      do {
        switch action {
        case .sample, .refresh:
          let sample = try io.snapshot()
          guard sample.fans.map(\.id) == Array(sample.fans.indices),
            action == .sample || sample.fans.count == fans.count
          else {
            throw FanError("Fan topology changed.")
          }
          if action == .sample && !state.owned {
            fans = Array(repeating: cooling_Fan(), count: sample.fans.count)
          }
          guard sample.fans.count == fans.count else { throw FanError("Fan count changed.") }
          for (i, fan) in sample.fans.enumerated() {
            fans[i].low = fan.minimum
            fans[i].high = fan.maximum
            fans[i].rpm = fan.rpm
            fans[i].manual = fractions.indices.contains(i) ? fractions[i] : 0
          }
          input.sample_time = sample.date.timeIntervalSinceReferenceDate
          input.age = -sample.date.timeIntervalSinceNow
          input.pressure = UInt32(clamping: sample.thermalState)
          input.complete = sample.completeSensorReadings
          temps = sample.sensors.map(\.temperature)
        case .mark: try mark()
        case .readMode, .readTarget, .readRelease:
          guard let n = io.fanCount, (0...9).contains(n), n.rounded() == n else {
            throw FanError("Fan count unavailable.")
          }
          readings = (0..<Int(n)).map(io.read)
        case .manual, .unlock, .target:
          guard !io.cancelled, clock() < state.deadline else {
            throw FanError("Write cancelled or expired.")
          }
          if action == .manual { try io.manual(id) }
          if action == .unlock { try io.unlockFans() }
          if action == .target { try io.target(id, state.effective) }
        case .restore: try io.restore()
        case .clear: try clear()
        default: preconditionFailure("Unexpected session event")
        }
      } catch {
        input.ok = false
        cause = error.localizedDescription
      }
    }
  }
}
