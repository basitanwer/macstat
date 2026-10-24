import Observation

/// Runs `body` now and again whenever an observable property it read changes.
@MainActor
func observeChanges(_ body: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking(body) {
        Task { @MainActor in observeChanges(body) }
    }
}
