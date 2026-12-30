import Foundation

extension Parity {
  static func benchmark() throws {
    let count = 100_000
    let samples = (0..<count).map { i in
      Snapshot(date: Date(timeIntervalSinceReferenceDate: Double(i)),
        fans: [Fan(id: 0, rpm: 3100, minimum: 2317, maximum: 6800),
               Fan(id: 1, rpm: 3200, minimum: 1400, maximum: 5400)],
        sensors: [Sensor(id: "CPU", temperature: Double(43 + i % 52))])
    }
    func measure(_ blood: Bool) throws -> (Double, Double) {
      var swift = FanController()
      var controller = cooling_Controller()
      var fans = samples[0].fans.map {
        cooling_Fan(low: $0.minimum, high: $0.maximum, rpm: $0.rpm, manual: 0, target: 0, cooling: -1)
      }
      var sum = 0.0
      let start = DispatchTime.now().uptimeNanoseconds
      for sample in samples {
        if blood {
          let result = mfc_step(&controller, &fans, 2, 1, sample.date.timeIntervalSinceReferenceDate,
            sample.hottest!, UInt32(sample.thermalState))
          precondition(result == 1 && blood_last_trap_code() == 0)
          sum += fans[0].target + fans[1].target
        } else {
          let targets = try swift.targets(sample, mode: .performance, now: sample.date)!
          sum += targets[0]! + targets[1]!
        }
      }
      return (Double(DispatchTime.now().uptimeNanoseconds - start) / Double(count), sum)
    }
    var timings = [[Double](), [Double]()]
    for round in 0..<8 {
      let a = round % 2
      let first = try measure(a == 1)
      let second = try measure(a == 0)
      precondition(first.1 == second.1)
      if round > 0 {
        timings[a].append(first.0)
        timings[1-a].append(second.0)
      }
    }
    print("Median ns/sample, 7 x \(count) Performance samples. Swift \(Int(timings[0].sorted()[3])), Blood via C \(Int(timings[1].sorted()[3]))")
  }
}
