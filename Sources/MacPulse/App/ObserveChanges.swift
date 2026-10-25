import Observation

/// Runs `body` now and again whenever an observable property it read changes. A body that reads nothing
/// (e.g. `window?.x = settings.y` once the window is gone) stops observing.
@MainActor
func observeChanges(_ body: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking(body) {
        Task { @MainActor in observeChanges(body) }
    }
}
