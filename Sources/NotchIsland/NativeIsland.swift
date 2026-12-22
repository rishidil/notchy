#if NOTCHY_ACTIVITYKIT
import ActivityKit
import AppKit
import Combine

@available(macOS 27.3, *)
@MainActor
final class NativeIsland: IslandPublishing {
    private typealias Live = Activity<NotchyActivityAttributes>
    private let authorization = ActivityAuthorizationInfo()
    private var live: Live?
    private var observation: Task<Void, Never>?
    private var enablement: Task<Void, Never>?
    private var bag = Set<AnyCancellable>()

    static func connect(to vm: NotchViewModel) -> IslandActivitySession {
        let publisher = NativeIsland()
        let session = IslandActivitySession(publisher: publisher, onChange: { [weak vm] destination in
            vm?.setNative(live: destination)
        }, onPending: { [weak vm] destination in
            vm?.setNativePending(destination)
        })
        publisher.observe(vm, session: session)
        return session
    }

    private func observe(_ vm: NotchViewModel, session: IslandActivitySession) {
        // Remove orphaned activities after a crash or forced quit before submitting the first update.
        enablement = Task { [weak self, weak vm, weak session, authorization] in
            for orphan in Live.activities { await orphan.end(nil, dismissalPolicy: .immediate) }
            if let vm, let session { self?.observeChanges(vm, session: session) }
            for await _ in authorization.activityEnablementUpdates {
                guard !Task.isCancelled, let vm, let session else { return }
                self?.refresh(vm, session: session)
            }
        }
    }

    private func observeChanges(_ vm: NotchViewModel, session: IslandActivitySession) {
        // Observe the inputs only. Music playback, pointer motion and AI token streaming don't drive WidgetKit.
        Publishers.MergeMany([
            vm.$hasDynamicIsland.map { _ in () }.eraseToAnyPublisher(),
            vm.$enabledTabs.map { _ in () }.eraseToAnyPublisher(),
            vm.$minimal.map { _ in () }.eraseToAnyPublisher(),
            vm.timer.objectWillChange.eraseToAnyPublisher(),
            vm.assistant.$isStreaming.map { _ in () }.eraseToAnyPublisher(),
            vm.assistant.$activity.map { _ in () }.eraseToAnyPublisher(),
            vm.agents.$threads.map { _ in () }.eraseToAnyPublisher(),
            Efficiency.shared.$isAwake.filter { $0 }.map { _ in () }.eraseToAnyPublisher(),
        ])
        .receive(on: DispatchQueue.main)
        .sink { [weak self, weak vm, weak session] in
            if let vm, let session { self?.refresh(vm, session: session) }
        }
        .store(in: &bag)

        // A nonactivating panel can be denied a foreground start. Never take focus for background work.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak session] _ in session?.retry() }
            .store(in: &bag)
    }

    private func refresh(_ vm: NotchViewModel, session: IslandActivitySession) {
        let enabled = vm.hasDynamicIsland && authorization.areActivitiesEnabled
        session.set(enabled ? vm.islandStatus : nil, timerID: vm.timer.sessionID)
        if enabled && vm.showInIsland == nil {
            vm.showInIsland = { [weak session] in
                // A foreground start: Notchy shows nothing, so activation goes back shortly unless another app took it.
                if !NSApp.isActive { AppFocus.shared.activate(handBackAfter: AppFocus.activationGrace) }
                session?.retry(explicit: true)
            }
        } else if !enabled && vm.showInIsland != nil {
            vm.showInIsland = nil
        }
    }

    private func content(_ status: IslandStatus) -> ActivityContent<IslandStatus> {
        if case .timer(_, let end) = status { return .init(state: status, staleDate: end) }
        return .init(state: status, staleDate: nil)
    }

    func start(_ status: IslandStatus, dismissed: @escaping () -> Void) throws {
        let activity = try Live.request(attributes: .init(), content: content(status), pushType: nil)
        live = activity
        observation = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, self?.live?.id == activity.id else { return }
                if state == .dismissed || state == .ended {
                    self?.live = nil
                    dismissed()
                    return
                }
            }
        }
    }

    func update(_ status: IslandStatus) async { await live?.update(content(status)) }

    func end() async {
        observation?.cancel()
        observation = nil
        let previous = live
        live = nil
        await previous?.end(nil, dismissalPolicy: .immediate)
    }

    deinit {
        enablement?.cancel()
        observation?.cancel()
    }
}
#endif
