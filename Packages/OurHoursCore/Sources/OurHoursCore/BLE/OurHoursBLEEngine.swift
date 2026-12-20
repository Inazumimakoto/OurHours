import CoreBluetooth
import Foundation
#if os(iOS)
import Synchronization
import UIKit
#endif

#if os(iOS)
private final class BLEBackgroundTask: @unchecked Sendable {
    private struct State {
        var taskID = UIBackgroundTaskIdentifier.invalid
        var isEnded = false
    }

    private let state = Mutex(State())

    init(name: String, onExpire: (@Sendable () -> Void)? = nil) {
        let start: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            let alreadyEnded = self.state.withLock { $0.isEnded }
            guard !alreadyEnded else { return }
            var assigned = UIBackgroundTaskIdentifier.invalid
            assigned = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
                onExpire?()
                self?.end()
            }
            let endImmediately = self.state.withLock { state in
                if state.isEnded {
                    return true
                }
                state.taskID = assigned
                return false
            }
            if endImmediately && assigned != .invalid {
                UIApplication.shared.endBackgroundTask(assigned)
            }
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { start() }
        } else {
            Task { @MainActor in start() }
        }
    }

    deinit {
        end()
    }

    func end() {
        let idToEnd = state.withLock { state -> UIBackgroundTaskIdentifier in
            state.isEnded = true
            let id = state.taskID
            state.taskID = .invalid
            return id
        }
        guard idToEnd != .invalid else { return }
        let finish: @MainActor () -> Void = {
            UIApplication.shared.endBackgroundTask(idToEnd)
        }
        if Thread.isMainThread {
            MainActor.assumeIsolated { finish() }
        } else {
            Task { @MainActor in finish() }
        }
    }
}
#endif

/// CoreBluetooth objects and mutable engine state are confined to `queue`.
public final class OurHoursBLEEngine: NSObject, @unchecked Sendable {
    private final class CentralPeer {
        enum Phase: Equatable {
            case connecting, reconnecting, authenticating, authenticated, cancelling
        }

        let peripheral: CBPeripheral
        let usedAutoReconnect: Bool
        var path: ConnectionPath
        var phase = Phase.connecting
        var phaseChangedAt = Date()
        var handshake: CentralAuthSession?
        var timeoutID: UUID?
        var legacyDisconnectID: UUID?
        var characteristic: CBCharacteristic?
        var wasRestored = false
        var restoredCleanupID: UUID?
        var awaitingServerAuth = false
        var authStartedAt: Date?
        var invalidHandleRetried = false

        init(_ peripheral: CBPeripheral, path: ConnectionPath, usedAutoReconnect: Bool = true) {
            self.peripheral = peripheral
            self.path = path
            self.usedAutoReconnect = usedAutoReconnect
        }
    }

    private struct PeripheralPeer {
        let central: CBCentral
        var handshake: PeripheralAuthSession?
        var timeoutID: UUID?
        var pending: Data?
        var pendingCompletesAuth = false
        var path: ConnectionPath
        let authStartedAt: Date

        var isAuthenticating: Bool { handshake != nil || pendingCompletesAuth }
    }

    private let queue = DispatchQueue(label: "io.github.inazumimakoto.OurHours.ble")
    private let queueKey = DispatchSpecificKey<Bool>()
    private let configStore: PairConfigStore
    private let logStore: EncounterLogStore
    private let metrics = DeviceMetricsProvider()
    private let enableStateRestoration: Bool

    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var pairConfiguration: PairConfiguration?
    private var isAutoRecordingEnabled = true
    private var scanningOverrideEnabled = true
    private var advertisingOverrideEnabled = true
    private var coordinator = SessionCoordinator()
    private var events: [DiagnosticEvent] = []
    private var continuations: [UUID: AsyncStream<EngineSnapshot>.Continuation] = [:]
    private var lastConnectionPath: ConnectionPath?
    private var lastAuthenticatedPeripheralID: UUID?
    private var lastAuthDate: Date?
    private var lastErrorMessage: String?
    private var centralPeers: [UUID: CentralPeer] = [:]
    private var cooldowns: [UUID: Date] = [:]
    private var consecutiveFailureCount: [UUID: Int] = [:]
    private var resubscribeNeededPeers: Set<UUID> = []
    private var lastLoggedAuthByLink: [ActiveLinkKey: Date] = [:]
    private var peripheralConsecutiveFailureCount: [UUID: Int] = [:]
    private var peripheralFailureCooldowns: [UUID: Date] = [:]
    private var peripheralLastAuthAt: [UUID: Date] = [:]
    private var peripheralReauthBurstReferenceAt: [UUID: Date] = [:]
    private var peripheralActiveReauthCount: [UUID: Int] = [:]
    private var peripheralReauthLoggedCooldowns: Set<UUID> = []
    private var lastBackgroundWakeAt: Date?
    private var peripheralPeers: [UUID: PeripheralPeer] = [:]
    private var service: CBMutableService?
    private var authCharacteristic: CBMutableCharacteristic?
    private var servicePublished = false
    private var advertisingStarting = false
    private var peripheralRetryAttempt = 0
    private var peripheralRetryToken: UInt64 = 0
    private var restoredCentrals: [CBCentral] = []
    private var restoredPeripheralIDs: Set<UUID> = []
    private var centralStateReceived = false
    private var peripheralStateReceived = false
    private var launchReconciled = false
    private var launchGraceActive = false
    private var launchGraceToken: UInt64 = 0
    private var needsProtectedConfigReload = false
    private var needsProtectedSessionsReload = false
    #if os(iOS)
    private var launchGraceBackgroundTask: BLEBackgroundTask?
    #endif
    private var heartbeatTimer: DispatchSourceTimer?
    private static let eventLimit = 200

    public init(
        configStore: PairConfigStore = PairConfigStore(), logStore: EncounterLogStore = EncounterLogStore(),
        enableStateRestoration: Bool
    ) {
        self.configStore = configStore
        self.logStore = logStore
        self.enableStateRestoration = enableStateRestoration
        super.init()
        queue.setSpecific(key: queueKey, value: true)
        onQueue {
            loadStores()
        }
    }

    deinit {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        onQueue {
            #if os(iOS)
            launchGraceBackgroundTask?.end()
            launchGraceBackgroundTask = nil
            #endif
            for continuation in continuations.values { continuation.finish() }
        }
    }

    public func start() {
        onQueue {
            guard centralManager == nil else { return }
            record(.lifecycle, "started", "Started BLE engine.")
            launchGraceToken &+= 1
            let token = launchGraceToken
            let shouldUseGrace = !launchReconciled && coordinator.activeSession != nil && canRecord
            launchGraceActive = shouldUseGrace
            #if os(iOS)
            launchGraceBackgroundTask?.end()
            launchGraceBackgroundTask = nil
            if shouldUseGrace {
                launchGraceBackgroundTask = BLEBackgroundTask(name: "OurHoursLaunchGrace") { [weak self] in
                    self?.queue.async { [weak self] in
                        guard let self, self.launchGraceToken == token else { return }
                        self.launchGraceActive = false
                        self.finishLaunch()
                        self.publish()
                    }
                }
            }
            #endif
            let centralOptions: [String: Any]? = enableStateRestoration
                ? [CBCentralManagerOptionRestoreIdentifierKey: BLEConstants.centralRestoreIdentifier] : nil
            let peripheralOptions: [String: Any]? = enableStateRestoration
                ? [CBPeripheralManagerOptionRestoreIdentifierKey: BLEConstants.peripheralRestoreIdentifier] : nil
            centralManager = CBCentralManager(delegate: self, queue: queue, options: centralOptions)
            peripheralManager = CBPeripheralManager(delegate: self, queue: queue, options: peripheralOptions)
            let fallbackDelay = shouldUseGrace
                ? BLEConstants.launchReconnectGraceSeconds
                : 2 * BLEConstants.authTimeoutSeconds
            queue.asyncAfter(deadline: .now() + fallbackDelay) { [weak self] in
                guard let self, self.launchGraceToken == token else { return }
                self.launchGraceActive = false
                self.finishLaunch()
                self.publish()
            }
            publish()
        }
    }

