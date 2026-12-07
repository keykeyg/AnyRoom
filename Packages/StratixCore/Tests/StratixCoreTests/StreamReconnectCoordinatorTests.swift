// StreamReconnectCoordinatorTests.swift
// Exercises stream reconnect coordinator behavior.
//

import Testing
import DiagnosticsKit
import os
@testable import StratixCore
import StratixModels
import StreamingCore

@MainActor
@Suite(.serialized)
struct StreamReconnectCoordinatorTests {
    @Test
    func recordLaunchContext_andReset_trackReconnectState() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        await coordinator.recordLaunchContext(target: .cloud(makeTitleID()), bridge: TestWebRTCBridge())
        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "failed")),
                disconnectIntent: .reconnectable
            ),
            environment: makeReconnectEnvironment()
        )
        try? await Task.sleep(for: .milliseconds(20))
        #expect(await coordinator.reconnectAttemptCount() == 1)
        await coordinator.reset()
        #expect(await coordinator.reconnectAttemptCount() == 0)
    }

    /// The old session being torn down for a reconnect reports "disconnected". That event used to
    /// cancel the reconnect that was relaunching the stream, so every retry died as "cancelled".
    @Test
    func reconnectTransitionDisconnect_doesNotCancelRelaunchInFlight() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        let environmentBox = ReconnectEnvironmentBox()
        var published: [StreamAction] = []
        var relaunchWasCancelled: Bool?

        await coordinator.recordLaunchContext(target: .home(consoleId: "console-1"), bridge: TestWebRTCBridge())
        let environment = makeReconnectEnvironment(
            relaunch: { _, _ in
                if let environment = environmentBox.value {
                    await coordinator.handleLifecycleChange(
                        event: StreamSessionLifecycleEvent(
                            lifecycle: .disconnected,
                            disconnectIntent: .reconnectTransition
                        ),
                        environment: environment
                    )
                }
                try? await Task.sleep(for: .milliseconds(20))
                relaunchWasCancelled = Task.isCancelled
            },
            publish: { published.append(contentsOf: $0) }
        )
        environmentBox.value = environment

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .signaling, message: "first failure")),
                disconnectIntent: .reconnectable
            ),
            environment: environment
        )
        try? await Task.sleep(for: .milliseconds(150))

        #expect(relaunchWasCancelled == false)
        #expect(published.contains { action in
            if case .reconnectSuppressed = action { return true }
            return false
        } == false)
    }

    /// A relaunched session can fail before the relaunch call has returned. That failure used to
    /// be dropped, which stalled the retries after the second attempt.
    @Test
    func failureReportedDuringRelaunch_chainsRetriesUntilExhausted() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        let environmentBox = ReconnectEnvironmentBox()
        var published: [StreamAction] = []
        var relaunchCalls = 0

        await coordinator.recordLaunchContext(target: .home(consoleId: "console-1"), bridge: TestWebRTCBridge())
        let environment = makeReconnectEnvironment(
            relaunch: { _, _ in
                relaunchCalls += 1
                if let environment = environmentBox.value {
                    await coordinator.handleLifecycleChange(
                        event: StreamSessionLifecycleEvent(
                            lifecycle: .failed(StreamError(code: .signaling, message: "still failing")),
                            disconnectIntent: .reconnectable
                        ),
                        environment: environment
                    )
                }
            },
            publish: { published.append(contentsOf: $0) }
        )
        environmentBox.value = environment

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .signaling, message: "first failure")),
                disconnectIntent: .reconnectable
            ),
            environment: environment
        )
        try? await Task.sleep(for: .milliseconds(400))

        #expect(relaunchCalls == 3)
        #expect(published.contains(.reconnectScheduled(attempt: 3, trigger: .failed)))
        #expect(published.contains(.reconnectSuppressed(.attemptsExhausted)))
    }

    /// A relaunch that connects must not be cancelled by its own "connected" event.
    @Test
    func connectedDuringRelaunch_leavesRelaunchRunningAndResetsAttempts() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        let environmentBox = ReconnectEnvironmentBox()
        var relaunchWasCancelled: Bool?

        await coordinator.recordLaunchContext(target: .home(consoleId: "console-1"), bridge: TestWebRTCBridge())
        let environment = makeReconnectEnvironment(
            relaunch: { _, _ in
                if let environment = environmentBox.value {
                    await coordinator.handleLifecycleChange(
                        event: StreamSessionLifecycleEvent(lifecycle: .connected, disconnectIntent: .reconnectable),
                        environment: environment
                    )
                }
                relaunchWasCancelled = Task.isCancelled
            }
        )
        environmentBox.value = environment

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .webrtc, message: "connection lost")),
                disconnectIntent: .reconnectable
            ),
            environment: environment
        )
        try? await Task.sleep(for: .milliseconds(150))

        #expect(relaunchWasCancelled == false)
        #expect(await coordinator.reconnectAttemptCount() == 0)
    }

    @Test
    func reset_cancelsPendingReconnectTask() async {
        let coordinator = StreamReconnectCoordinator(
            policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .milliseconds(100))
        )
        let session = makeStreamingSession()
        var relaunched = false

        await coordinator.recordLaunchContext(target: .cloud(makeTitleID()), bridge: TestWebRTCBridge())

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail")),
                disconnectIntent: session.disconnectIntent
            ),
            environment: makeReconnectEnvironment(
                autoReconnectEnabled: true,
                relaunch: { _, _ in relaunched = true }
            )
        )

        await coordinator.reset()
        try? await Task.sleep(for: .milliseconds(150))

        #expect(await coordinator.reconnectAttemptCount() == 0)
        #expect(relaunched == false)
    }

    @Test
    func handleLifecycleChange_failed_schedulesCloudReconnectWhenEligible() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        let session = makeStreamingSession()
        let bridge = TestWebRTCBridge()
        var published: [StreamAction] = []
        var disconnected = false
        var reconnectedTarget: StreamLaunchTarget?

        await coordinator.recordLaunchContext(target: .cloud(makeTitleID()), bridge: bridge)

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail")),
                disconnectIntent: session.disconnectIntent
            ),
            environment: makeReconnectEnvironment(
                autoReconnectEnabled: true,
                disconnectCurrentSession: { disconnected = true },
                relaunch: { target, _ in reconnectedTarget = target },
                publish: { published.append(contentsOf: $0) }
            )
        )
        try? await Task.sleep(for: .milliseconds(20))

        #expect(published.contains(.reconnectScheduled(attempt: 1, trigger: .failed)))
        #expect(disconnected == true)
        #expect(reconnectedTarget == .cloud(makeTitleID()))
    }

    @Test
    func handleLifecycleChange_disconnected_suppressesReconnectWhenPolicyRejectsIt() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 0, retryDelay: .zero))
        let session = makeStreamingSession()
        var published: [StreamAction] = []
        var reconnected = false

        await coordinator.recordLaunchContext(target: .cloud(makeTitleID()), bridge: TestWebRTCBridge())

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .disconnected,
                disconnectIntent: session.disconnectIntent
            ),
            environment: makeReconnectEnvironment(
                autoReconnectEnabled: true,
                relaunch: { _, _ in reconnected = true },
                publish: { published.append(contentsOf: $0) }
            )
        )

        #expect(reconnected == false)
        #expect(published.contains(.reconnectSuppressed(.attemptsExhausted)))
    }

    @Test
    func handleLifecycleChange_homeReconnect_usesHomeTarget() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .zero))
        let session = makeStreamingSession()
        let bridge = TestWebRTCBridge()
        var relaunchedTarget: StreamLaunchTarget?

        await coordinator.recordLaunchContext(target: .home(consoleId: "console-1"), bridge: bridge)

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .network, message: "network")),
                disconnectIntent: session.disconnectIntent
            ),
            environment: makeReconnectEnvironment(
                autoReconnectEnabled: true,
                relaunch: { target, _ in relaunchedTarget = target }
            )
        )
        try? await Task.sleep(for: .milliseconds(20))

        #expect(relaunchedTarget == .home(consoleId: "console-1"))
    }

    @Test
    func explicitStop_followedByReset_doesNotLeaveReconnectTaskRunning() async {
        let coordinator = StreamReconnectCoordinator(
            policy: StreamReconnectPolicy(maxAttempts: 3, retryDelay: .milliseconds(100))
        )
        let session = makeStreamingSession()
        var disconnectCalls = 0
        var relaunchCalls = 0

        await coordinator.recordLaunchContext(target: .cloud(makeTitleID()), bridge: TestWebRTCBridge())

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail")),
                disconnectIntent: session.disconnectIntent
            ),
            environment: makeReconnectEnvironment(
                autoReconnectEnabled: true,
                disconnectCurrentSession: { disconnectCalls += 1 },
                relaunch: { _, _ in relaunchCalls += 1 }
            )
        )

        await coordinator.reset()
        try? await Task.sleep(for: .milliseconds(150))

        #expect(disconnectCalls == 0)
        #expect(relaunchCalls == 0)
        #expect(await coordinator.reconnectAttemptCount() == 0)
    }

    @Test
    func reconnectLifecycle_recordsAttemptsSuccessAndFailureMilestones() async {
        let coordinator = StreamReconnectCoordinator(policy: StreamReconnectPolicy(maxAttempts: 1, retryDelay: .zero))
        let records = OSAllocatedUnfairLock(initialState: [StreamMetricsRecord]())
        let token = StreamMetricsPipeline.shared.registerSink(
            StreamMetricsSink(name: #function) { record in
                records.withLock { $0.append(record) }
            }
        )
        defer { StreamMetricsPipeline.shared.unregisterSink(token) }

        await coordinator.recordLaunchContext(target: .cloud(makeTitleID("metrics-reconnect")), bridge: TestWebRTCBridge())

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail")),
                disconnectIntent: .reconnectable
            ),
            environment: makeReconnectEnvironment(autoReconnectEnabled: true)
        )
        try? await Task.sleep(for: .milliseconds(20))

        var reconnectRecords = records.withLock { allRecords in
            allRecords.compactMap { record -> StreamMetricsMilestoneRecord? in
                guard case .milestone(let milestone) = record.payload else { return nil }
                return milestone.targetID == "metrics-reconnect" ? milestone : nil
            }
        }
        #expect(reconnectRecords.contains { $0.milestone == StreamMetricsMilestone.reconnectAttempt && $0.reconnectAttempt == 1 })

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .connected,
                disconnectIntent: .reconnectable
            ),
            environment: makeReconnectEnvironment(autoReconnectEnabled: true)
        )
        reconnectRecords = records.withLock { allRecords in
            allRecords.compactMap { record -> StreamMetricsMilestoneRecord? in
                guard case .milestone(let milestone) = record.payload else { return nil }
                return milestone.targetID == "metrics-reconnect" ? milestone : nil
            }
        }
        #expect(reconnectRecords.contains { $0.milestone == StreamMetricsMilestone.reconnectSuccess && $0.reconnectOutcome == StreamMetricsReconnectOutcome.success })

        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail")),
                disconnectIntent: .reconnectable
            ),
            environment: makeReconnectEnvironment(autoReconnectEnabled: true)
        )
        try? await Task.sleep(for: .milliseconds(20))
        await coordinator.handleLifecycleChange(
            event: StreamSessionLifecycleEvent(
                lifecycle: .failed(StreamError(code: .unknown, message: "decode fail again")),
                disconnectIntent: .reconnectable
            ),
            environment: makeReconnectEnvironment(autoReconnectEnabled: true)
        )

        reconnectRecords = records.withLock { allRecords in
            allRecords.compactMap { record -> StreamMetricsMilestoneRecord? in
                guard case .milestone(let milestone) = record.payload else { return nil }
                return milestone.targetID == "metrics-reconnect" ? milestone : nil
            }
        }
        #expect(reconnectRecords.contains { $0.milestone == StreamMetricsMilestone.reconnectFailure && $0.reconnectOutcome == StreamMetricsReconnectOutcome.failure })
    }
}

/// Lets a relaunch closure feed lifecycle events back with the same environment it was built in.
@MainActor
private final class ReconnectEnvironmentBox {
    var value: StreamReconnectEnvironment?
}

private func makeReconnectEnvironment(
    autoReconnectEnabled: Bool = true,
    disconnectCurrentSession: @escaping @Sendable @MainActor () async -> Void = {},
    relaunch: @escaping @Sendable @MainActor (StreamLaunchTarget, any WebRTCBridge) async -> Void = { _, _ in },
    publish: @escaping @Sendable @MainActor ([StreamAction]) -> Void = { _ in }
) -> StreamReconnectEnvironment {
    StreamReconnectEnvironment(
        autoReconnectEnabled: autoReconnectEnabled,
        launcher: StreamReconnectLauncher(
            disconnectCurrentSession: disconnectCurrentSession,
            relaunch: relaunch
        ),
        publish: publish
    )
}
