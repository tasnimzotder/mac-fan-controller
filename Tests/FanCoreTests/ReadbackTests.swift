import XCTest
@testable import FanCore

final class ReadbackTests: XCTestCase {
  func testDelayedFirmwareReadbackIsAccepted() throws {
    var now = 0.0
    try FanReadback.wait(deadline: 1, clock: { now }, sleep: { now += $0 },
      matches: { now >= 0.3 }, failure: { "not settled" })
    XCTAssertGreaterThanOrEqual(now, 0.3)
    XCTAssertLessThan(now, 1)
  }
  func testRefusedWriteRemainsAnErrorAtDeadline() {
    var now = 0.0
    XCTAssertThrowsError(try FanReadback.wait(
      deadline: 1, clock: { now }, sleep: { now += $0 },
      matches: { false }, failure: { "firmware refused" }))
    XCTAssertEqual(now, 1, accuracy: 0.001)
  }
  func testCancelledControlNeverAcceptsReadback() {
    XCTAssertThrowsError(try FanReadback.wait(
      deadline: 1, clock: { 0 }, cancelled: { true },
      matches: { XCTFail("cancelled request must not read hardware"); return true },
      failure: { "not settled" }))
  }
  func testFirmwareOwnedTargetsDoNotBlockAutomaticRelease() {
    // M2 Pro MacBook Pro under load: modes automatic, unlock released, firmware
    // targets ~3,300 RPM. Release must not wait for zero targets.
    XCTAssertTrue(FanRelease.isReleased(modes: [0, 0], unlock: 0, unlockWasReadable: true))
    XCTAssertTrue(FanRelease.isReleased(modes: [3, 0], unlock: nil, unlockWasReadable: false))
  }
  func testManualModeOrHeldUnlockIsNotReleased() {
    XCTAssertFalse(FanRelease.isReleased(modes: [0, 1], unlock: 0, unlockWasReadable: true))
    XCTAssertFalse(FanRelease.isReleased(modes: [0, 0], unlock: 1, unlockWasReadable: true))
    XCTAssertFalse(FanRelease.isReleased(modes: [nil], unlock: 0, unlockWasReadable: true))
    XCTAssertFalse(FanRelease.isReleased(modes: [0], unlock: nil, unlockWasReadable: true))
  }
}