    public func reloadConfigurationIfNeeded() {
        onQueue {
            guard pairConfiguration == nil || needsProtectedConfigReload || needsProtectedSessionsReload else { return }
            var reloadedAny = false
            if pairConfiguration == nil || needsProtectedConfigReload {
                if let loadedConfig = try? configStore.loadPairConfiguration() {
                    pairConfiguration = loadedConfig
                    needsProtectedConfigReload = false
                    reloadedAny = true
                } else if pairConfiguration != nil {
                    needsProtectedConfigReload = false
                }
            }
            if needsProtectedSessionsReload && coordinator.sessions.isEmpty {
                if let loadedSessions = try? logStore.loadSessions() {
                    coordinator = SessionCoordinator(sessions: loadedSessions)
                    needsProtectedSessionsReload = false
                    launchReconciled = false
                    reloadedAny = true
                }
            }
            guard reloadedAny else { return }
            record(.lifecycle, "protectedDataReloaded", "Reloaded protected configuration and session state.")
            refreshRadios()
            reconcileLaunchIfReady()
            publish()
        }
    }

    public func importRecoveredSessions(_ recovered: [EncounterSession]) {
        guard !recovered.isEmpty else { return }
        onQueue {
            guard coordinator.mergeRecoveredSessions(recovered) else { return }
            persistSessions()
            publish()
        }
    }

    public func loadPendingPurges() -> [PairConfiguration] {
        configStore.loadPendingPurges()
    }

    public func enqueuePendingPurge(_ configuration: PairConfiguration) {
        configStore.enqueuePendingPurge(configuration)
    }

    public func removePendingPurge(_ configuration: PairConfiguration) {
        configStore.removePendingPurge(configuration)
    }

    public func currentSnapshot() -> EngineSnapshot {
        onQueue { makeSnapshot() }
    }

    public func snapshotStream() -> AsyncStream<EngineSnapshot> {
        onQueue {
            let id = UUID()
            let (stream, continuation) = AsyncStream.makeStream(
                of: EngineSnapshot.self, bufferingPolicy: .bufferingNewest(1)
            )
            continuation.onTermination = { [weak self] _ in
                self?.queue.async { [weak self] in
                    self?.continuations.removeValue(forKey: id)
                }
            }
            continuations[id] = continuation
            continuation.yield(makeSnapshot())
            return stream
        }
    }

    public func configurePair(_ config: PairConfiguration) {
        onQueue {
            defer { publish() }
            do {
                try configStore.savePairConfiguration(config)
            } catch {
                recordError(.storage, "pairSaveFailed", error)
                return
            }
            clearAllCooldowns()
            needsProtectedConfigReload = false
            let credentialsChanged = pairConfiguration.map {
                $0.pairID != config.pairID || $0.keyEpoch != config.keyEpoch
                    || $0.localRole != config.localRole || $0.sharedSecret != config.sharedSecret
            } ?? true
            if credentialsChanged {
                stopRecording(reason: .unpaired)
                resetPeerHistory()
            }
            pairConfiguration = config
            record(.settings, "pairConfigured", "Saved pair configuration.")
            refreshRadios()
        }
    }

    public func unpair() {
        onQueue {
            defer { publish() }
            stopRecording(reason: .unpaired)
            clearAllCooldowns()
            do {
                try configStore.deletePairConfiguration()
                pairConfiguration = nil
                needsProtectedConfigReload = false
                resetPeerHistory()
                record(.settings, "unpaired", "Removed pair configuration.")
            } catch {
                // Keep pairConfiguration non-nil so the UI stays retryable, while disabling recording.
                configStore.isAutoRecordingEnabled = false
                isAutoRecordingEnabled = false
                recordError(.storage, "pairDeleteFailed", error)
            }
        }
    }

    public func setAutoRecordingEnabled(_ enabled: Bool) {
        onQueue {
            guard enabled != isAutoRecordingEnabled else { return }
            configStore.isAutoRecordingEnabled = enabled
            isAutoRecordingEnabled = enabled
            if enabled {
                refreshRadios()
            } else {
                stopRecording(reason: .autoRecordingDisabled)
            }
            record(.settings, "autoRecordingChanged", "Automatic recording changed.", metadata: ["enabled": String(enabled)])
            publish()
        }
    }

    public func setAdvertisingOverride(_ enabled: Bool) {
        onQueue {
            guard enabled != advertisingOverrideEnabled else { return }
            advertisingOverrideEnabled = enabled
            refreshPeripheral()
            record(.settings, "advertisingOverrideChanged", "Advertising override changed.", metadata: ["enabled": String(enabled)])
            publish()
        }
    }

    public func setScanningOverride(_ enabled: Bool) {
        onQueue {
            guard enabled != scanningOverrideEnabled else { return }
            scanningOverrideEnabled = enabled
            refreshCentral(lookup: enabled)
            record(.settings, "scanningOverrideChanged", "Scanning override changed.", metadata: ["enabled": String(enabled)])
            publish()
        }
    }

    public func simulateDisconnect() {
        onQueue {
            stopRecording(reason: .manualDisconnect)
            record(.lifecycle, "simulatedDisconnect", "Simulated a BLE disconnect.")
            refreshRadios()
            publish()
        }
    }

    public func simulateEngineRestart() {
        onQueue {
            defer { publish() }
            let savedSessions: [EncounterSession]
            do {
                savedSessions = try logStore.loadSessions()
            } catch {
                recordError(.storage, "sessionsLoadFailed", error)
                return
            }
            tearDownLinks()
            clearAllCooldowns()
            coordinator = SessionCoordinator(sessions: savedSessions)
            launchReconciled = false
            launchGraceActive = false
            launchGraceToken &+= 1
            finishLaunch()
            lastConnectionPath = nil
            lastAuthDate = nil
            record(.lifecycle, "simulatedRestart", "Simulated a restart without restored links.")
            refreshRadios()
        }
    }

    public func clearLogs() {
        onQueue {
            defer { publish() }
            do {
                try logStore.clearLogs()
                tearDownLinks()
                clearAllCooldowns()
                launchReconciled = false
                launchGraceActive = false
                launchGraceToken &+= 1
                coordinator = SessionCoordinator()
                events.removeAll()
                lastErrorMessage = nil
                lastConnectionPath = nil
                lastAuthDate = nil
                refreshRadios()
            } catch {
                recordError(.storage, "clearLogsFailed", error)
            }
        }
    }

    public func handleForegroundActivation() {
        onQueue {
            refreshOnActivation(
                kind: "foregroundRefresh",
                message: "Refreshed BLE connections on foreground activation.",
                source: "foregroundCheck",
                extraMetadata: [:]
            )
        }
    }

    public func handleBackgroundWake(source: String) {
        onQueue {
            refreshOnActivation(
                kind: "backgroundWake",
                message: "Refreshed BLE connections from background wake.",
                source: source,
                extraMetadata: ["source": source]
            )
        }
    }

