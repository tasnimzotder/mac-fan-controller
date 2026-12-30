import Foundation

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
