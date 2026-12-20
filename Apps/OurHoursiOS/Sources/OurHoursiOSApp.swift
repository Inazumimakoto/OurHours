@preconcurrency import BackgroundTasks
import CloudKit
import CoreBluetooth
import OurHoursCore
import SwiftUI
import Synchronization
import UIKit
@preconcurrency import UserNotifications

@main
struct OurHoursiOSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLaunchSplash = {
        #if DEBUG
        return ScreenshotScene.current == nil
        #else
        return true
        #endif
    }()
    @State private var launchSplashID = UUID()

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if let model = delegate.appModel {
                        #if DEBUG
                        RootFoamView(
                            appModel: model,
                            activeDebugPreset: delegate.activeDebugPreset,
                            onSelectDebugPreset: { delegate.selectDebugPreset($0) },
                            onReplayLaunchAnimation: {
                                launchSplashID = UUID()
                                showLaunchSplash = true
                            }
                        )
                        .id(delegate.modelSessionID)
                        #else
                        RootFoamView(appModel: model)
                        #endif
                    } else {
                        Color("LaunchBackground")
                            .ignoresSafeArea()
                    }
                }

                if showLaunchSplash, delegate.appModel != nil {
                    LaunchSplashOverlayView {
                        showLaunchSplash = false
                    }
                    .id(launchSplashID)
                    .zIndex(10)
                }
            }
            .preferredColorScheme(.light)
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                delegate.appModel?.refreshCycleDay()
            }
            .onOpenURL { url in
                delegate.appModel?.handleDeepLink(url)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    delegate.handleForegroundActivation()
                } else {
                    delegate.handleForegroundDeactivation()
                    if newPhase == .background {
                        delegate.scheduleBackgroundTasks()
                    }
                }
            }
            .onChange(of: delegate.backgroundTasksEnabled) {
                delegate.scheduleBackgroundTasks()
            }
        }
    }
}

private final class BackgroundTaskCoordinator: @unchecked Sendable {
    private struct State {
        var isCompleted = false
        var isExpired = false
        var workTask: Task<Void, Never>?
    }

    private let task: BGTask
    private let state = Mutex(State())

    init(task: BGTask) {
        self.task = task
    }

    func attachWork(_ work: Task<Void, Never>) {
        let shouldCancel = state.withLock { state -> Bool in
            if state.isExpired || state.isCompleted {
                return true
            }
            state.workTask = work
            return false
        }
        if shouldCancel {
            work.cancel()
        }
    }

    func expire() {
        let workToCancel = state.withLock { state -> Task<Void, Never>? in
            state.isExpired = true
            return state.workTask
        }
        workToCancel?.cancel()
        complete(success: false)
    }

