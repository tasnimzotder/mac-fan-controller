import Foundation

public enum FanAcquisition {
  public static let timeout: TimeInterval = 10
  public static let requestTimeout: TimeInterval = 20
  public static func acquire(
    deadline: TimeInterval,
    clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    cancelled: () -> Bool,
    readMode: () -> Double?, writeManual: () throws -> Void,
    readUnlock: () -> Double?, writeUnlock: () throws -> Void
  ) throws {
    func check() throws {
      guard !cancelled() else { throw FanError("Fan-control request cancelled.") }
      guard clock() < deadline else {
        throw FanError("Firmware did not grant manual fan control within ten seconds.")
      }
    }
    try check()
    if readMode() == 1 { return }
    // A mode write can settle asynchronously. Poll before falling back to the unlock key.
    func writeAndSettle(_ window: TimeInterval) throws -> Bool {
      do { try writeManual() } catch { return false }
      let until = min(deadline, clock() + window)
      while true {
        if readMode() == 1 { return true }
        guard clock() < until else { return false }
        try check()
        sleep(min(0.1, max(0, until - clock())))
      }
    }
    if try writeAndSettle(FanRelease.settleInterval) { return }
    try check()
    guard let unlock = readUnlock() else {
      // No unlock key (e.g. M2 Pro on macOS 27): keep retrying the mode write.
      while true {
        try check()
        if try writeAndSettle(FanRelease.settleInterval) { return }
      }
    }
    try check()
    if unlock != 1 {
      try writeUnlock()
      // thermalmonitord needs time to yield after a fresh unlock. Avoid repeatedly
      // writing mode while that transition is still in progress.
      let settleUntil = min(deadline, clock() + 3)
      while clock() < settleUntil {
        try check()
        if readMode() == 1 { return }
        sleep(min(0.1, max(0, settleUntil - clock())))
      }
    }
    while true {
      try check()
      do {
        try writeManual()
        if readMode() == 1 { return }
      } catch {}
      sleep(min(0.1, max(0, deadline - clock())))
    }
  }
}

/// XPC can cancel acquisition without waiting for the hardware queue.
public final class ControlCancellation: @unchecked Sendable {
  private let lock = NSLock()
  private var value = true
  private var lease: UUID?
  public init() {}
  public var cancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return value
  }
  public func set(_ value: Bool) {
    lock.lock()
    defer { lock.unlock() }
    self.value = value
  }
  public func begin(_ lease: UUID) {
    lock.lock()
    defer { lock.unlock() }
    self.lease = lease
    value = false
  }
  public func cancel(_ lease: UUID) {
    lock.lock()
    defer { lock.unlock() }
    if self.lease == lease { value = true }
  }
}
