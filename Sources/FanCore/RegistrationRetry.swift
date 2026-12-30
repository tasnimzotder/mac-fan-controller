/// Register after an unregister. Registering immediately can be refused ("Job is not allowed
/// to bootstrap") while the old job is still leaving, so wait before every attempt.
@MainActor public func retryRegistration(
  attempts: Int = 5, pause: UInt64 = 3_000_000_000, _ register: () throws -> Void
) async throws {
  for _ in 1..<max(attempts, 1) {
    try await Task.sleep(nanoseconds: pause)
    do { return try register() } catch is CancellationError { throw CancellationError() } catch {}
  }
  try await Task.sleep(nanoseconds: pause)
  try register()
}