    private func refreshOnActivation(
        kind: String, message: String, source: String, extraMetadata: [String: String]
    ) {
        let now = Date()
        let isForegroundCheck = source == "foregroundCheck" && kind == "foregroundRefresh"
        if !isForegroundCheck {
            if source != "launchLocation", let lastBackgroundWakeAt,
               now.timeIntervalSince(lastBackgroundWakeAt) < BLEConstants.backgroundWakeMinimumIntervalSeconds {
                return
            }
            lastBackgroundWakeAt = now
        }
        if isForegroundCheck, coordinator.recordActiveHeartbeat(at: now, minimumInterval: 30) != nil {
            persistSessions()
            publish()
        }
        let recoveredCentralCooldown = purgeExpiredCooldowns(now: now)
        var recoveredSomething = recoveredCentralCooldown
        if purgeExpiredPeripheralCooldowns(now: now) { recoveredSomething = true }

        // Forgive prior failures on foreground entry before recording newly observed timeouts.
        if isForegroundCheck, !cooldowns.isEmpty || !peripheralFailureCooldowns.isEmpty
            || !consecutiveFailureCount.isEmpty || !peripheralConsecutiveFailureCount.isEmpty
            || !peripheralActiveReauthCount.isEmpty || !resubscribeNeededPeers.isEmpty {
            clearAllCooldowns()
            recoveredSomething = true
        }

        for peer in Array(centralPeers.values)
        where peer.phase == .authenticating {
            if Self.expireAuthIfNeeded(startedAt: peer.authStartedAt, now: now, fail: {
                failCentralAuth(peer, error: $0)
            }) {
                recoveredSomething = true
            }
        }

        for (id, peer) in Array(peripheralPeers) where peer.isAuthenticating {
            if Self.expireAuthIfNeeded(startedAt: peer.authStartedAt, now: now, fail: {
                failPeripheralAuth(id, error: $0, now: now)
            }) {
                recoveredSomething = true
            }
        }

        if !isForegroundCheck, !coordinator.activeLinks.isEmpty {
            if recoveredSomething {
                reconcileLaunchIfReady()
                publish()
            }
            return
        }

        if coordinator.activeLinks.isEmpty {
            let cancellingAgeThreshold: TimeInterval = isForegroundCheck ? 5 : 10
            for (id, peer) in Array(centralPeers) {
                switch peer.phase {
                case .cancelling:
                    if peer.peripheral.state == .disconnected
                        || now.timeIntervalSince(peer.phaseChangedAt) >= cancellingAgeThreshold {
                        centralPeers[id] = nil
                        recoveredSomething = true
                    }
                case .connecting:
                    if isForegroundCheck, peer.peripheral.state != .connected,
                       now.timeIntervalSince(peer.phaseChangedAt) >= 10 {
                        cancel(peer)
                        centralPeers[id] = nil
                        recoveredSomething = true
                    }
                case .reconnecting:
                    let staleAge: TimeInterval = isForegroundCheck ? 10 : 300
                    if peer.peripheral.state != .connected,
                       now.timeIntervalSince(peer.phaseChangedAt) >= staleAge,
                       (isForegroundCheck || peer.peripheral.state == .disconnected) {
                        cancel(peer)
                        centralPeers[id] = nil
                        recoveredSomething = true
                    }
                case .authenticating, .authenticated:
                    break
                }
            }
        }

        if canRecord && coordinator.activeLinks.isEmpty {
            if isForegroundCheck {
                if centralManager?.isScanning == true { centralManager?.stopScan() }
                peripheralRetryAttempt = 0
                refreshRadios()
            } else {
                let managersNotStarted = centralManager == nil || peripheralManager == nil
                let centralNeedsStart = centralManager?.state == .poweredOn && scanningOverrideEnabled
                    && centralManager?.isScanning != true
                let peripheralNeedsStart = peripheralManager?.state == .poweredOn && advertisingOverrideEnabled
                    && (!servicePublished || (!advertisingStarting && peripheralManager?.isAdvertising != true))
                if recoveredSomething || centralNeedsStart || peripheralNeedsStart {
                    if recoveredCentralCooldown, centralManager?.isScanning == true { centralManager?.stopScan() }
                    peripheralRetryAttempt = 0
                    refreshRadios()
                } else if !managersNotStarted {
                    return
                }
            }
            var metadata = extraMetadata
            metadata["recovered"] = String(recoveredSomething)
            record(.lifecycle, kind, message, metadata: metadata)
            reconcileLaunchIfReady()
            publish()
        } else if recoveredSomething {
            reconcileLaunchIfReady()
            publish()
        }
    }

    public func exportJSONData() -> Data {
        onQueue { logStore.exportJSONData(pairConfiguration: pairConfiguration) }
    }

    public func exportSessionsCSVData() -> Data {
        onQueue { logStore.exportSessionsCSVData() }
    }

    public func exportEventsCSVData() -> Data {
        onQueue { logStore.exportEventsCSVData() }
    }

    func onQueue<T>(_ operation: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) == true { return operation() }
        return queue.sync(execute: operation)
    }

    private var canRecord: Bool {
        pairConfiguration != nil && isAutoRecordingEnabled
    }

    private func loadStores() {
        isAutoRecordingEnabled = configStore.isAutoRecordingEnabled
        lastAuthenticatedPeripheralID = configStore.lastAuthenticatedPeripheralID
        var failures: [(String, any Error)] = []
        do {
            events = try logStore.recentEvents(limit: Self.eventLimit)
        } catch {
            failures.append(("eventsLoadFailed", error))
        }
        do {
            coordinator = SessionCoordinator(sessions: try logStore.loadSessions())
        } catch {
            needsProtectedSessionsReload = true
            failures.append(("sessionsLoadFailed", error))
        }
        do {
            pairConfiguration = try configStore.loadPairConfiguration()
        } catch {
            needsProtectedConfigReload = true
            failures.append(("pairLoadFailed", error))
        }
        for (kind, error) in failures { recordError(.storage, kind, error) }
    }

    private func makeSnapshot() -> EngineSnapshot {
        EngineSnapshot(
            isPaired: pairConfiguration != nil, pairConfiguration: pairConfiguration,
            isAutoRecordingEnabled: isAutoRecordingEnabled,
            centralState: centralManager?.state.description ?? "unknown",
            peripheralState: peripheralManager?.state.description ?? "unknown",
            isScanning: centralManager?.isScanning ?? false, isAdvertising: peripheralManager?.isAdvertising ?? false,
            activeLinkCount: coordinator.activeLinks.count,
            activeLinksSummary: coordinator.activeLinks.map { "\($0.role.rawValue): \($0.peerID.uuidString)" }.sorted(),
            activeSession: coordinator.activeSession, sessions: coordinator.sessions, recentEvents: events,
            lastConnectionPath: lastConnectionPath, lastAuthenticatedPeripheralID: lastAuthenticatedPeripheralID,
            lastAuthDate: lastAuthDate, lastErrorMessage: lastErrorMessage,
            advertisingOverrideEnabled: advertisingOverrideEnabled, scanningOverrideEnabled: scanningOverrideEnabled
        )
    }

    private func publish() {
        guard !continuations.isEmpty else { return }
        let snapshot = makeSnapshot()
        for continuation in continuations.values { continuation.yield(snapshot) }
    }

    private func record(_ category: EventCategory, _ kind: String, _ message: String,
                        at: Date = Date(), metadata: [String: String] = [:]) {
        let event = DiagnosticEvent(
            timestamp: at, category: category, kind: kind, message: message, metadata: metadata,
            batteryLevel: metrics.batteryLevel(), appState: metrics.appStateDescription()
        )
        events.append(event)
        if events.count > Self.eventLimit { events.removeFirst(events.count - Self.eventLimit) }
        do {
            try logStore.appendEvent(event)
        } catch {
            lastErrorMessage = "Could not save diagnostic event: \(error.localizedDescription)"
        }
    }

    private func recordError(_ category: EventCategory, _ kind: String, _ error: any Error,
                             metadata: [String: String] = [:]) {
        let message = error is AuthError ? String(describing: error) : error.localizedDescription
        lastErrorMessage = message
        record(category, kind, message, metadata: metadata)
    }

    private func persistSessions() {
        do {
            try logStore.saveSessions(coordinator.sessions)
        } catch {
            recordError(.storage, "sessionsSaveFailed", error)
        }
    }

    private func reconcileLaunchIfReady() {
        guard !launchGraceActive,
              centralStateReceived, peripheralStateReceived,
              !centralPeers.values.contains(where: { $0.path == .restoredConnection && $0.phase == .authenticating }),
              !centralPeers.values.contains(where: { $0.restoredCleanupID != nil }),
              restoredCentrals.isEmpty,
              !peripheralPeers.values.contains(where: { $0.path == .restoredConnection && $0.timeoutID != nil }) else {
            return
        }
        finishLaunch()
    }

    private func finishLaunch(restoredLink: ActiveLinkKey? = nil) {
        guard !launchReconciled else { return }
        launchReconciled = true
        launchGraceActive = false
        launchGraceToken &+= 1
        restoredPeripheralIDs.removeAll()
        #if os(iOS)
        launchGraceBackgroundTask?.end()
        launchGraceBackgroundTask = nil
        #endif
        guard let session = coordinator.activeSession else { return }
        let links: Set<ActiveLinkKey>
        if let restoredLink, session.pairID == pairConfiguration?.pairID {
            links = [restoredLink]
        } else {
            links = []
        }
        coordinator.reconcileActiveSessionsOnLaunch(now: Date(), restoredActiveLinks: links)
        persistSessions()
        record(.session, "launchReconciled", "Reconciled the previous active session.",
               metadata: ["restored": String(!links.isEmpty)])
        updateHeartbeatTimer()
    }

    func authenticated(_ link: ActiveLinkKey, path: ConnectionPath, now: Date = Date()) {
        guard let pairID = pairConfiguration?.pairID, canRecord else { return }
        if !launchReconciled, path == .restoredConnection || launchGraceActive {
            finishLaunch(restoredLink: link)
        } else {
            reconcileLaunchIfReady()
        }
        let wasAlreadyActive = coordinator.activeLinks.contains(link)
        consecutiveFailureCount[link.peerID] = nil
        resubscribeNeededPeers.remove(link.peerID)
        _ = clearCooldown(for: link.peerID)
        if link.role == .peripheral {
            peripheralConsecutiveFailureCount[link.peerID] = nil
            peripheralFailureCooldowns[link.peerID] = nil
            peripheralReauthLoggedCooldowns.remove(link.peerID)
            Self.recordPeripheralAuthSuccess(
                now: now, lastAuth: &peripheralLastAuthAt[link.peerID],
                burstReference: &peripheralReauthBurstReferenceAt[link.peerID],
                burstCount: &peripheralActiveReauthCount[link.peerID]
            )
            for peer in Array(centralPeers.values) where peer.phase != .authenticated {
                cancel(peer)
            }
        }
        lastAuthDate = now
        lastConnectionPath = path
        // Persist the peer UUID for peripheral-role auths as well so cold launches can
        // actively retrieve and reconnect to a partner that only ever connected as central.
        if lastAuthenticatedPeripheralID != link.peerID {
            lastAuthenticatedPeripheralID = link.peerID
            configStore.lastAuthenticatedPeripheralID = link.peerID
        }
        let shouldLogAuth = !wasAlreadyActive
            || (lastLoggedAuthByLink[link].map { now.timeIntervalSince($0) >= 60 } ?? true)
        if shouldLogAuth {
            lastLoggedAuthByLink[link] = now
            record(.auth, "authenticated", "Authenticated BLE peer.",
                   metadata: ["peerID": link.peerID.uuidString, "role": link.role.rawValue, "path": path.rawValue])
        }
        if let session = coordinator.linkAuthenticated(
            link, pairID: pairID, at: now, connectionPath: path, batteryLevel: metrics.batteryLevel()
        ) {
            persistSessions()
            let isResumed = now.timeIntervalSince(session.startedAt) > 1
            record(
                .session,
                isResumed ? "sessionResumed" : "sessionStarted",
                isResumed ? "Resumed a recently interrupted encounter." : "Started an encounter.",
                at: now,
                metadata: ["id": session.id.uuidString]
            )
        } else if coordinator.recordActiveHeartbeat(at: now, minimumInterval: BLEConstants.activeSessionHeartbeatSeconds) != nil {
            persistSessions()
        }
        updateHeartbeatTimer()
    }

    func disconnected(
        _ link: ActiveLinkKey, at: Date = Date(), reason: SessionEndReason,
        errorDescription: String? = nil, isReconnecting: Bool? = nil
    ) {
        lastLoggedAuthByLink[link] = nil
        if let session = coordinator.linkDisconnected(
            link, at: at, endReason: reason, disconnectErrorDescription: errorDescription,
            isAutoReconnectPending: isReconnecting, batteryLevel: metrics.batteryLevel()
        ) {
            didComplete(session)
        }
    }

    private func didComplete(_ session: EncounterSession) {
        persistSessions()
        updateHeartbeatTimer()
        record(.session, "sessionCompleted", "Completed an encounter.", at: session.endedAt ?? Date(),
               metadata: ["id": session.id.uuidString, "reason": session.endReason?.rawValue ?? "unknown"])
    }

    private func updateHeartbeatTimer() {
        guard coordinator.activeSession != nil, !coordinator.activeLinks.isEmpty else {
            heartbeatTimer?.cancel()
            heartbeatTimer = nil
            return
        }
        guard heartbeatTimer == nil else { return }
        let interval = BLEConstants.activeSessionHeartbeatSeconds
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(15))
        timer.setEventHandler { [weak self] in
            self?.recordHeartbeatTick()
        }
        heartbeatTimer = timer
        timer.resume()
    }

    private func recordHeartbeatTick() {
        guard coordinator.recordActiveHeartbeat(at: Date()) != nil else {
            updateHeartbeatTimer()
            return
        }
        persistSessions()
        publish()
    }

    private func stopRecording(reason: SessionEndReason) {
        finishLaunch()
        if let session = coordinator.endActiveSessionForControlChange(
            at: Date(), endReason: reason, batteryLevel: metrics.batteryLevel()
        ) {
            didComplete(session)
        }
        tearDownLinks()
    }

    private func tearDownLinks() {
        heartbeatTimer?.cancel()
        heartbeatTimer = nil
        #if os(iOS)
        launchGraceBackgroundTask?.end()
        launchGraceBackgroundTask = nil
        #endif
        if centralManager?.state == .poweredOn {
            centralManager?.stopScan()
            for peer in centralPeers.values { cancel(peer) }
        } else {
            centralPeers.removeAll()
        }
        clearPeripheralCooldowns()
        resubscribeNeededPeers.removeAll()
        lastBackgroundWakeAt = nil
        lastLoggedAuthByLink.removeAll()
        discardPeripheralService()
    }

    private func resetPeerHistory() {
        configStore.lastAuthenticatedPeripheralID = nil
        lastAuthenticatedPeripheralID = nil
        lastAuthDate = nil
        lastConnectionPath = nil
    }

    private func refreshRadios() {
        refreshCentral(lookup: true)
        refreshPeripheral()
    }
}

