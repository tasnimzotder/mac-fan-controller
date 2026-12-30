import Foundation

// Replay identical samples without importing the SMC driver or contacting the helper.
@main enum Parity {
  static func main() throws {
    if CommandLine.arguments.dropFirst().first == "--bench" { try benchmark(); return }
    if CommandLine.arguments.count == 2 {
      try replay(CommandLine.arguments[1])
      return
    }
    sessions()
    var reference = FanController()
    var state = cooling_Controller()
    var fans = [(2317.0, 6800.0), (1400.0, 5400.0)].map { low, high in
      cooling_Fan(low: low, high: high, rpm: low, manual: 0, target: 0, cooling: 0)
    }
    var time = 0.0
    var count = 0
    let modes: [ControlMode] = [.automatic, .performance, .balanced, .quiet, .turbo, .manual]
    for cycle in 0..<10 {
      for (id, mode) in modes.enumerated() {
        for i in 0..<160 {
          time += [0.5, 1, 1.25, 2][(cycle + i) % 4]
          let date = Date(timeIntervalSinceReferenceDate: time)
          let temp = i == 68 ? 96 : (i < 80 ? Double(38 + (i * 7 + cycle) % 56) : 43)
          let pressure = i == 70 ? 2 : 0
          fans[0].manual = i < 80 ? 0.85 : 0.1
          fans[1].manual = i < 80 ? 0.4 : 0
          let readings = fans.enumerated().map { index, fan in
            Fan(id: index, rpm: fan.rpm, minimum: fan.low, maximum: fan.high)
          }
          let sample = Snapshot(date: date, fans: readings,
            sensors: [Sensor(id: "CPU", temperature: temp)], thermalState: pressure)
          let expected = try reference.targets(sample, mode: mode, manual: fans.map(\.manual), now: date)
          let size = fans.count
          let result = mfc_step(&state, &fans, size, UInt32(id), time, temp, UInt32(pressure))
          precondition(blood_last_trap_code() == 0)
          precondition(result == (expected == nil ? 0 : 1))
          if let pid = reference.telemetry {
            let pairs = [(state.raw, pid.rawTemperature), (state.filtered, pid.temperature),
              (state.interval, pid.sampleInterval), (state.setpoint, pid.setpoint),
              (state.kp, pid.kp), (state.ki, pid.ki), (state.kd, pid.kd),
              (state.proportional, pid.proportional), (state.integral, pid.integral),
              (state.derivative, pid.derivative), (state.rate, pid.temperatureRate),
              (state.baseline, pid.baseline), (state.correction, pid.correction),
              (state.requested, pid.demand)]
            guard pairs.allSatisfy({ abs($0.0 - $0.1) < 1e-9 }),
              state.emergency == pid.emergency, state.output_limited == pid.outputLimited,
              state.integration_limited == pid.integrationLimited else {
              fatalError("PID mismatch at sample \(count) in \(mode)")
            }
          }
          if let expected {
            for j in fans.indices {
              guard expected[j] == fans[j].target else {
                fatalError("Mismatch at sample \(count), \(mode), fan \(j): Swift \(expected), Blood \(fans[j].target)")
              }
              fans[j].rpm = fans[j].target
            }
          }
          count += 1
        }
      }
    }
    print("Swift and Blood match on \(count) two-fan samples across all six modes.")
  }

  static func replay(_ path: String) throws {
    let data = try String(contentsOfFile: path, encoding: .utf8)
    let samples = try data.split(separator: "\n").map {
      try JSONDecoder().decode(Snapshot.self, from: Data($0.utf8))
    }
    guard let first = samples.first, !first.fans.isEmpty else { throw FanError("No fans") }
    var reference = FanController()
    var state = cooling_Controller()
    var fans = Array(repeating: cooling_Fan(), count: first.fans.count)
    for (index, sample) in samples.enumerated() {
      guard sample.fans.map(\.id) == first.fans.map(\.id),
        let temp = sample.hottest, let pressure = UInt32(exactly: sample.thermalState),
        let expected = try reference.targets(sample, mode: .performance, now: sample.date)
      else { throw FanError("Invalid sample at index \(index)") }
      for (j, input) in sample.fans.enumerated() {
        fans[j].rpm = input.rpm
        fans[j].low = input.minimum
        fans[j].high = input.maximum
      }
      let result = mfc_step(&state, &fans, sample.fans.count, 1,
                            sample.date.timeIntervalSinceReferenceDate, temp, pressure)
      guard blood_last_trap_code() == 0, result == 1 else {
        throw FanError("Blood rejected sample \(index)")
      }
      for (j, input) in sample.fans.enumerated() where expected[input.id] != fans[j].target {
        throw FanError("Target mismatch at sample \(index), fan \(input.id)")
      }
    }
    print("Performance targets match on \(samples.count) recorded snapshots.")
  }
}
