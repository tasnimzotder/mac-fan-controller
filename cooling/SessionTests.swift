import Foundation

private final class Rig: FanIO, FanHardware {
  var time = 10.0
  var origin = Date().addingTimeInterval(-1)
  var cancelled = false
  var unlock: Double?
  var fanCount: Double? = 2
  var marked = false, rejectMarker = false, rejectClear = false
  var stuck = false, failWrite = false, complete = true, stale = false
  var rejectMode = false, ignoreTarget = false, delayed = false
  var hotRefresh = false, lateManual = false
  var slow = false
  var writes = 0, restores = 0, samples = 0
  var mode = [0.0, 0.0], rpm = [0.0, 0.0]
  var ready = [Double.infinity, Double.infinity]
  func snapshot() throws -> Snapshot {
    samples += 1
    return Snapshot(date: origin.addingTimeInterval(stale ? -10 : Double(samples) / 100),
      fans: [Fan(id: 0, rpm: 2500, minimum: 2000, maximum: 6000),
             Fan(id: 1, rpm: 2300, minimum: 2000, maximum: 5000)],
      sensors: [Sensor(id: "CPU", temperature: hotRefresh && samples > 1 ? 99 : 68)],
      completeSensorReadings: complete)
  }
  func read(_ id: Int) -> cooling_Reading {
    if time >= ready[id] { mode[id] = 1 }
    return cooling_Reading(mode: mode[id], target: rpm[id], maximum: id == 0 ? 6000 : 5000)
  }
  func manual(_ id: Int) throws {
    precondition(marked)
    if rejectMode || unlock == 0 || (slow && time < 16.5) { throw FanError("protected") }
    if delayed { ready[id] = time + 0.5 } else { mode[id] = 1 }
  }
  func unlockFans() { unlock = 1 }
  func target(_ id: Int, _ value: Double) throws {
    precondition(marked && mode[id] == 1)
    writes += 1
    if failWrite { throw FanError("failed write") }
    if !ignoreTarget { rpm[id] = value }
  }
  func apply(_ targets: [Int: Double]) throws {
    for id in 0..<2 {
      try manual(id)
      try target(id, targets[id]!)
    }
  }
  func restoreAutomatic() throws { try restore() }
  func restore() throws {
    restores += 1
    if stuck { throw FanError("failed restore") }
    mode = [0,0]
    if unlock != nil { unlock = 0 }
    ready = [lateManual && restores == 1 ? time + 0.5 : .infinity, .infinity]
  }
  func mark() throws {
    if rejectMarker { throw FanError("disk full") }
    marked = true
  }
  func clear() throws {
    precondition(mode == [0,0])
    if rejectClear { throw FanError("disk error") }
    marked = false
  }
  func blood() -> BloodSession {
    BloodSession(hardware: self, recoveryPending: marked, beginOverride: mark, endOverride: clear,
      clock: { self.time }, sleep: { self.time += $0 })
  }
}

extension Parity {
  static func sessions() {
    for scenario in ["normal","marker","write","restore","clear","sensor","manual","startup","stale"] {
      let a = Rig(), b = Rig()
      b.origin = a.origin
      for r in [a,b] {
        r.marked = scenario == "startup"
        r.rejectMarker = scenario == "marker"
        r.failWrite = scenario == "write"
        r.stuck = scenario == "restore"
        r.rejectClear = scenario == "clear"
        r.stale = scenario == "stale"
      }
      let swift = ControlSession(hardware: a, recoveryPending: a.marked,
        beginOverride: a.mark, endOverride: a.clear, clock: { a.time })
      let blood = b.blood()
      func compare(_ point: String) {
        let x = swift.command(.init(mode: .automatic, statusOnly: true))
        let y = blood.command(.init(mode: .automatic, statusOnly: true))
        precondition(x.mode == y.mode && swift.recoveryPending == blood.recoveryPending &&
          (x.error == nil) == (y.error == nil) && a.marked == b.marked &&
          a.rpm == b.rpm && a.writes == b.writes && x.pid?.appliedTargets == y.pid?.appliedTargets,
          "Session mismatch: \(scenario) \(point) \(x) \(y)")
      }
      if scenario == "startup" {
        swift.tick(uptime: a.time)
        blood.tick()
        compare("startup")
        continue
      }
      let req = HelperRequest(mode: scenario == "manual" ? .manual : .performance, fractions: [0.2])
      _ = swift.command(req, uptime: a.time)
      _ = blood.command(req)
      compare("command")
      if scenario == "sensor" { a.complete = false; b.complete = false }
      if swift.mode != .automatic {
        // Both controllers must see the same timestamp after the extra pre-write reads.
        a.samples = b.samples
        a.time = 11
        b.time = 11
        swift.tick(uptime: 11)
        blood.tick()
        compare("tick")
        a.time = 18
        b.time = 18
        swift.tick(uptime: 18)
        blood.tick()
        compare("expiry")
      }
      if swift.recoveryPending {
        a.stuck = false
        b.stuck = false
        a.rejectClear = false
        b.rejectClear = false
        swift.tick(uptime: 30)
        blood.tick()
        compare("retry")
      }
    }
    for scenario in ["async","unlock","timeout","readback","late","hot","cancel","slow"] {
      let rig = Rig()
      rig.slow = scenario == "slow"
      rig.delayed = scenario == "async"
      if scenario == "unlock" || scenario == "slow" { rig.unlock = 0 }
      rig.rejectMode = scenario == "timeout"
      rig.ignoreTarget = scenario == "readback"
      rig.lateManual = scenario == "late"
      rig.hotRefresh = scenario == "hot"
      rig.cancelled = scenario == "cancel"
      let session = rig.blood()
      let reply = session.command(.init(mode: .performance))
      if ["timeout","readback","cancel"].contains(scenario) {
        precondition(reply.error != nil && session.mode == .automatic && !rig.marked)
      } else {
        precondition(reply.error == nil && rig.writes == 2 && rig.marked)
        if scenario == "hot" { precondition(rig.rpm == [6000,5000]) }
        if scenario == "async" { precondition(rig.time >= 11) }
        if scenario == "unlock" { precondition(rig.time >= 13 && rig.unlock == 1) }
        if scenario == "slow" {
          precondition(reply.pid == nil && rig.time >= 16.5)
          rig.time += 2
          session.tick()
          precondition(session.mode == .performance && rig.writes == 4)
        }
        session.release()
        precondition(!rig.marked && !session.recoveryPending)
        if scenario == "late" { precondition(rig.restores == 2) }
      }
    }
    print("Session parity and simulated firmware checks passed.")
  }
}