private extension CBManagerState {
    var description: String {
        switch self {
        case .unknown: "unknown"
        case .resetting: "resetting"
        case .unsupported: "unsupported"
        case .unauthorized: "unauthorized"
        case .poweredOff: "poweredOff"
        case .poweredOn: "poweredOn"
        @unknown default: "unknown"
        }
    }
}

extension OurHoursBLEEngine: CBCentralManagerDelegate, CBPeripheralDelegate {
    private var hasAuthenticatedCentral: Bool {
        coordinator.activeLinks.contains { $0.role == .central }
    }

    private func refreshCentral(lookup: Bool) {
        guard let manager = centralManager, manager.state == .poweredOn else { return }
        guard canRecord, scanningOverrideEnabled, coordinator.activeLinks.isEmpty else {
            if manager.isScanning { manager.stopScan() }
            return
        }
        if lookup {
            if let id = lastAuthenticatedPeripheralID {
                for peripheral in manager.retrievePeripherals(withIdentifiers: [id]) {
                    connect(peripheral, path: .autoReconnect)
                }
            }
            for peripheral in manager.retrieveConnectedPeripherals(withServices: [BLEConstants.serviceUUID]) {
                connect(peripheral, path: .autoReconnect)
            }
        }
        if !manager.isScanning {
            manager.scanForPeripherals(
                withServices: [BLEConstants.serviceUUID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
            )
        }
    }

    private func connect(_ peripheral: CBPeripheral, path: ConnectionPath, enableAutoReconnect: Bool = true) {
        let id = peripheral.identifier
        guard let manager = centralManager, !hasAuthenticatedCentral, !isInCooldown(id) else { return }
        if centralPeers[id] != nil { return }
        let peer = CentralPeer(peripheral, path: path, usedAutoReconnect: enableAutoReconnect)
        centralPeers[id] = peer
        let options: [String: Any]? = enableAutoReconnect ? [CBConnectPeripheralOptionEnableAutoReconnect: true] : nil
        manager.connect(peripheral, options: options)
        var metadata = ["peerID": id.uuidString, "path": path.rawValue]
        if !enableAutoReconnect {
            metadata["autoReconnect"] = "false"
        }
        record(.central, "connectionRequested", "Requested a BLE connection.", metadata: metadata)
    }

    private func cancel(_ peer: CentralPeer) {
        peer.restoredCleanupID = nil
        guard peer.phase != .cancelling else { return }
        let shouldRemoveImmediately = peer.peripheral.state == .disconnected
        peer.phase = .cancelling
        peer.phaseChangedAt = Date()
        peer.timeoutID = nil
        peer.authStartedAt = nil
        peer.invalidHandleRetried = false
        peer.handshake = nil
        peer.characteristic = nil
        centralManager?.cancelPeripheralConnection(peer.peripheral)
        if shouldRemoveImmediately {
            centralPeers[peer.peripheral.identifier] = nil
        }
    }

    func isInCooldown(_ id: UUID, now: Date = Date()) -> Bool {
        guard let deadline = cooldowns[id] else { return false }
        if now >= deadline {
            cooldowns[id] = nil
            return false
        }
        return true
    }

    @discardableResult
    private func clearCooldown(for id: UUID) -> Bool {
        cooldowns.removeValue(forKey: id) != nil
    }

    @discardableResult
    private func purgeExpiredCooldowns(now: Date = Date()) -> Bool {
        var purged = false
        for (id, deadline) in cooldowns where now >= deadline {
            cooldowns.removeValue(forKey: id)
            purged = true
        }
        return purged
    }

    private func clearAllCooldowns() {
        cooldowns.removeAll()
        consecutiveFailureCount.removeAll()
        resubscribeNeededPeers.removeAll()
        clearPeripheralCooldowns()
    }

    private func clearPeripheralCooldowns() {
        peripheralConsecutiveFailureCount.removeAll()
        peripheralFailureCooldowns.removeAll()
        peripheralLastAuthAt.removeAll()
        peripheralReauthBurstReferenceAt.removeAll()
        peripheralActiveReauthCount.removeAll()
        peripheralReauthLoggedCooldowns.removeAll()
    }

    func enterCooldown(_ id: UUID, duration: TimeInterval = BLEConstants.failedPeerCooldownSeconds) {
        onQueue {
            let deadline = Date().addingTimeInterval(duration)
            cooldowns[id] = deadline
            queue.asyncAfter(deadline: .now() + duration) { [weak self] in
                guard let self, cooldowns[id] == deadline else { return }
                _ = clearCooldown(for: id)
                // Discovery with duplicate filtering may already have seen this peer.
                if centralManager?.isScanning == true { centralManager?.stopScan() }
                refreshCentral(lookup: true)
                publish()
            }
        }
    }

    static func isInvalidHandleError(_ error: any Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == CBATTErrorDomain && nsError.code == CBATTError.invalidHandle.rawValue
    }

    static func isEncryptionTimeoutError(_ error: (any Error)?) -> Bool {
        guard let nsError = error as NSError? else { return false }
        return nsError.domain == CBErrorDomain && nsError.code == CBError.encryptionTimedOut.rawValue
    }

    private static func backoffCooldown(base: TimeInterval, consecutiveFailures: Int) -> TimeInterval {
        switch max(1, consecutiveFailures) {
        case 1:
            return base
        case 2:
            return min(BLEConstants.failedPeerCooldownSeconds, base * 3)
        case 3:
            return min(BLEConstants.failedPeerCooldownSeconds, base * 9)
        default:
            return BLEConstants.failedPeerCooldownSeconds
        }
    }

    static func authFailureCooldown(
        for peerID: UUID,
        lastAuthenticatedPeripheralID: UUID?,
        error: any Error,
        consecutiveFailures: Int = 1
    ) -> TimeInterval {
        guard peerID == lastAuthenticatedPeripheralID else {
            return BLEConstants.failedPeerCooldownSeconds
        }
        return peripheralFailureCooldown(error: error, consecutiveFailures: consecutiveFailures)
    }

    static func peripheralActiveReauthCooldown(burstCount: Int) -> TimeInterval {
        guard burstCount < 4 else { return BLEConstants.failedPeerCooldownSeconds }
        return backoffCooldown(
            base: BLEConstants.peripheralReauthCooldownBaseSeconds, consecutiveFailures: max(2, burstCount) - 1
        )
    }

    static func peripheralFailureCooldown(error: any Error, consecutiveFailures: Int = 1) -> TimeInterval {
        // Keep long cooldown only for hard cryptographic / pairing rejections (wrong key, epoch, role, etc.).
        if let authError = error as? AuthError, authError != .expired {
            return BLEConstants.failedPeerCooldownSeconds
        }
        return backoffCooldown(
            base: BLEConstants.knownPeerAuthFailureCooldownSeconds,
            consecutiveFailures: consecutiveFailures
        )
    }

    static func connectionFailureCooldown(
        for peerID: UUID,
        lastAuthenticatedPeripheralID: UUID?,
        consecutiveFailures: Int = 1
    ) -> TimeInterval {
        guard peerID == lastAuthenticatedPeripheralID else {
            return BLEConstants.failedPeerCooldownSeconds
        }
        return backoffCooldown(
            base: BLEConstants.knownPeerConnectionFailureCooldownSeconds,
            consecutiveFailures: consecutiveFailures
        )
    }

    static func expireAuthIfNeeded(startedAt: Date?, now: Date, fail: (AuthError) -> Void) -> Bool {
        guard let startedAt, now.timeIntervalSince(startedAt) >= BLEConstants.authTimeoutSeconds else { return false }
        fail(.expired)
        return true
    }

    private func failCentralAuth(_ peer: CentralPeer, error: any Error) {
        guard peer.phase == .authenticating else { return }
        let id = peer.peripheral.identifier
        if Self.isInvalidHandleError(error), !peer.invalidHandleRetried,
           peer.peripheral.state == .connected, canRecord, let pairConfiguration {
            peer.invalidHandleRetried = true
            peer.characteristic = nil
            peer.awaitingServerAuth = false
            armCentralHandshake(peer, configuration: pairConfiguration)
            let token = peer.timeoutID
            record(.auth, "invalidHandleRetry", "Retrying full service discovery after invalid GATT handle.",
                   metadata: ["peerID": id.uuidString])
            queue.asyncAfter(deadline: .now() + BLEConstants.invalidHandleRediscoveryDelaySeconds) { [weak self] in
                guard let self, let current = centralPeers[id], current.timeoutID == token,
                      current.phase == .authenticating, current.peripheral.state == .connected else { return }
                current.peripheral.discoverServices(nil)
            }
            return
        }
        recordCentralAuthFailure(id, error: error)
        cancel(peer)
        reconcileLaunchIfReady()
        refreshCentral(lookup: false)
    }

    func recordCentralAuthFailure(_ id: UUID, error: any Error) {
        let failures = (consecutiveFailureCount[id] ?? 0) + 1
        consecutiveFailureCount[id] = failures
        if let authError = error as? AuthError, authError == .expired {
            resubscribeNeededPeers.insert(id)
        }
        let cooldown = Self.authFailureCooldown(
            for: id,
            lastAuthenticatedPeripheralID: lastAuthenticatedPeripheralID,
            error: error,
            consecutiveFailures: failures
        )
        enterCooldown(id, duration: cooldown)
        recordError(
            .auth,
            "centralAuthFailed",
            error,
            metadata: [
                "peerID": id.uuidString,
                "cooldownSeconds": String(Int(cooldown)),
                "failures": String(failures)
            ]
        )
    }

    private func startCentralAuth(_ peer: CentralPeer) {
        guard canRecord, let pairConfiguration, !hasAuthenticatedCentral else {
            cancel(peer)
            reconcileLaunchIfReady()
            return
        }
        peer.characteristic = nil
        armCentralHandshake(peer, configuration: pairConfiguration)
        peer.peripheral.delegate = self
        peer.peripheral.discoverServices([BLEConstants.serviceUUID])
    }

    private func armCentralHandshake(_ peer: CentralPeer, configuration: PairConfiguration) {
        let id = peer.peripheral.identifier
        let token = UUID()
        peer.phase = .authenticating
        peer.phaseChangedAt = Date()
        peer.timeoutID = token
        peer.authStartedAt = Date()
        peer.awaitingServerAuth = false
        peer.handshake = CentralAuthSession(configuration: configuration)
        queue.asyncAfter(deadline: .now() + BLEConstants.authTimeoutSeconds) { [weak self] in
            guard let self, let peer = centralPeers[id], peer.timeoutID == token else { return }
            failCentralAuth(peer, error: AuthError.expired)
            publish()
        }
    }

    private func authenticatingPeer(_ peripheral: CBPeripheral) -> CentralPeer? {
        guard let peer = centralPeers[peripheral.identifier], peer.peripheral === peripheral,
              peer.phase == .authenticating else { return nil }
        return peer
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard central === centralManager else { return }
        defer { publish() }
        record(.central, "stateChanged", central.state.description)
        if central.state == .poweredOn {
            centralStateReceived = true
            for peer in Array(centralPeers.values) where peer.wasRestored && peer.phase == .connecting {
                if peer.peripheral.state == .connected && canRecord {
                    startCentralAuth(peer)
                } else if !canRecord {
                    cancel(peer)
                } else if peer.peripheral.state == .disconnected, peer.restoredCleanupID == nil {
                    let id = peer.peripheral.identifier
                    let token = UUID()
                    peer.restoredCleanupID = token
                    queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in
                        guard let self, let current = centralPeers[id],
                              current.restoredCleanupID == token else { return }
                        current.restoredCleanupID = nil
                        centralPeers[id] = nil
                        reconcileLaunchIfReady()
                        refreshCentral(lookup: true)
                        publish()
                    }
                }
            }
            refreshCentral(lookup: true)
        } else if central.state != .unknown {
            centralStateReceived = central.state != .resetting
            centralPeers.removeAll()
            let now = Date()
            for link in coordinator.activeLinks where link.role == .central {
                disconnected(link, at: now, reason: .bluetoothUnavailable)
            }
        }
        reconcileLaunchIfReady()
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard central === centralManager else { return }
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for peripheral in peripherals {
            peripheral.delegate = self
            let path: ConnectionPath = peripheral.state == .connected ? .restoredConnection : .autoReconnect
            let peer = CentralPeer(peripheral, path: path)
            peer.wasRestored = true
            centralPeers[peripheral.identifier] = peer
        }
        record(.lifecycle, "centralRestored", "Restored central state.", metadata: ["peers": String(peripherals.count)])
        publish()
    }

