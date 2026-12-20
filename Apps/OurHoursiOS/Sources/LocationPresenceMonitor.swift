@preconcurrency import CoreLocation
import Foundation
import Observation
import OurHoursCore
import UIKit

/// Collects passive visits and significant changes, with explicit fixes in the foreground.
@MainActor
@Observable
final class LocationPresenceMonitor: NSObject, CLLocationManagerDelegate {
    private static let enabledKey = "ourhours.locationPresenceEnabled"
    private static let legacyWakeKey = "ourhours.locationWakeEnabled"
    private static let legacyAnchorRegionID = "ourhours.anchor"
    private static let minimumCrossSourceWakeIntervalSeconds: TimeInterval = 15 * 60

    private let manager: CLLocationManager
    @ObservationIgnored private lazy var fixManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        return manager
    }()
    private let defaults: UserDefaults
    private let onVisit: @MainActor (LocationVisitRecord, Bool) -> Void
    private let onPoint: @MainActor (LocationPointSample) -> Void
    private let onWake: @MainActor (String) -> Void
    private let shouldSkipBackgroundWake: @MainActor () -> Bool

    private var pendingAlwaysUpgrade = false
    private var pendingFixSource: LocationSampleSource?
    private var pendingFixContinuations: [(id: UUID, continuation: CheckedContinuation<Void, Never>)] = []
    private var lastWakeAt = Date.distantPast

    private(set) var isEnabled: Bool
    private(set) var authorizationStatus: CLAuthorizationStatus
    private(set) var accuracyAuthorization: CLAccuracyAuthorization
    private(set) var isMonitoring = false
    private(set) var lastCaptureDate: Date?

    init(
        defaults: UserDefaults = .standard,
        onVisit: @escaping @MainActor (LocationVisitRecord, Bool) -> Void,
        onPoint: @escaping @MainActor (LocationPointSample) -> Void,
        onWake: @escaping @MainActor (String) -> Void,
        shouldSkipBackgroundWake: @escaping @MainActor () -> Bool = { false }
    ) {
        self.defaults = defaults
        self.onVisit = onVisit
        self.onPoint = onPoint
        self.onWake = onWake
        self.shouldSkipBackgroundWake = shouldSkipBackgroundWake
        self.manager = CLLocationManager()

        if defaults.object(forKey: Self.enabledKey) != nil {
            self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        } else if defaults.object(forKey: Self.legacyWakeKey) != nil {
            self.isEnabled = defaults.bool(forKey: Self.legacyWakeKey)
        } else {
            self.isEnabled = false
        }

        self.authorizationStatus = manager.authorizationStatus
        self.accuracyAuthorization = manager.accuracyAuthorization
        super.init()

        manager.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(didEnterBackground(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil
        )
    }

    var isReducedAccuracyWarning: Bool {
        isEnabled
            && (authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse)
            && accuracyAuthorization == .reducedAccuracy
    }

    var needsSettingsGuidance: Bool {
        isEnabled && (
            authorizationStatus == .authorizedWhenInUse
                || authorizationStatus == .denied
                || authorizationStatus == .restricted
                || accuracyAuthorization == .reducedAccuracy
        )
    }

    var statusDescription: String {
        guard isEnabled else { return OHText("オフ", "關閉") }
        switch authorizationStatus {
        case .authorizedAlways:
            if accuracyAuthorization == .reducedAccuracy {
                return OHText("稼働中（「正確な位置情報」オフのため精度不足）", "運作中（未開啟「準確位置」，精確度較低）")
            }
            return isMonitoring ? OHText("稼働中（正確な位置・常に許可）", "運作中（已開啟準確位置，一律允許）") : OHText("許可済み（開始待機中）", "已允許（等待啟動）")
        case .authorizedWhenInUse:
            return OHText("「使用中のみ」許可（バックグラウンド補完には「常に許可」が必要）", "僅允許使用 App 期間取用（在背景補足紀錄需要選擇「永遠」）")
        case .notDetermined:
            return OHText("許可待ち", "等待授權")
        case .denied, .restricted:
            return OHText("未許可（設定から許可してください）", "尚未允許（請前往「設定」開啟）")
        @unknown default:
            return "確認中"
        }
    }

    func startIfAuthorized() {
        refreshStatus()
        guard isEnabled, authorizationStatus == .authorizedAlways else {
            stopMonitoring()
            return
        }
        startMonitoring()
    }

    func enableAndRequestAuthorization() {
        isEnabled = true
        defaults.set(true, forKey: Self.enabledKey)
        refreshStatus()

        switch authorizationStatus {
        case .notDetermined:
            pendingAlwaysUpgrade = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            pendingAlwaysUpgrade = true
            manager.requestAlwaysAuthorization()
        case .authorizedAlways:
            pendingAlwaysUpgrade = false
            startMonitoring()
            requestFreshFix(source: .foregroundFix)
        case .denied, .restricted:
            pendingAlwaysUpgrade = false
            stopMonitoring()
        @unknown default:
            break
        }
    }

    func disable() {
        isEnabled = false
        pendingAlwaysUpgrade = false
        defaults.set(false, forKey: Self.enabledKey)
        stopMonitoring()
    }

    func requestFreshFix(source: LocationSampleSource) {
        refreshStatus()
        guard UIApplication.shared.applicationState != .background,
              isEnabled,
              authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse else {
            cancelPendingFix()
            return
        }
        guard pendingFixSource == nil else { return }
        pendingFixSource = source
        fixManager.desiredAccuracy = source == .manualSyncFix
            ? kCLLocationAccuracyNearestTenMeters
            : kCLLocationAccuracyHundredMeters
        fixManager.requestLocation()
    }

    func requestFreshFixAndWait(source: LocationSampleSource, timeoutSeconds: TimeInterval = 4.0) async {
        guard UIApplication.shared.applicationState != .background else {
            cancelPendingFix()
            return
        }
        guard !Task.isCancelled else { return }
        let waiterID = UUID()
        let timeout = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0.5, timeoutSeconds)))
            } catch {
                return
            }
            self?.resumeFixWaiter(id: waiterID)
        }
        defer { timeout.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume()
                    return
                }
                pendingFixContinuations.append((id: waiterID, continuation: continuation))
                requestFreshFix(source: source)
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                self?.resumeFixWaiter(id: waiterID)
            }
        }
    }

    @objc private func didEnterBackground(_ notification: Notification) {
        cancelPendingFix()
    }

    private func cancelPendingFix() {
        if pendingFixSource != nil { fixManager.stopUpdatingLocation() }
        finishPendingFixRequest()
    }

    private func finishPendingFixRequest() {
        pendingFixSource = nil
        let waiters = pendingFixContinuations
        pendingFixContinuations.removeAll()
        for waiter in waiters {
            waiter.continuation.resume()
        }
    }

    private func resumeFixWaiter(id: UUID) {
        guard let index = pendingFixContinuations.firstIndex(where: { $0.id == id }) else { return }
        let waiter = pendingFixContinuations.remove(at: index)
        if pendingFixContinuations.isEmpty { cancelPendingFix() }
        waiter.continuation.resume()
    }

    private func emitWake(_ source: String) {
        guard !shouldSkipBackgroundWake() else { return }
        let now = Date.now
        guard now.timeIntervalSince(lastWakeAt) >= Self.minimumCrossSourceWakeIntervalSeconds else { return }
        lastWakeAt = now
        onWake(source)
    }

    private nonisolated func runOnMainActor(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { work() }
        } else {
            Task { @MainActor in work() }
        }
    }

    private func startMonitoring() {
        clearLegacyAnchorRegion()
        guard !isMonitoring else { return }
        if CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
        manager.startMonitoringVisits()
        isMonitoring = true
    }

    private func stopMonitoring() {
        clearLegacyAnchorRegion()
        cancelPendingFix()
        guard isMonitoring else { return }
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
        isMonitoring = false
    }

    private func clearLegacyAnchorRegion() {
        for region in manager.monitoredRegions where region.identifier == Self.legacyAnchorRegionID {
            manager.stopMonitoring(for: region)
        }
    }

    private func refreshStatus() {
        authorizationStatus = manager.authorizationStatus
        accuracyAuthorization = manager.accuracyAuthorization
    }

    private func handleAuthChange() {
        refreshStatus()
        switch authorizationStatus {
        case .authorizedAlways:
            let didUpgrade = pendingAlwaysUpgrade
            pendingAlwaysUpgrade = false
            if isEnabled {
                startMonitoring()
                if didUpgrade { requestFreshFix(source: .foregroundFix) }
            }
        case .authorizedWhenInUse:
            if isEnabled && pendingAlwaysUpgrade {
                manager.requestAlwaysAuthorization()
            } else {
                stopMonitoring()
            }
        case .denied, .restricted, .notDetermined:
            pendingAlwaysUpgrade = false
            stopMonitoring()
        @unknown default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let managerID = ObjectIdentifier(manager)
        runOnMainActor { [weak self] in
            guard let self, managerID == ObjectIdentifier(self.manager) else { return }
            self.handleAuthChange()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let managerID = ObjectIdentifier(manager)
        let samples = locations.map { (
            timestamp: $0.timestamp,
            latitude: $0.coordinate.latitude,
            longitude: $0.coordinate.longitude,
            accuracy: $0.horizontalAccuracy
        ) }

        runOnMainActor { [weak self] in
            guard let self, self.isEnabled else { return }
            let isPassive = managerID == ObjectIdentifier(self.manager)
            let source: LocationSampleSource
            if isPassive {
                source = .significantChange
                self.emitWake("significantLocation")
            } else {
                guard let pending = self.pendingFixSource else { return }
                self.finishPendingFixRequest()
                guard UIApplication.shared.applicationState != .background else { return }
                source = pending
            }
            let now = Date.now
            let valid = samples.filter { $0.accuracy >= 0 }
            let recent = valid.filter { now.timeIntervalSince($0.timestamp) <= 180 }
            let chosen: (timestamp: Date, latitude: Double, longitude: Double, accuracy: Double)?
            if let freshBest = recent.min(by: { $0.accuracy < $1.accuracy }) {
                chosen = freshBest
            } else {
                let acceptable = valid.filter { now.timeIntervalSince($0.timestamp) <= 900 }
                chosen = acceptable.max(by: { $0.timestamp < $1.timestamp })
            }
            guard let best = chosen, best.accuracy <= LocationProximityMatcher.maxAcceptedAccuracyMeters else { return }

            self.lastCaptureDate = now
            self.onPoint(LocationPointSample(
                timestamp: best.timestamp,
                latitude: best.latitude,
                longitude: best.longitude,
                horizontalAccuracy: best.accuracy,
                source: source
            ))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let lat = visit.coordinate.latitude
        let lon = visit.coordinate.longitude
        let acc = visit.horizontalAccuracy
        let rawArrival = visit.arrivalDate
        let rawDeparture = visit.departureDate

        runOnMainActor { [weak self] in
            guard let self, self.isEnabled else { return }
            let now = Date.now
            self.lastCaptureDate = now

            let arrivalUnknown = (rawArrival == .distantPast)
            let departedAt: Date? = (rawDeparture == .distantFuture) ? nil : rawDeparture
            let arrivedAt = arrivalUnknown ? (departedAt ?? now) : rawArrival
            let record = LocationVisitRecord(
                latitude: lat,
                longitude: lon,
                horizontalAccuracy: acc,
                arrivedAt: arrivedAt,
                departedAt: departedAt,
                recordedAt: now
            )
            self.onVisit(record, arrivalUnknown)
            self.emitWake(departedAt == nil ? "locationVisitArrival" : "locationVisitDeparture")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        let managerID = ObjectIdentifier(manager)
        runOnMainActor { [weak self] in
            guard let self, managerID != ObjectIdentifier(self.manager) else { return }
            self.finishPendingFixRequest()
        }
    }
}
