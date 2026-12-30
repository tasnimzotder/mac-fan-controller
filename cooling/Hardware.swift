import BloodCooling
import Foundation

// Compiled only for the experimental helper, never the replay executable.
typealias ControlSession = BloodSession

extension SMC: FanIO {
  var cancelled: Bool { controlCancelled() }
  var unlock: Double? { number("Ftst") }
  var fanCount: Double? { number("FNum") }
  func read(_ id: Int) -> cooling_Reading {
    cooling_Reading(mode: number(modeKey(id)) ?? -1, target: number("F\(id)Tg") ?? -1,
                    maximum: number("F\(id)Mx") ?? -1)
  }
  func manual(_ id: Int) throws {
    guard Self.supportsControl else { throw FanError("Unsupported hardware.") }
    try writeNumber(modeKey(id), 1)
  }
  func unlockFans() throws {
    guard Self.supportsControl else { throw FanError("Unsupported hardware.") }
    try writeNumber("Ftst", 1)
  }
  func target(_ id: Int, _ value: Double) throws {
    guard Self.supportsControl else { throw FanError("Unsupported hardware.") }
    try writeNumber("F\(id)Tg", value)
  }
  func restore() throws {
    guard let n = fanCount, (0...9).contains(n), n.rounded() == n else {
      throw FanError("Fan count unavailable.")
    }
    // Attempt all releases even if one write fails. Blood checks stable readback.
    for id in 0..<Int(n) { try? writeNumber(modeKey(id), 0) }
    if let unlock, unlock != 0 { try writeNumber("Ftst", 0) }
  }
}
