import XCTest

@testable import FanCore

final class AcquisitionTests: XCTestCase {
  func testFreshUnlockSettlesBeforeModeWriteRetries() throws {
    var time = 0.0
    var mode = 3.0
    var unlock = 0.0
    try FanAcquisition.acquire(deadline: 10, clock: { time }, sleep: { time += $0 },
      cancelled: { false }, readMode: { mode }, writeManual: {
        if unlock == 0 { throw FanError("protected") }
        XCTAssertGreaterThanOrEqual(time, 3)
        mode = 1
      }, readUnlock: { unlock }, writeUnlock: { unlock = 1 })
    XCTAssertEqual(mode, 1)
    XCTAssertLessThan(time, 10)
  }

  func testOldConnectionCannotCancelNewLease() {
    let cancellation = ControlCancellation()
    let old = UUID()
    let current = UUID()
    cancellation.begin(old)
    cancellation.cancel(old)
    XCTAssertTrue(cancellation.cancelled)
    cancellation.begin(current)
    cancellation.cancel(old)
    XCTAssertFalse(cancellation.cancelled)
    cancellation.cancel(current)
    XCTAssertTrue(cancellation.cancelled)
  }
  func testSlowFirmwareAcquisitionUsesSharedDeadline() throws {
    var time = 0.0
    var mode = 3.0
    var unlock = 0.0
    var unlockWrites = 0
    try FanAcquisition.acquire(
      deadline: 10, clock: { time }, sleep: { time += $0 }, cancelled: { false },
      readMode: { mode },
      writeManual: {
        guard unlock == 1 && time >= 6 else { throw FanError("protected mode") }
        mode = 1
      }, readUnlock: { unlock },
      writeUnlock: {
        unlock = 1
        unlockWrites += 1
      })
    XCTAssertGreaterThanOrEqual(time, 6)
    XCTAssertLessThan(time, 10)
    XCTAssertEqual(unlockWrites, 1)
    // The second fan cannot restart the global ten-second deadline.
    XCTAssertThrowsError(
      try FanAcquisition.acquire(
        deadline: 10, clock: { time }, sleep: { time += $0 }, cancelled: { false },
        readMode: { 3 }, writeManual: { throw FanError("still protected") },
        readUnlock: { unlock }, writeUnlock: { XCTFail("unlock is global") }))
    XCTAssertEqual(time, 10, accuracy: 0.001)
  }
  func testDisconnectCancelsFurtherModeWrites() {
    var time = 0.0
    var writes = 0
    let cancellation = ControlCancellation()
    cancellation.set(false)
    XCTAssertThrowsError(
      try FanAcquisition.acquire(
        deadline: 10, clock: { time },
        sleep: {
          time += $0
          cancellation.set(true)
        }, cancelled: { cancellation.cancelled }, readMode: { 3 },
        writeManual: {
          writes += 1
          throw FanError("protected")
        },
        readUnlock: { 1 }, writeUnlock: { XCTFail("already unlocked") }))
    XCTAssertEqual(writes, 2)
    XCTAssertLessThan(time, 1)
  }
  func testDirectModeRequiresReadbackAndNoUnlockWhenSuccessful() throws {
    var mode = 0.0
    try FanAcquisition.acquire(
      deadline: 10, clock: { 0 }, cancelled: { false }, readMode: { mode },
      writeManual: { mode = 1 },
      readUnlock: {
        XCTFail("direct mode works")
        return nil
      },
      writeUnlock: { XCTFail("direct mode works") })
    XCTAssertEqual(mode, 1)
  }
  func testAsyncModeWriteWithoutUnlockKeyIsAccepted() throws {
    // M2 Pro, macOS 27: no Ftst key and the manual-mode write lands ~0.5 s later.
    var time = 0.0
    var landsAt: Double?
    try FanAcquisition.acquire(
      deadline: 10, clock: { time }, sleep: { time += $0 }, cancelled: { false },
      readMode: { landsAt.map { time >= $0 ? 1 : 0 } ?? 0 },
      writeManual: { if landsAt == nil { landsAt = time + 0.5 } },
      readUnlock: { nil }, writeUnlock: { XCTFail("no unlock key") })
    XCTAssertGreaterThanOrEqual(time, 0.5)
    XCTAssertLessThan(time, 2)
  }
  func testMissingUnlockKeyRetriesUntilDeadline() {
    var time = 0.0
    var writes = 0
    XCTAssertThrowsError(try FanAcquisition.acquire(
      deadline: 10, clock: { time }, sleep: { time += $0 }, cancelled: { false },
      readMode: { 0 }, writeManual: { writes += 1 },
      readUnlock: { nil }, writeUnlock: { XCTFail("no unlock key") }))
    XCTAssertGreaterThan(writes, 2)
    XCTAssertEqual(time, 10, accuracy: 0.001)
  }
}
