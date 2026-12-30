import XCTest

@testable import FanCore

final class RegistrationRetryTests: XCTestCase {
  @MainActor func testRetriesUntilRegistrationSucceeds() async throws {
    var calls = 0
    try await retryRegistration(attempts: 5, pause: 0) {
      calls += 1
      if calls < 3 { throw FanError("not allowed to bootstrap") }
    }
    XCTAssertTrue(calls == 3)
  }

  @MainActor func testGivesUpWithTheLastError() async {
    var calls = 0
    do {
      try await retryRegistration(attempts: 3, pause: 0) {
        calls += 1
        throw FanError("still refused")
      }
      XCTAssertTrue(false)
    } catch { XCTAssertTrue(calls == 3) }
  }

  @MainActor func testCancellationStopsRetries() async {
    var calls = 0
    do {
      try await retryRegistration(pause: 0) {
        calls += 1
        throw CancellationError()
      }
      XCTFail("Expected cancellation")
    } catch is CancellationError { XCTAssertEqual(calls, 1) }
    catch { XCTFail("Unexpected error: \(error)") }
  }
}