    public func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        guard central === centralManager, canRecord, scanningOverrideEnabled else { return }
        connect(peripheral, path: .scanDiscovery)
        publish()
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === centralManager else { return }
        defer { publish() }
        guard let peer = centralPeers[peripheral.identifier], peer.peripheral === peripheral else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peer.restoredCleanupID = nil
        switch peer.phase {
        case .cancelling:
            central.cancelPeripheralConnection(peripheral)
        case .connecting, .reconnecting:
            record(.central, "connected", "Connected to BLE peripheral.",
                   metadata: ["peerID": peripheral.identifier.uuidString, "path": peer.path.rawValue])
            startCentralAuth(peer)
        case .authenticating, .authenticated:
            break
        }
    }

    public func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?
    ) {
        guard central === centralManager, let peer = centralPeers[peripheral.identifier],
              peer.peripheral === peripheral else { return }
        let id = peripheral.identifier
        centralPeers[id] = nil
        if peer.phase != .cancelling {
            if peer.usedAutoReconnect, Self.isEncryptionTimeoutError(error),
               canRecord, !hasAuthenticatedCentral, !isInCooldown(id) {
                record(
                    .central,
                    "connectionEncryptionFallback",
                    "Retrying BLE connection without auto-reconnect after encryption timeout.",
                    metadata: ["peerID": id.uuidString, "path": peer.path.rawValue]
                )
                connect(peripheral, path: peer.path, enableAutoReconnect: false)
                publish()
                return
            }
            let failures = (consecutiveFailureCount[id] ?? 0) + 1
            consecutiveFailureCount[id] = failures
            let cooldown = Self.connectionFailureCooldown(
                for: id,
                lastAuthenticatedPeripheralID: lastAuthenticatedPeripheralID,
                consecutiveFailures: failures
            )
            enterCooldown(id, duration: cooldown)
            recordError(
                .central,
                "connectionFailed",
                error ?? TransportError.connectionFailed,
                metadata: [
                    "peerID": id.uuidString,
                    "cooldownSeconds": String(Int(cooldown)),
                    "failures": String(failures)
                ]
            )
        }
        reconcileLaunchIfReady()
        refreshCentral(lookup: true)
        publish()
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
        timestamp: CFAbsoluteTime, isReconnecting: Bool, error: (any Error)?
    ) {
        guard central === centralManager else { return }
        handleCentralDisconnect(
            peripheral, at: Date(timeIntervalSinceReferenceDate: timestamp), isReconnecting: isReconnecting, error: error
        )
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?
    ) {
        let id = peripheral.identifier
        guard central === centralManager, let peer = centralPeers[id], peer.peripheral === peripheral,
              peer.phase != .reconnecting, peer.phase != .connecting else { return }
        let token = UUID()
        let at = Date()
        peer.legacyDisconnectID = token
        // Prefer the newer callback's timestamp and reconnect flag if CoreBluetooth delivers both.
        queue.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
            guard let self, let peer = centralPeers[id], peer.legacyDisconnectID == token else { return }
            handleCentralDisconnect(peer.peripheral, at: at, isReconnecting: nil, error: error)
        }
    }

    private func handleCentralDisconnect(
        _ peripheral: CBPeripheral, at: Date, isReconnecting: Bool?, error: (any Error)?
    ) {
        let id = peripheral.identifier
        guard let peer = centralPeers[id], peer.peripheral === peripheral else { return }
        if peer.phase == .reconnecting, isReconnecting != false { return }
        peer.restoredCleanupID = nil
        peer.legacyDisconnectID = nil
        if !launchReconciled, peer.wasRestored, id == lastAuthenticatedPeripheralID, coordinator.activeSession != nil {
            finishLaunch(restoredLink: .central(id))
        }
        let errorDescription = error?.localizedDescription
        disconnected(.central(id), at: at, reason: .disconnected,
                     errorDescription: errorDescription, isReconnecting: isReconnecting)
        if isReconnecting == true, peer.phase != .cancelling, canRecord {
            peer.phase = .reconnecting
            peer.phaseChangedAt = Date()
            peer.path = .autoReconnect
            peer.handshake = nil
            peer.timeoutID = nil
            peer.authStartedAt = nil
            peer.invalidHandleRetried = false
            peer.characteristic = nil
        } else {
            if isReconnecting == true {
                // A reconnect notification may precede the callback from our cancellation.
                centralManager?.cancelPeripheralConnection(peripheral)
            }
            centralPeers[id] = nil
        }
        var metadata = ["peerID": id.uuidString]
        metadata["error"] = errorDescription
        metadata["isReconnecting"] = isReconnecting.map { String($0) }
        record(.central, "disconnected", "Disconnected from BLE peripheral.", at: at, metadata: metadata)
        reconcileLaunchIfReady()
        refreshCentral(lookup: true)
        publish()
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let peer = authenticatingPeer(peripheral) else { return }
        defer { publish() }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == BLEConstants.serviceUUID }) else {
            failCentralAuth(peer, error: error ?? TransportError.serviceMissing)
            return
        }
        peripheral.discoverCharacteristics([BLEConstants.authCharacteristicUUID], for: service)
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        guard let peer = authenticatingPeer(peripheral), service.uuid == BLEConstants.serviceUUID else { return }
        defer { publish() }
        guard error == nil, let characteristic = service.characteristics?.first(where: {
            $0.uuid == BLEConstants.authCharacteristicUUID && $0.properties.contains([.notify, .write])
        }) else {
            failCentralAuth(peer, error: error ?? TransportError.characteristicMissing)
            return
        }
        peer.characteristic = characteristic
        let peerID = peripheral.identifier
        if characteristic.isNotifying {
            if resubscribeNeededPeers.contains(peerID) {
                record(.auth, "resubscribeRequested", "Resetting stale GATT notification subscription before requesting server hello.",
                       metadata: ["peerID": peerID.uuidString])
                peripheral.setNotifyValue(false, for: characteristic)
            } else {
                // Request a fresh challenge without unsubscribing a live restored partner link.
                record(.auth, "helloSolicited", "Solicited server hello on existing subscription.", metadata: ["peerID": peerID.uuidString, "reason": "existingSubscription"])
                peripheral.writeValue(Data([0x00]), for: characteristic, type: .withResponse)
            }
        } else {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard let peer = authenticatingPeer(peripheral), peer.characteristic === characteristic else { return }
        defer { publish() }
        if let error {
            failCentralAuth(peer, error: error)
        } else if !characteristic.isNotifying {
            if resubscribeNeededPeers.remove(peripheral.identifier) != nil {
                peripheral.setNotifyValue(true, for: characteristic)
            } else {
                failCentralAuth(peer, error: TransportError.subscriptionFailed)
            }
        } else if let token = peer.timeoutID {
            let id = peripheral.identifier
            queue.asyncAfter(deadline: .now() + .milliseconds(1500)) { [weak self] in
                guard let self,
                      let current = centralPeers[id],
                      current.timeoutID == token,
                      current.phase == .authenticating,
                      !current.awaitingServerAuth,
                      let char = current.characteristic,
                      char.isNotifying else { return }
                record(.auth, "helloSolicited", "Solicited server hello after subscribe silence.", metadata: ["peerID": id.uuidString, "reason": "subscribeSilence"])
                current.peripheral.writeValue(Data([0x00]), for: char, type: .withResponse)
                publish()
            }
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard let peer = centralPeers[peripheral.identifier], peer.peripheral === peripheral,
              peer.characteristic === characteristic else { return }
        if let pairConfiguration,
           (peer.phase == .authenticated || (peer.phase == .authenticating && peer.awaitingServerAuth)),
           error == nil, let value = characteristic.value,
           value.count == MutualAuthProtocol.Message.serverHello.length,
           value.dropFirst().first == MutualAuthProtocol.Message.serverHello.rawValue {
            // The peer may have restored or restarted its challenge while this link stayed up.
            if peer.phase == .authenticated {
                peer.path = .restoredConnection
            }
            armCentralHandshake(peer, configuration: pairConfiguration)
        }
        guard peer.phase == .authenticating, var handshake = peer.handshake else { return }
        defer { publish() }
        do {
            if let error { throw error }
            guard let data = characteristic.value else { throw AuthError.invalidLength }
            if peer.awaitingServerAuth {
                try handshake.receiveServerAuth(data)
                peer.phase = .authenticated
                peer.phaseChangedAt = Date()
                peer.timeoutID = nil
                peer.authStartedAt = nil
                peer.invalidHandleRetried = false
                peer.handshake = nil
                authenticated(.central(peripheral.identifier), path: peer.path)
                for other in centralPeers.values where other !== peer { cancel(other) }
                refreshCentral(lookup: false)
            } else {
                let response = try handshake.receiveServerHello(data)
                guard response.count <= peripheral.maximumWriteValueLength(for: .withResponse) else {
                    throw TransportError.messageTooLarge
                }
                peer.handshake = handshake
                peer.awaitingServerAuth = true
                peripheral.writeValue(response, for: characteristic, type: .withResponse)
            }
        } catch {
            failCentralAuth(peer, error: error)
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard let error, let peer = authenticatingPeer(peripheral), peer.characteristic === characteristic else { return }
        failCentralAuth(peer, error: error)
        publish()
    }

    public func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        let id = peripheral.identifier
        guard let peer = centralPeers[id], peer.peripheral === peripheral, peer.phase != .cancelling,
              invalidatedServices.contains(where: { $0.uuid == BLEConstants.serviceUUID }) else { return }
        disconnected(.central(id), reason: .disconnected)
        cancel(peer)
        record(.central, "serviceInvalidated", "The peer removed its OurHours service.",
               metadata: ["peerID": id.uuidString])
        reconcileLaunchIfReady()
        refreshCentral(lookup: false)
        publish()
    }
}