    func complete(success: Bool) {
        let result = state.withLock { state -> Bool? in
            guard !state.isCompleted else { return nil }
            state.isCompleted = true
            state.workTask = nil
            return success && !state.isExpired
        }
        if let result {
            task.setTaskCompleted(success: result)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, ObservableObject, UNUserNotificationCenterDelegate {
    static let backgroundRefreshTaskID = "io.github.inazumimakoto.OurHours.refresh"
    static let backgroundProcessingTaskID = "io.github.inazumimakoto.OurHours.processing"
    private static var mediaTaskID: String { Bundle.main.bundleIdentifier! + ".mediaUpload.current" }
    private var continuedRequestPending = false
    @Published private(set) var appModel: AppModel?
    private var liveAppModel: AppModel?
    private var backgroundSchedulingTask: Task<Void, Never>?

    var backgroundTasksEnabled: Bool {
        liveAppModel?.snapshot.isPaired == true && liveAppModel?.isAutoRecordingEnabled == true
    }
    private var protectedDataObserver: (any NSObjectProtocol)?
    #if DEBUG
    private var activePreviewHandle: DebugPreviewHandle?
    @Published private(set) var activeDebugPreset: DebugPreviewPreset?
    @Published private(set) var modelSessionID = UUID()
    #endif

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureAppearance()
        #if DEBUG
        if let scene = ScreenshotScene.current {
            appModel = ScreenshotDemo.makeAppModel(for: scene)
            return true
        }
        #endif
        UNUserNotificationCenter.current().delegate = self
        let engine = OurHoursBLEEngine(enableStateRestoration: true)
        // A fresh install has no managers to restore. Allow its first prompt to follow the notice.
        if CBManager.authorization != .notDetermined {
            engine.start()
        }
        let model = AppModel(engine: engine)
        model.locationMonitor.startIfAuthorized()
        liveAppModel = model
        appModel = model
        ShareSceneDelegate.appModel = model
        protectedDataObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.liveAppModel?.handleProtectedDataAvailable()
                self?.scheduleBackgroundTasks()
            }
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.backgroundRefreshTaskID,
            using: nil
        ) { @Sendable [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Self.runBackgroundTask(refreshTask) { [weak self] in
                self?.scheduleBackgroundTasks()
                return await self?.liveAppModel?.handleBackgroundAppRefresh() ?? false
            }
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.backgroundProcessingTaskID,
            using: nil
        ) { @Sendable [weak self] task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Self.runBackgroundTask(processingTask) { [weak self] in
                self?.scheduleBackgroundTasks()
                return await self?.liveAppModel?.handleBackgroundProcessing() ?? false
            }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.mediaTaskID, using: nil) { @Sendable [weak self] task in
            guard let continued = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Self.runBackgroundTask(task, cleanup: { [weak self] in self?.continuedRequestPending = false }) { [weak self] in
                guard let self, let model = liveAppModel else { return false }
                defer {
                    model.continuedUploadTask = nil
                }
                model.continuedUploadTask = continued
                continued.progress.totalUnitCount = 1000
                let finished = await model.processContinuedMedia()
                if finished {
                    continued.progress.completedUnitCount = continued.progress.totalUnitCount
                }
                return finished
            }
        }
        model.requestContinuedUpload = { [weak self] in self?.submitMediaUpload() }
        model.resumeMediaImports()
        scheduleBackgroundTasks()
        application.registerForRemoteNotifications()
        return true
    }

    private func submitMediaUpload() {
        guard !continuedRequestPending, UIApplication.shared.applicationState == .active else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: Self.mediaTaskID, title: OHText("思い出の取り込みと送信", "匯入並傳送回憶"), subtitle: OHText("選択した項目を準備しています", "正在準備所選項目"))
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            continuedRequestPending = true
        } catch {
            scheduleBackgroundProcessing()
        }
    }

    func handleForegroundActivation() {
        liveAppModel?.handleForegroundActivation()
    }

    func handleForegroundDeactivation() {
        liveAppModel?.handleForegroundDeactivation()
    }

    private nonisolated static func runBackgroundTask(
        _ task: BGTask,
        cleanup: @escaping @MainActor @Sendable () -> Void = {},
        work: @escaping @MainActor @Sendable () async -> Bool
    ) {
        let coordinator = BackgroundTaskCoordinator(task: task)
        task.expirationHandler = { [weak coordinator] in coordinator?.expire() }
        let workTask = Task { @MainActor in
            defer { cleanup() }
            guard !Task.isCancelled else {
                coordinator.complete(success: false)
                return
            }
            let success = await work()
            coordinator.complete(success: success && !Task.isCancelled)
        }
        coordinator.attachWork(workTask)
    }

    func scheduleBackgroundTasks() {
        #if DEBUG
        if ScreenshotScene.current != nil { return }
        #endif
        backgroundSchedulingTask?.cancel()
        let needsUpload = liveAppModel?.hasPendingMediaUploads == true || liveAppModel?.hasPendingMediaImports == true
        guard backgroundTasksEnabled || needsUpload else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundRefreshTaskID)
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.backgroundProcessingTaskID)
            return
        }

        backgroundSchedulingTask = Task { [weak self] in
            let pending = await BGTaskScheduler.shared.pendingTaskRequests()
            guard let self, !Task.isCancelled else { return }
            // Repeated scene transitions should not postpone an existing request.
            if backgroundTasksEnabled && !pending.contains(where: { $0.identifier == Self.backgroundRefreshTaskID }) {
                scheduleBackgroundAppRefresh()
            }
            if !pending.contains(where: { $0.identifier == Self.backgroundProcessingTaskID }) {
                scheduleBackgroundProcessing()
            }
        }
    }

    private func scheduleBackgroundAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundRefreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func scheduleBackgroundProcessing() {
        let request = BGProcessingTaskRequest(identifier: Self.backgroundProcessingTaskID)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    #if DEBUG
    func selectDebugPreset(_ preset: DebugPreviewPreset?) {
        guard ScreenshotScene.current == nil else { return }
        activePreviewHandle?.cleanup()
        activePreviewHandle = nil
        if let preset {
            let handle = DebugPreviewFactory.makeHandle(for: preset)
            activePreviewHandle = handle
            activeDebugPreset = preset
            appModel = handle.model
        } else {
            activeDebugPreset = nil
            appModel = liveAppModel
        }
        modelSessionID = UUID()
    }
    #endif

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo),
              notification.subscriptionID == nil
                || notification.subscriptionID?.hasPrefix("ourhours.pairspace.") == true else {
            completionHandler(.noData)
            return
        }
        var finished = false
        var timeout: Task<Void, Never>?
        let finish: @MainActor (UIBackgroundFetchResult) -> Void = { result in
            guard !finished else { return }
            finished = true
            timeout?.cancel()
            completionHandler(result)
        }
        let workTask = Task { @MainActor in
            let result = await liveAppModel?.handleRemoteCloudKitPush() ?? .noData
            finish(result)
        }
        timeout = Task { @MainActor in
            do {
                try await Task.sleep(for: .seconds(25))
            } catch {
                return
            }
            workTask.cancel()
            finish(.failed)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let route = notification.request.content.userInfo["ourhoursRoute"] as? String
        if route == "missions" {
            return []
        }
        return [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let route = response.notification.request.content.userInfo["ourhoursRoute"] as? String
        if route == "missions" {
            await MainActor.run {
                self.liveAppModel?.pendingRouteToMissions = true
            }
        }
    }

    func application(_ application: UIApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        liveAppModel?.handleAcceptedExternalShare(metadata)
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication {
            configuration.delegateClass = ShareSceneDelegate.self
        }
        return configuration
    }

    private func configureAppearance() {
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithDefaultBackground()
        navAppearance.titleTextAttributes = [
            .font: FoamFont.uiBold(18),
            .foregroundColor: UIColor(FoamTheme.ink)
        ]
        navAppearance.largeTitleTextAttributes = [
            .font: FoamFont.uiBold(30),
            .foregroundColor: UIColor(FoamTheme.ink)
        ]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance

        let barAttributes: [NSAttributedString.Key: Any] = [
            .font: FoamFont.uiBold(16)
        ]
        UIBarButtonItem.appearance().setTitleTextAttributes(barAttributes, for: .normal)
        UIBarButtonItem.appearance().setTitleTextAttributes(barAttributes, for: .highlighted)
    }
}

@MainActor
private final class ShareSceneDelegate: NSObject, UIWindowSceneDelegate {
    static weak var appModel: AppModel?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let metadata = options.cloudKitShareMetadata {
            Self.appModel?.handleAcceptedExternalShare(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        Self.appModel?.handleAcceptedExternalShare(metadata)
    }
}
