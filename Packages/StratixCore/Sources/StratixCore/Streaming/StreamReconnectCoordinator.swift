// StreamReconnectCoordinator.swift
// Defines the stream reconnect coordinator for the Streaming surface.
//

import Foundation
import DiagnosticsKit
import StreamingCore

struct StreamReconnectLauncher: Sendable {
    let disconnectCurrentSession: @Sendable @MainActor () async -> Void
    let relaunch: @Sendable @MainActor (StreamLaunchTarget, any WebRTCBridge) async -> Void
}

struct StreamReconnectEnvironment: Sendable {
    let autoReconnectEnabled: Bool
    let launcher: StreamReconnectLauncher
    let publish: @Sendable @MainActor ([StreamAction]) -> Void
}

actor StreamReconnectCoordinator {
    private let policy: StreamReconnectPolicy

    private var reconnectAttempts = 0
    private var lastLaunchTarget: StreamLaunchTarget?
    private var lastStreamBridge: (any WebRTCBridge)?
    private var reconnectTask: Task<Void, Never>?
    /// Identifies the current reconnect task so a finished older one can't clear a newer one.
    private var reconnectTaskID = 0
    /// True once the reconnect task is past its delay and is relaunching the stream.
    private var isRelaunching = false
    /// A failure the relaunched session reported before the relaunch call had returned.
    private var failureDuringRelaunch: (trigger: StreamReconnectTrigger, intent: StreamingDisconnectIntent)?

    init(policy: StreamReconnectPolicy = StreamReconnectPolicy()) {
        self.policy = policy
    }

    func recordLaunchContext(
        target: StreamLaunchTarget,
        bridge: any WebRTCBridge
    ) {
        lastLaunchTarget = target
        lastStreamBridge = bridge
    }

    func reset() {
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectTaskID &+= 1
        isRelaunching = false
        failureDuringRelaunch = nil
        reconnectAttempts = 0
        lastLaunchTarget = nil
        lastStreamBridge = nil
    }

    func reconnectAttemptCount() -> Int {
        reconnectAttempts
    }

    func handleLifecycleChange(
        event: StreamSessionLifecycleEvent,
        environment: StreamReconnectEnvironment
    ) async {
        switch event.lifecycle {
        case .connected:
            if reconnectAttempts > 0 {
                StreamMetricsPipeline.shared.recordMilestone(
                    .reconnectSuccess,
                    context: metricsContext,
                    targetID: metricsTargetID,
                    reconnectAttempt: reconnectAttempts,
                    reconnectOutcome: .success
                )
            }
            // A relaunch that just connected is the task itself: let it finish on its own.
            if !isRelaunching {
                reconnectTask?.cancel()
                reconnectTask = nil
            }
            failureDuringRelaunch = nil
            reconnectAttempts = 0
            await environment.publish([
                .reconnectCompleted,
                .runtimePhaseSet(.streaming)
            ])

        case .failed:
            await scheduleReconnectIfNeeded(
                trigger: .failed,
                intent: .reconnectable,
                environment: environment
            )

        case .disconnected where event.disconnectIntent == .reconnectTransition:
            // The previous session being torn down *for* a reconnect. Treating it as a final
            // disconnect cancelled the reconnect task that was mid-relaunch, so every retry died
            // with URLError "cancelled" and hid the real first error.
            break
        case .disconnected:
            await scheduleReconnectIfNeeded(
                trigger: .disconnected(event.disconnectIntent),
                intent: event.disconnectIntent,
                environment: environment
            )

        default:
            break
        }
    }

    private func scheduleReconnectIfNeeded(
        trigger: StreamReconnectTrigger,
        intent: StreamingDisconnectIntent,
        environment: StreamReconnectEnvironment
    ) async {
        let hasLaunchContext = lastLaunchTarget != nil && lastStreamBridge != nil
        let decision = policy.decision(
            intent: intent,
            autoReconnectEnabled: environment.autoReconnectEnabled,
            currentAttemptCount: reconnectAttempts,
            hasLaunchContext: hasLaunchContext
        )
        guard decision.shouldReconnect else {
            reconnectTask?.cancel()
            reconnectTask = nil
            isRelaunching = false
            failureDuringRelaunch = nil
            StreamTrace.shared.add("Not retrying: \(String(describing: decision.suppressionReason ?? .attemptsExhausted))")
            if reconnectAttempts > 0 {
                StreamMetricsPipeline.shared.recordMilestone(
                    .reconnectFailure,
                    context: metricsContext,
                    targetID: metricsTargetID,
                    disconnectIntent: metricsDisconnectIntent(for: intent),
                    reconnectAttempt: reconnectAttempts,
                    reconnectTrigger: String(describing: trigger),
                    reconnectOutcome: .failure,
                    metadata: ["suppression_reason": String(describing: decision.suppressionReason ?? .attemptsExhausted)]
                )
            }
            await environment.publish([
                .streamDisconnected(intent),
                .reconnectSuppressed(decision.suppressionReason ?? .attemptsExhausted)
            ])
            return
        }

        guard let target = lastLaunchTarget,
              let bridge = lastStreamBridge else {
            return
        }
        guard reconnectTask == nil else {
            // The relaunched session failed before the relaunch call returned. Retry once it has
            // (see finishRelaunch) instead of dropping the failure and stalling.
            if isRelaunching {
                failureDuringRelaunch = (trigger, intent)
            }
            return
        }

        reconnectAttempts += 1
        StreamTrace.shared.add("Retry \(reconnectAttempts) of \(policy.maxAttempts) in a moment")
        StreamMetricsPipeline.shared.recordMilestone(
            .reconnectAttempt,
            context: metricsContext,
            targetID: metricsTargetID,
            disconnectIntent: metricsDisconnectIntent(for: intent),
            reconnectAttempt: reconnectAttempts,
            reconnectTrigger: String(describing: trigger)
        )
        await environment.publish([
            .streamDisconnected(intent),
            .reconnectScheduled(attempt: reconnectAttempts, trigger: trigger)
        ])

        reconnectTaskID &+= 1
        let taskID = reconnectTaskID
        reconnectTask = Task { [weak self, policy, launcher = environment.launcher] in
            try? await Task.sleep(for: policy.retryDelay)
            guard !Task.isCancelled else { return }
            guard await self?.beginRelaunch(taskID: taskID) == true else { return }
            await launcher.disconnectCurrentSession()
            await launcher.relaunch(target, bridge)
            await self?.finishRelaunch(taskID: taskID, environment: environment)
        }
    }

    private func beginRelaunch(taskID: Int) -> Bool {
        guard reconnectTaskID == taskID, reconnectTask != nil else { return false }
        isRelaunching = true
        return true
    }

    /// Runs when a relaunch call has returned: frees the slot and, if the relaunched session
    /// already failed, schedules the next attempt (or reports that attempts ran out).
    private func finishRelaunch(taskID: Int, environment: StreamReconnectEnvironment) async {
        guard reconnectTaskID == taskID else { return }
        reconnectTask = nil
        isRelaunching = false
        guard let pending = failureDuringRelaunch else { return }
        failureDuringRelaunch = nil
        await scheduleReconnectIfNeeded(
            trigger: pending.trigger,
            intent: pending.intent,
            environment: environment
        )
    }

    private var metricsContext: StreamMetricsLaunchContext? {
        switch lastLaunchTarget {
        case .cloud:
            return .cloud
        case .home:
            return .home
        case nil:
            return nil
        }
    }

    private var metricsTargetID: String? {
        lastLaunchTarget?.targetId
    }

    private func metricsDisconnectIntent(
        for intent: StreamingDisconnectIntent
    ) -> StreamMetricsDisconnectIntent {
        switch intent {
        case .userInitiated:
            return .userInitiated
        case .reconnectable:
            return .reconnectable
        case .reconnectTransition:
            return .reconnectTransition
        case .serverInitiated:
            return .serverInitiated
        }
    }
}