extension OurHoursBLEEngine: CBPeripheralManagerDelegate {
    private func refreshPeripheral() {
        guard let manager = peripheralManager, manager.state == .poweredOn else { return }
        if !canRecord {
            discardPeripheralService()
            return
        }
        if service == nil {
            let characteristic = CBMutableCharacteristic(
                type: BLEConstants.authCharacteristicUUID,
                properties: [.write, .writeWithoutResponse, .notify], value: nil, permissions: [.writeable]
            )
            let newService = CBMutableService(type: BLEConstants.serviceUUID, primary: true)
            newService.characteristics = [characteristic]
            authCharacteristic = characteristic
            service = newService
            manager.add(newService)
        }
        if advertisingOverrideEnabled, servicePublished {
            if !manager.isAdvertising, !advertisingStarting {
                advertisingStarting = true
                manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [BLEConstants.serviceUUID]])
            }
        } else if manager.isAdvertising {
            manager.stopAdvertising()
        }
    }

    private func discardPeripheralService() {
        peripheralPeers.removeAll()
        restoredCentrals.removeAll()
        restoredPeripheralIDs.removeAll()
        peripheralRetryAttempt = 0
        peripheralRetryToken &+= 1
        servicePublished = false
        authCharacteristic = nil
        if let manager = peripheralManager, manager.state == .poweredOn {
            if manager.isAdvertising { manager.stopAdvertising() }
            if let service { manager.remove(service) }
        } else {
            advertisingStarting = false
        }
        service = nil
    }

    private func schedulePeripheralRetry() {
        guard canRecord, peripheralManager?.state == .poweredOn, peripheralRetryAttempt < 3 else { return }
        let delays: [TimeInterval] = [5, 15, 30]
        let delay = delays[peripheralRetryAttempt]
        peripheralRetryAttempt += 1
        peripheralRetryToken &+= 1
        let token = peripheralRetryToken
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.peripheralRetryToken == token else { return }
            self.refreshPeripheral()
            self.publish()
        }
    }

    private func isPeripheralInCooldown(_ id: UUID, now: Date = Date()) -> Bool {
        guard let deadline = peripheralFailureCooldowns[id] else { return false }
        guard now >= deadline else { return true }
        peripheralFailureCooldowns[id] = nil
        peripheralReauthLoggedCooldowns.remove(id)
        return false
    }

    private func purgeExpiredPeripheralCooldowns(now: Date = Date()) -> Bool {
        let count = peripheralFailureCooldowns.count
        for id in peripheralFailureCooldowns.keys {
            _ = isPeripheralInCooldown(id, now: now)
        }
        return peripheralFailureCooldowns.count != count
    }

    static func recordPeripheralAuthSuccess(
        now: Date, lastAuth: inout Date?, burstReference: inout Date?, burstCount: inout Int?
    ) {
        if let reference = burstReference ?? lastAuth,
           now.timeIntervalSince(reference) >= BLEConstants.peripheralReauthBurstWindowSeconds {
            burstCount = nil
        }
        lastAuth = now
        burstReference = now
    }

    static func peripheralReauthDeadline(
        now: Date, lastAuth: Date?, burstReference: inout Date?, burstCount: inout Int?
    ) -> Date? {
        guard let reference = burstReference ?? lastAuth,
              now.timeIntervalSince(reference) < BLEConstants.peripheralReauthBurstWindowSeconds else {
            burstCount = nil
            return nil
        }

        let count = (burstCount ?? 0) + 1
        burstCount = count
        guard count >= 2 else { return nil }

        let deadline = now.addingTimeInterval(peripheralActiveReauthCooldown(burstCount: count))
        // Only time after the enforced cooldown counts toward a quiet window.
        burstReference = deadline
        return deadline
    }

    enum PeripheralAuthRequestDecision {
        case start, pending, reject
    }

    func peripheralAuthRequest(_ id: UUID, pendingSince: Date?, now: Date) -> PeripheralAuthRequestDecision {
        if let pendingSince {
            guard Self.expireAuthIfNeeded(startedAt: pendingSince, now: now, fail: {
                failPeripheralAuth(id, error: $0, now: now)
            }) else { return .pending }
            reconcileLaunchIfReady()
            publish()
        }
        if isPeripheralInCooldown(id, now: now) { return .reject }
        if throttlePeripheralAuthBurst(id, now: now) {
            publish()
            return .reject
        }
        return .start
    }

    private func throttlePeripheralAuthBurst(_ id: UUID, now: Date) -> Bool {
        guard launchReconciled,
              let deadline = Self.peripheralReauthDeadline(
                now: now, lastAuth: peripheralLastAuthAt[id],
                burstReference: &peripheralReauthBurstReferenceAt[id], burstCount: &peripheralActiveReauthCount[id]
              ) else { return false }
        peripheralFailureCooldowns[id] = deadline
        peripheralPeers[id] = nil
        if peripheralReauthLoggedCooldowns.insert(id).inserted {
            record(.auth, "peripheralReauthThrottled", "Throttled repeated hello requests.",
                   metadata: ["peerID": id.uuidString, "cooldownSeconds": String(Int(deadline.timeIntervalSince(now)))])
        }
        return true
    }

    private func startPeripheralAuth(_ central: CBCentral, path: ConnectionPath) {
        let id = central.identifier
        guard let pairConfiguration, canRecord, peripheralPeers[id] == nil, !isPeripheralInCooldown(id) else { return }
        let token = UUID()
        var handshake = PeripheralAuthSession(configuration: pairConfiguration)
        do {
            let hello = try handshake.makeServerHello()
            peripheralPeers[id] = PeripheralPeer(
                central: central, handshake: handshake, timeoutID: token, path: path, authStartedAt: Date()
            )
            try sendNotification(hello, to: id, completesAuth: false)
        } catch {
            failPeripheralAuth(id, error: error)
            return
        }
        queue.asyncAfter(deadline: .now() + BLEConstants.authTimeoutSeconds) { [weak self] in
            guard let self, peripheralPeers[id]?.timeoutID == token else { return }
            failPeripheralAuth(id, error: AuthError.expired)
            reconcileLaunchIfReady()
            publish()
        }
    }

    private func sendNotification(_ data: Data, to id: UUID, completesAuth: Bool) throws {
        guard var peer = peripheralPeers[id], let manager = peripheralManager,
              let authCharacteristic else { throw TransportError.characteristicMissing }
        guard data.count <= peer.central.maximumUpdateValueLength else { throw TransportError.messageTooLarge }
        let sent = manager.updateValue(data, for: authCharacteristic, onSubscribedCentrals: [peer.central])
        peer.pending = sent ? nil : data
        peer.pendingCompletesAuth = !sent && completesAuth
        if sent && completesAuth { peer.timeoutID = nil }
        peripheralPeers[id] = peer
        if sent && completesAuth {
            authenticated(.peripheral(id), path: peer.path)
            refreshCentral(lookup: false)
        }
    }

    private func failPeripheralAuth(_ id: UUID, error: any Error, now: Date = Date()) {
        peripheralPeers[id] = nil
        let failures = (peripheralConsecutiveFailureCount[id] ?? 0) + 1
        peripheralConsecutiveFailureCount[id] = failures
        let cooldown = Self.peripheralFailureCooldown(error: error, consecutiveFailures: failures)
        peripheralFailureCooldowns[id] = now.addingTimeInterval(cooldown)
        recordError(.auth, "peripheralAuthFailed", error, metadata: [
            "peerID": id.uuidString, "cooldownSeconds": String(Int(cooldown)), "failures": String(failures)
        ])
    }

    public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard peripheral === peripheralManager else { return }
        defer { publish() }
        record(.peripheral, "stateChanged", peripheral.state.description)
        if peripheral.state == .poweredOn {
            peripheralStateReceived = true
            peripheralRetryAttempt = 0
            refreshPeripheral()
            let subscribed = restoredCentrals
            restoredCentrals.removeAll()
            for central in subscribed { startPeripheralAuth(central, path: .restoredConnection) }
        } else if peripheral.state != .unknown {
            peripheralStateReceived = peripheral.state != .resetting
            discardPeripheralService()
            let now = Date()
            for link in coordinator.activeLinks where link.role == .peripheral {
                disconnected(link, at: now, reason: .bluetoothUnavailable)
            }
        }
        reconcileLaunchIfReady()
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        guard peripheral === peripheralManager else { return }
        let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] ?? []
        if let restored = services.first(where: { $0.uuid == BLEConstants.serviceUUID }),
           let characteristic = restored.characteristics?.first(where: {
               $0.uuid == BLEConstants.authCharacteristicUUID
           }) as? CBMutableCharacteristic {
            service = restored
            authCharacteristic = characteristic
            servicePublished = true
            restoredCentrals = characteristic.subscribedCentrals ?? []
            restoredPeripheralIDs = Set(restoredCentrals.map(\.identifier))
        }
        record(.lifecycle, "peripheralRestored", "Restored peripheral state.",
               metadata: ["subscribers": String(restoredCentrals.count)])
        publish()
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: (any Error)?) {
        guard peripheral === peripheralManager, service === self.service else { return }
        if let error {
            recordError(.peripheral, "servicePublicationFailed", error)
            self.service = nil
            authCharacteristic = nil
            schedulePeripheralRetry()
        } else {
            servicePublished = true
            peripheralRetryAttempt = 0
            refreshPeripheral()
        }
        publish()
    }

    public func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: (any Error)?) {
        guard peripheral === peripheralManager else { return }
        advertisingStarting = false
        if let error {
            recordError(.peripheral, "advertisingFailed", error)
            schedulePeripheralRetry()
        } else if !canRecord || !advertisingOverrideEnabled {
            if peripheral.state == .poweredOn { peripheral.stopAdvertising() }
        } else {
            peripheralRetryAttempt = 0
            record(.peripheral, "advertising", "Started BLE advertising.")
        }
        publish()
    }

    public func peripheralManager(
        _ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic
    ) {
        guard peripheral === peripheralManager, characteristic === authCharacteristic else { return }
        let id = central.identifier
        guard canRecord, peripheralPeers[id] == nil,
              peripheralAuthRequest(id, pendingSince: nil, now: Date()) == .start else { return }
        startPeripheralAuth(central, path: .incomingPeripheral)
        publish()
    }

    public func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        // CoreBluetooth expects one response to the first request of a write batch.
        guard peripheral === peripheralManager, let request = requests.first else { return }
        let id = request.central.identifier
        guard requests.allSatisfy({
            $0.characteristic.uuid == BLEConstants.authCharacteristicUUID
                && $0.characteristic === authCharacteristic && $0.central.identifier == id
        }) else {
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }
        if requests.count == 1, request.offset == 0, request.value == Data([0x00]) {
            guard canRecord else {
                peripheral.respond(to: request, withResult: .insufficientAuthentication)
                return
            }
            let peer = peripheralPeers[id]
            let pendingSince = peer?.isAuthenticating == true ? peer?.authStartedAt : nil
            switch peripheralAuthRequest(id, pendingSince: pendingSince, now: Date()) {
            case .pending:
                peripheral.respond(to: request, withResult: .success)
                return
            case .reject:
                peripheral.respond(to: request, withResult: .insufficientAuthentication)
                return
            case .start:
                break
            }
            peripheral.respond(to: request, withResult: .success)
            peripheralPeers[id] = nil
            let path: ConnectionPath = (!launchReconciled || coordinator.activeLinks.contains(.peripheral(id))) ? .restoredConnection : .incomingPeripheral
            startPeripheralAuth(request.central, path: path)
            reconcileLaunchIfReady()
            publish()
            return
        }
        defer {
            reconcileLaunchIfReady()
            publish()
        }
        guard canRecord, var peer = peripheralPeers[id], var handshake = peer.handshake, peer.pending == nil else {
            peripheral.respond(to: request, withResult: .insufficientAuthentication)
            return
        }
        var payload = Data()
        for part in requests.sorted(by: { $0.offset < $1.offset }) {
            guard part.offset == payload.count else {
                peripheral.respond(to: request, withResult: .invalidOffset)
                return
            }
            guard let value = part.value, !value.isEmpty,
                  value.count <= MutualAuthProtocol.Message.clientAuth.length - payload.count else {
                peripheral.respond(to: request, withResult: .invalidAttributeValueLength)
                failPeripheralAuth(id, error: AuthError.invalidLength)
                return
            }
            payload.append(value)
        }
        do {
            let response = try handshake.receiveClientAuth(payload)
            guard response.count <= peer.central.maximumUpdateValueLength else { throw TransportError.messageTooLarge }
            peer.handshake = nil
            peripheralPeers[id] = peer
            peripheral.respond(to: request, withResult: .success)
            do {
                try sendNotification(response, to: id, completesAuth: true)
            } catch {
                failPeripheralAuth(id, error: error)
            }
        } catch {
            peripheral.respond(to: request, withResult: .insufficientAuthentication)
            failPeripheralAuth(id, error: error)
        }
    }

    public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        guard peripheral === peripheralManager, canRecord else { return }
        for id in Array(peripheralPeers.keys) {
            guard let peer = peripheralPeers[id], let data = peer.pending else { continue }
            do {
                try sendNotification(data, to: id, completesAuth: peer.pendingCompletesAuth)
                if peripheralPeers[id]?.pending != nil { break }
            } catch {
                failPeripheralAuth(id, error: error)
            }
        }
        reconcileLaunchIfReady()
        publish()
    }

    public func peripheralManager(
        _ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        guard peripheral === peripheralManager, characteristic === authCharacteristic else { return }
        let id = central.identifier
        let wasRestoredSubscriber = restoredPeripheralIDs.contains(id)
            || restoredCentrals.contains { $0.identifier == id }
            || peripheralPeers[id]?.path == .restoredConnection
        if !launchReconciled, wasRestoredSubscriber, coordinator.activeSession != nil {
            finishLaunch(restoredLink: .peripheral(id))
        }
        if peripheralPeers[id]?.isAuthenticating == true, !isPeripheralInCooldown(id) {
            failPeripheralAuth(id, error: TransportError.subscriptionFailed)
        } else {
            peripheralPeers[id] = nil
        }
        restoredCentrals.removeAll { $0.identifier == id }
        restoredPeripheralIDs.remove(id)
        record(.peripheral, "unsubscribed", "BLE central unsubscribed.", metadata: ["peerID": id.uuidString])
        disconnected(.peripheral(id), reason: .peerUnsubscribed)
        refreshCentral(lookup: true)
        reconcileLaunchIfReady()
        publish()
    }
}

private enum TransportError: LocalizedError {
    case connectionFailed, serviceMissing, characteristicMissing, subscriptionFailed, messageTooLarge

    var errorDescription: String? {
        switch self {
        case .connectionFailed: "Could not connect to the BLE peripheral."
        case .serviceMissing: "The peer did not publish the OurHours service."
        case .characteristicMissing: "The peer did not publish the OurHours authentication characteristic."
        case .subscriptionFailed: "Could not subscribe to authentication notifications."
        case .messageTooLarge: "The BLE link cannot carry the authentication message."
        }
    }
}
