import Foundation

public enum FanReadback {
  public static func wait(
    deadline: TimeInterval,
    clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    cancelled: () -> Bool = { false },
    matches: () -> Bool, failure: () -> String
  ) throws {
    while true {
      guard !cancelled() else { throw FanError("Fan-control request cancelled.") }
      guard clock() < deadline else { throw FanError(failure()) }
      if matches() { return }
      sleep(min(0.1, max(0, deadline - clock())))
    }
  }
}

/// Apple automatic is verified by fan modes and the unlock key only. Targets are not
/// part of it: in automatic mode firmware writes its own non-zero F*Tg values.
public enum FanRelease {
  /// Mode writes can land up to about a second after the SMC call returns.
  public static let settleInterval: TimeInterval = 1.5
  public static func isAutomatic(_ mode: Double?) -> Bool { mode == 0 || mode == 3 }
  public static func isReleased(modes: [Double?], unlock: Double?, unlockWasReadable: Bool) -> Bool {
    modes.allSatisfy(isAutomatic) && (unlockWasReadable ? unlock == 0 : unlock != 1)
  }
}
