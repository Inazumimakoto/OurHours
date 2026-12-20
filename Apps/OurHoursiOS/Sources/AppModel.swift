import Synchronization
import BackgroundTasks
@preconcurrency import Photos
import CloudKit
import CoreBluetooth
import CoreLocation
import ImageIO
import Network
import Observation
import OurHoursCore
import OurHoursWidgetShared
import SwiftUI
import UIKit
import UniformTypeIdentifiers
@preconcurrency import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
protocol LocationMonitoring {
    var authorizationStatus: CLAuthorizationStatus { get }
    var isEnabled: Bool { get }
    var needsSettingsGuidance: Bool { get }
    var statusDescription: String { get }
    var isReducedAccuracyWarning: Bool { get }
    var lastCaptureDate: Date? { get }
    func startIfAuthorized()
    func enableAndRequestAuthorization()
    func disable()
    func requestFreshFix(source: LocationSampleSource)
    func requestFreshFixAndWait(source: LocationSampleSource, timeoutSeconds: TimeInterval) async
}

extension LocationPresenceMonitor: LocationMonitoring {}

struct MediaTransferProgress: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case importing
        case uploading
        case downloading
    }

    let phase: Phase
    let completedCount: Int
    let totalCount: Int
    let currentItemFraction: Double
    let detailText: String

    var overallFraction: Double {
        guard totalCount > 0 else { return 0 }
        let raw = (Double(completedCount) + min(1.0, max(0.0, currentItemFraction))) / Double(totalCount)
        return min(1.0, max(0.0, raw))
    }
}

struct BubbleUnlockBanner: Identifiable, Equatable, Sendable {
    let id = UUID()
    let items: [BubbleUnlockItem]

    var primaryCategory: BubbleCustomizationCategory {
        items.first?.category ?? .expression
    }

    var title: String {
        if items.count == 1, let first = items.first {
            return OHText("「\(first.title)」をアンロック！", "已解鎖「\(first.title)」！")
        }
        return OHText("\(items.count)個のアイテムをアンロック！", "已解鎖 \(items.count) 個物品！")
    }

    var subtitle: String {
        let previewNames = items.prefix(3).map(\.title).joined(separator: "・")
        let suffix = items.count > 3 ? OHText(" ほか", "等") : ""
        let requirementText = items.first?.requirement.requirementLabel ?? ""
        if requirementText.isEmpty {
            return "\(previewNames)\(suffix)"
        }
        return OHText("\(requirementText)達成 · \(previewNames)\(suffix)", "達成\(requirementText) · \(previewNames)\(suffix)")
    }
}

struct MissionAchievementBanner: Identifiable, Equatable, Sendable {
    let id = UUID()
    let missions: [PairMissionDefinition]
    let rewardNames: [String]
    let primaryBubbleCategory: BubbleCustomizationCategory?
    let primaryHomeDecorCategory: HomeDecorSlotCategory?

    init(
        missions: [PairMissionDefinition],
        rewardNames: [String] = [],
        primaryBubbleCategory: BubbleCustomizationCategory? = nil,
        primaryHomeDecorCategory: HomeDecorSlotCategory? = nil
    ) {
        self.missions = missions
        self.rewardNames = rewardNames
        self.primaryBubbleCategory = primaryBubbleCategory
        self.primaryHomeDecorCategory = primaryHomeDecorCategory
    }

    var title: String {
        if missions.count == 1, let first = missions.first {
            return OHText("ミッション達成！「\(first.title)」", "任務完成！「\(first.title)」")
        }
        return OHText("\(missions.count)個のミッションを達成！", "完成了 \(missions.count) 個任務！")
    }

    var subtitle: String {
        if !rewardNames.isEmpty {
            let previewRewards = rewardNames.prefix(3).joined(separator: "・")
            let suffix = rewardNames.count > 3 ? OHText(" ほか", "等") : ""
            return OHText("報酬解放: \(previewRewards)\(suffix)", "已解鎖獎勵：\(previewRewards)\(suffix)")
        }
        if missions.count == 1, let first = missions.first {
            return first.subtitle
        }
        let previewNames = missions.prefix(3).map(\.title).joined(separator: "・")
        let suffix = missions.count > 3 ? OHText(" ほか", "等") : ""
        return "\(previewNames)\(suffix)"
    }
}

@MainActor @Observable
final class AppModel {
    enum DefaultsKey {
        static let onboarding = "ourhours.hasCompletedOnboarding"
        static let color = "ourhours.localBubbleColor"
        static let expression = "ourhours.localBubbleExpression"
        static let expressionRotation = "ourhours.localBubbleExpressionRotation"
        static let decorations = "ourhours.localBubbleDecorations"
        static let discoveredSecretPop = "ourhours.discoveredSecretPop"
        static let achievedBubbleEvents = "ourhours.achievedBubbleEvents"
        static let seenUnlockedItems = "ourhours.seenBubbleUnlockIDs"
        static let unseenUnlockedItems = "ourhours.unseenBubbleUnlockIDs"
        static let seenCompletedMissions = "ourhours.seenCompletedMissionIDs"
        static let homeDecorLoadout = "ourhours.homeDecorLoadout"
        static let seenUnlockedHomeDecorIDs = "ourhours.seenUnlockedHomeDecorIDs"
        static let unseenUnlockedHomeDecorIDs = "ourhours.unseenUnlockedHomeDecorIDs"
        static let reviewPromptState = "ourhours.reviewPromptState"
        static let birthday = "ourhours.localBirthday"
        static let nickname = "ourhours.partnerNickname"
        static let anniversaryMarkStyle = "ourhours.anniversaryMarkStyle"
        static let myBirthdayMarkStyle = "ourhours.myBirthdayMarkStyle"
        static let partnerBirthdayMarkStyle = "ourhours.partnerBirthdayMarkStyle"
        static let avatarAssetID = "ourhours.localAvatarAssetID"
    }

    private let userDefaults: UserDefaults
    private(set) var hasCompletedOnboarding: Bool
    private(set) var localBubbleColor: BubbleColorTheme {
        didSet { scheduleWidgetSnapshot() }
    }
    private(set) var localBubbleExpression: BubbleExpression {
        didSet { scheduleWidgetSnapshot() }
    }
    private(set) var localBubbleExpressionRotation: [BubbleExpression] {
        didSet { scheduleWidgetSnapshot() }
    }
    private(set) var localBubbleDecorations: BubbleDecorationLoadout {
        didSet { scheduleWidgetSnapshot() }
    }
    private(set) var hasDiscoveredSecretPop: Bool
    private(set) var achievedBubbleEvents: Set<BubbleEventKind>
    private(set) var seenUnlockedItemIDs: Set<String>
    private(set) var unseenUnlockedItemIDs: Set<String>
    private(set) var activeUnlockBanner: BubbleUnlockBanner?
    private(set) var seenCompletedMissionIDs: Set<String>
    private(set) var homeDecorLoadout: HomeDecorLoadout
    private(set) var seenUnlockedHomeDecorIDs: Set<String>
    private(set) var unseenUnlockedHomeDecorIDs: Set<String>
    private(set) var activeMissionBanner: MissionAchievementBanner?
    private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    var pendingRouteToMissions = false
    private var reviewPromptState: ReviewPromptState
    private(set) var reviewPromptRequestToken = 0
    @ObservationIgnored private var reviewPromptTask: Task<Void, Never>?

    var hasAnyUnseenCustomizationUnlocks: Bool {
        !unseenUnlockedItemIDs.isEmpty || !unseenUnlockedHomeDecorIDs.isEmpty
    }
    private(set) var localBirthday: CalendarDateValue?
    private(set) var localAvatarAssetID: UUID?
    private(set) var partnerNickname: String {
        didSet { scheduleWidgetSnapshot() }
    }
    private(set) var anniversaryMarkStyle: AnniversaryMarkStyle
    private(set) var myBirthdayMarkStyle: BirthdayMarkStyle
    private(set) var partnerBirthdayMarkStyle: BirthdayMarkStyle
    private(set) var bluetoothAuthorization = CBManager.authorization
    private(set) var confirmedPeerPairID: UUID?

    private let engine: OurHoursBLEEngine
    private(set) var snapshot: EngineSnapshot {
        didSet {
            if snapshot.pairConfiguration?.pairID != oldValue.pairConfiguration?.pairID {
                refreshCycleForecasts()
                invalidateMapPins()
                mediaAttachmentsByID = nil
            }
            if snapshot.isPaired != oldValue.isPaired
                || snapshot.pairConfiguration != oldValue.pairConfiguration
                || snapshot.sessions != oldValue.sessions {
                scheduleWidgetSnapshot()
            }
        }
    }
    @ObservationIgnored private var subscription: Task<Void, Never>?
    @ObservationIgnored private var accountChangeTask: Task<Void, Never>?
    @ObservationIgnored private var pendingExternalShareMetadata: CKShare.Metadata?
    @ObservationIgnored private var scheduledSyncTask: Task<Void, Never>?
    @ObservationIgnored private var scheduledHistorySyncTask: Task<Void, Never>?
    @ObservationIgnored private var scheduledAssetSyncTask: Task<Void, Never>?
    @ObservationIgnored private var secretPopUnlockTask: Task<Void, Never>?
    @ObservationIgnored private var pairSpaceSetupTask: Task<PairSpaceContext?, Never>?
    @ObservationIgnored private var pairSpaceResetTask: Task<Void, Never>?
    @ObservationIgnored private var historySyncTask: Task<HistorySyncOutcome?, Never>?
    @ObservationIgnored private var locationSyncTask: Task<LocationSyncOutcome?, Never>?
    @ObservationIgnored private var locationSyncTaskMode: LocationSyncMode?
    @ObservationIgnored private var locationSyncTaskPeerDays: Set<String> = []
    @ObservationIgnored private var remoteCloudKitPushTask: Task<UIBackgroundFetchResult, Never>?
    @ObservationIgnored private var assetSyncWaiters: [UUID: Bool] = [:] // true while a background caller is waiting
    @ObservationIgnored private var assetSyncTask: Task<Void, Never>?
    @ObservationIgnored private var pendingAssetSyncRequested = false
    @ObservationIgnored private var foregroundSyncTask: Task<Void, Never>?
    @ObservationIgnored private var networkMonitor: NWPathMonitor?
    @ObservationIgnored private var lastNetworkSatisfied: Bool?
    @ObservationIgnored private var lastMissingAssetRequestAt: [String: Date] = [:]
    @ObservationIgnored private var pairGeneration = 0
    @ObservationIgnored private var historyInputRevision = 0
    @ObservationIgnored private var locationInputRevision = 0
    @ObservationIgnored private var locationSyncStateGeneration = 0
    @ObservationIgnored private var hasHandledForegroundOrLocationWake = false

    let pairSpace = CloudKitPairSpace()
    private(set) var pairSpaceStatus: PairSpaceStatus = .idle
    private(set) var activePairSpaceContext: PairSpaceContext?
    private(set) var lastHistorySyncBackend: SyncStorageBackend?

    private(set) var cycle = CyclePreferences()
    private(set) var ownCycleForecast: CycleForecastSnapshot?
    private(set) var partnerCycleForecast: CycleForecastSnapshot?
    @ObservationIgnored private var cachedOwnCycle: CycleProfileData?
    @ObservationIgnored private var cachedPartnerCycle: CycleProfileData?
    private var cycleToday: CalendarDateValue?
    private(set) var hasPendingCycleShareWithdrawal = false
    var hasSharedPartnerCycle: Bool { partnerCycleForecast != nil }
    var visiblePartnerCycleForecast: CycleForecastSnapshot? { cycle.showPartnerCycle ? partnerCycleForecast : nil }
    private var cycleStoreAvailable = true

    private let journalStore: JournalStore
    private(set) var journal = JournalSnapshot() {
        didSet {
            if journal.roleCycles != oldValue.roleCycles { refreshCycleForecasts() }
            let photosChanged = journal.dayPhotos != oldValue.dayPhotos
            if photosChanged {
                mediaAttachmentsByID = nil
            }
            if photosChanged || journal.dayPlaceTags != oldValue.dayPlaceTags {
                invalidateMapPins()
            }
            scheduleWidgetSnapshot()
        }
    }
    var journalError: String?

    private var memoryMapPinRevision = 0
    @ObservationIgnored private var cachedMemoryMapPins: [MemoryMapPin]?
    @ObservationIgnored private var cachedMapConquest: (regions: [String: ResolvedPinRegion], summary: MapConquestSummary)?
    @ObservationIgnored private var mediaAttachmentsByID: [UUID: DayPhotoAttachment]?

    let photoLibraryStore: MediaImportQueueStore
    @ObservationIgnored private var importTask: Task<Void, Never>?
    private(set) var deferredImportCount = 0
    private(set) var unreadableImportCount = 0
    @ObservationIgnored private var geocodingTask: Task<Void, Never>?
    @ObservationIgnored private var transfer = MediaTransferLedger()
    @ObservationIgnored private var progressDismissal: Task<Void, Never>?
    @ObservationIgnored private var reconciledBackupGeneration: UUID?
    @ObservationIgnored private var trimTask: Task<Void, Never>?
    @ObservationIgnored private var uploadWake: UploadWake?
    @ObservationIgnored private var processingMedia = false
    @ObservationIgnored var continuedUploadTask: BGContinuedProcessingTask?
    @ObservationIgnored var requestContinuedUpload: (() -> Void)?
    var libraryRevision = 0
    var exportingMedia = false
    @ObservationIgnored private var mediaLimitHandlers: [UUID: (PlusPaywallTrigger) -> Void] = [:]
    private let assetStore: PairAssetStore
    @ObservationIgnored private let imageCache = NSCache<NSString, UIImage>()
    @ObservationIgnored private let dayThumbnailCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()
    @ObservationIgnored private var dayThumbnailTasks: [String: Task<CGImage?, Never>] = [:]
    private(set) var assetRevision = 0
    @ObservationIgnored private var imageVersions: [UUID: Int] = [:]
    @ObservationIgnored private var lastAssetUpdate = Date.distantPast
    @ObservationIgnored private var pendingAssetUpdate: Task<Void, Never>?
    @ObservationIgnored private var fullDownloads: [String: AssetDownloadSlot] = [:]
    @ObservationIgnored private var activeCheckpoint: UploadCheckpoint?
    @ObservationIgnored private var activePendingDeletes: PendingRemoteDeletes?
    @ObservationIgnored private var lastTransientDownloadRetryAt = Date.distantPast

    private func uploadCheckpoint(_ context: PairSpaceContext) -> UploadCheckpoint {
        let key = "ourhours.uploadedAssets.\(context.zoneID.zoneName)"
        if let activeCheckpoint, activeCheckpoint.key == key { return activeCheckpoint }
        let checkpoint = UploadCheckpoint(defaults: userDefaults, key: key)
        activeCheckpoint = checkpoint
        return checkpoint
    }

    private func pendingRemoteDeletes(for config: PairConfiguration) -> PendingRemoteDeletes {
        let key = "ourhours.pendingRemoteDeletes.\(PairSpaceCrypto.zoneName(for: config))"
        if let activePendingDeletes, activePendingDeletes.key == key { return activePendingDeletes }
        let store = PendingRemoteDeletes(defaults: userDefaults, key: key)
        activePendingDeletes = store
        return store
    }

    func invalidateImage(_ id: UUID) {
        imageVersions[id, default: 0] += 1
        imageCache.removeObject(forKey: "dayPhoto:\(id.uuidString)" as NSString)
        imageCache.removeObject(forKey: "thumb:\(id.uuidString)" as NSString)
        for key in dayThumbnailTasks.keys.filter({ $0.hasPrefix(id.uuidString) }) {
            dayThumbnailTasks.removeValue(forKey: key)?.cancel()
        }
    }

    private func publishAssetChange(immediate: Bool = false) {
        if immediate || Date.now.timeIntervalSince(lastAssetUpdate) >= 0.12 {
            pendingAssetUpdate?.cancel()
            pendingAssetUpdate = nil
            lastAssetUpdate = .now
            assetRevision += 1
        } else if pendingAssetUpdate == nil {
            pendingAssetUpdate = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
                self?.publishAssetChange(immediate: true)
            }
        }
    }

    private(set) var mediaImportProgress: MediaTransferProgress?
    private(set) var assetUploadProgress: MediaTransferProgress?
    private(set) var assetDownloadProgress: MediaTransferProgress?
    private(set) var uploadingMediaIDs: Set<UUID> = []

    var activeMediaProgress: MediaTransferProgress? {
        assetUploadProgress ?? assetDownloadProgress
    }

    func isMediaUploading(id: UUID) -> Bool {
        uploadingMediaIDs.contains(id)
    }

    func setMediaImportProgress(_ progress: MediaTransferProgress?) {
        mediaImportProgress = progress
        updateContinuedProgress()
    }

    let plusManager: StoreKitEntitlementManager
    var activePaywallTrigger: PlusPaywallTrigger?
    @ObservationIgnored private var widgetPublishingEnabled = false
    @ObservationIgnored private var widgetPublishTask: Task<Void, Never>?
    @ObservationIgnored private var lastPublishedWidgetFingerprint: WidgetSharedSnapshot?
    @ObservationIgnored private var cachedWidgetMascotAppearanceKey: String?
    @ObservationIgnored private var cachedWidgetPairMascotPNG: Data?

    private let peerSyncStore: PartnerSyncStore
    private let historySync: CloudKitHistorySync
    private(set) var peerSessions: [SyncedPeerSession] = [] {
        didSet {
            if peerSessions != oldValue { scheduleWidgetSnapshot() }
        }
    }
    private(set) var historySyncState: HistorySyncState = .idle

    private let locationStore: LocationTimelineStore
    private let locationSync: CloudKitLocationSync
    #if DEBUG
    private let isSandboxDemo: Bool
    var debugSimulatedActiveSessionStart: Date?
    var debugUnlockAllBubbleItems = false
    var debugBonusHours: Double = 0
    var debugBonusDays: Int = 0
    var debugSimulatedEvents: Set<BubbleEventKind> = []
    #endif
    let locationMonitor: any LocationMonitoring
    let mapRegionResolver: MapRegionResolver
    private(set) var locationMatchedSessions: [LocationMatchedSession] = [] {
        didSet {
            if locationMatchedSessions != oldValue { scheduleWidgetSnapshot() }
        }
    }
    private(set) var locationSyncState: LocationSyncState = .idle
    private static let pushLocationSyncCooldownSeconds: TimeInterval = 5 * 60
    private static let bleEndedLocationSyncCooldownSeconds: TimeInterval = 10 * 60
    private static let foregroundFullLocationSyncIntervalSeconds: TimeInterval = 60 * 60
    private static let foregroundSyncPollIntervalSeconds: TimeInterval = 25
    private static let missingAssetRetryCooldownSeconds: TimeInterval = 15
    @ObservationIgnored private var lastPushLocationSyncAt = Date.distantPast
    @ObservationIgnored private var pendingPushLocationSync = false
    @ObservationIgnored private var pendingPushPeerDays: Set<String> = []
    @ObservationIgnored private var pendingPushLocationScopeKey: String?
    @ObservationIgnored private var pendingPushLocationRevision = 0
    @ObservationIgnored private var lastBLEEndedLocationSyncAt = Date.distantPast
    @ObservationIgnored private var lastFullLocationSyncAt = Date.distantPast
    @ObservationIgnored private var pendingLocationSyncBgTaskID = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var pendingHistorySyncBgTaskID = UIBackgroundTaskIdentifier.invalid

    init(
        engine: OurHoursBLEEngine,
        journalStore: JournalStore = JournalStore(),
        peerSyncStore: PartnerSyncStore = PartnerSyncStore(),
        historySync: CloudKitHistorySync = CloudKitHistorySync(),
        locationStore: LocationTimelineStore = LocationTimelineStore(),
        locationSync: CloudKitLocationSync = CloudKitLocationSync(),
        locationMonitor: (any LocationMonitoring)? = nil,
        userDefaults: UserDefaults = .standard,
        assetStore: PairAssetStore = PairAssetStore()
    ) {
        #if DEBUG
        isSandboxDemo = locationMonitor is ScreenshotLocationMonitor
        #endif
        self.userDefaults = userDefaults
        self.plusManager = StoreKitEntitlementManager(userDefaults: userDefaults)
        let initialSnapshot = engine.currentSnapshot()
        snapshot = initialSnapshot
        if userDefaults.object(forKey: DefaultsKey.onboarding) != nil {
            hasCompletedOnboarding = userDefaults.bool(forKey: DefaultsKey.onboarding)
        } else {
            let completed = initialSnapshot.isPaired && CBManager.authorization != .notDetermined
            hasCompletedOnboarding = completed
            userDefaults.set(completed, forKey: DefaultsKey.onboarding)
        }
        localBubbleColor = userDefaults.string(forKey: DefaultsKey.color).flatMap(BubbleColorTheme.init(rawValue:)) ?? .skyBlue
        localBubbleExpression = userDefaults.string(forKey: DefaultsKey.expression)
            .flatMap(BubbleExpression.init(rawValue:)) ?? .classic
        localBubbleExpressionRotation = (userDefaults.stringArray(forKey: DefaultsKey.expressionRotation) ?? [])
            .compactMap(BubbleExpression.init(rawValue:))
        localBubbleDecorations = userDefaults.data(forKey: DefaultsKey.decorations).flatMap {
            try? JSONDecoder().decode(BubbleDecorationLoadout.self, from: $0)
        } ?? .none
        userDefaults.removeObject(forKey: "ourhours.partnerBubbleDisplayOverride")
        hasDiscoveredSecretPop = userDefaults.bool(forKey: DefaultsKey.discoveredSecretPop)
        achievedBubbleEvents = Set(
            (userDefaults.stringArray(forKey: DefaultsKey.achievedBubbleEvents) ?? [])
                .compactMap(BubbleEventKind.init(rawValue:))
        )
        var initialSeenIDs = Set(userDefaults.stringArray(forKey: DefaultsKey.seenUnlockedItems) ?? [])
        initialSeenIDs.formUnion(BubbleUnlockCatalog.starterItemIDs)
        seenUnlockedItemIDs = initialSeenIDs
        unseenUnlockedItemIDs = Set(userDefaults.stringArray(forKey: DefaultsKey.unseenUnlockedItems) ?? [])
        seenCompletedMissionIDs = Set(userDefaults.stringArray(forKey: DefaultsKey.seenCompletedMissions) ?? [])
        homeDecorLoadout = userDefaults.data(forKey: DefaultsKey.homeDecorLoadout).flatMap {
            try? JSONDecoder().decode(HomeDecorLoadout.self, from: $0)
        } ?? .none
        var initialSeenDecorIDs = Set(userDefaults.stringArray(forKey: DefaultsKey.seenUnlockedHomeDecorIDs) ?? [])
        initialSeenDecorIDs.formUnion(HomeDecorCatalog.starterItemIDs)
        seenUnlockedHomeDecorIDs = initialSeenDecorIDs
        unseenUnlockedHomeDecorIDs = Set(userDefaults.stringArray(forKey: DefaultsKey.unseenUnlockedHomeDecorIDs) ?? [])
        reviewPromptState = userDefaults.data(forKey: DefaultsKey.reviewPromptState).flatMap {
            try? JSONDecoder().decode(ReviewPromptState.self, from: $0)
        } ?? ReviewPromptState()
        localBirthday = userDefaults.data(forKey: DefaultsKey.birthday).flatMap {
            try? JSONDecoder().decode(CalendarDateValue.self, from: $0)
        }
        localAvatarAssetID = userDefaults.string(forKey: DefaultsKey.avatarAssetID).flatMap(UUID.init(uuidString:))
        partnerNickname = userDefaults.string(forKey: DefaultsKey.nickname) ?? ""
        anniversaryMarkStyle = userDefaults.string(forKey: DefaultsKey.anniversaryMarkStyle)
            .flatMap(AnniversaryMarkStyle.init(rawValue:)) ?? .heart
        myBirthdayMarkStyle = userDefaults.string(forKey: DefaultsKey.myBirthdayMarkStyle)
            .flatMap(BirthdayMarkStyle.init(rawValue:)) ?? .cake
        partnerBirthdayMarkStyle = userDefaults.string(forKey: DefaultsKey.partnerBirthdayMarkStyle)
            .flatMap(BirthdayMarkStyle.init(rawValue:)) ?? .cake
        self.engine = engine
        self.journalStore = journalStore
        self.photoLibraryStore = MediaImportQueueStore(directory: journalStore.directory)
        self.assetStore = assetStore
        if !initialSnapshot.isPaired { assetStore.resetSync() }
        self.imageCache.countLimit = 80
        self.imageCache.totalCostLimit = 60 * 1024 * 1024
        self.peerSyncStore = peerSyncStore
        self.historySync = historySync
        self.locationStore = locationStore
        self.locationSync = locationSync
        self.mapRegionResolver = MapRegionResolver(directory: locationStore.directory)

        var sink: (@MainActor (LocationVisitRecord, Bool) -> Void)?
        var pointSink: (@MainActor (LocationPointSample) -> Void)?
        var wakeSink: (@MainActor (String) -> Void)?
        var shouldSkipWake: (@MainActor () -> Bool)?

        self.locationMonitor = locationMonitor ?? LocationPresenceMonitor(
            defaults: userDefaults,
            onVisit: { visit, arrivalUnknown in sink?(visit, arrivalUnknown) },
            onPoint: { point in pointSink?(point) },
            onWake: { source in wakeSink?(source) },
            shouldSkipBackgroundWake: { shouldSkipWake?() ?? false }
        )

        do {
            if let pair = initialSnapshot.pairConfiguration {
                journal = try journalStore.prepareForPairTransition(from: nil, to: pair.pairID)
                try photoLibraryStore.adoptLocalMedia(into: pair.pairID.uuidString)
                if journal.profile(for: pair.localRole) == nil {
                    journal = try journalStore.setRoleProfile(
                        role: pair.localRole,
                        bubbleColor: localBubbleColor,
                        birthday: localBirthday,
                        avatarAssetID: localAvatarAssetID,
                        expression: localBubbleExpression,
                        expressionRotationPool: localBubbleExpressionRotation,
                        decorations: localBubbleDecorations,
                        plusEntitlement: nil
                    )
                } else if localAvatarAssetID == nil,
                          let existingAvatar = journal.profile(for: pair.localRole)?.avatarAssetID {
                    localAvatarAssetID = existingAvatar
                    userDefaults.set(existingAvatar.uuidString, forKey: DefaultsKey.avatarAssetID)
                }
            } else {
                journal = try journalStore.load()
                if !journal.roleCycles.isEmpty {
                    journal = try journalStore.prepareForPairTransition(from: nil, to: nil)
                }
            }
        } catch { journalError = error.localizedDescription }

        do {
            cycle = try CyclePreferences.load(in: journalStore.directory)
        } catch {
            cycleStoreAvailable = false
            journalError = error.localizedDescription
        }
        if let pair = snapshot.pairConfiguration {
            hasPendingCycleShareWithdrawal = userDefaults.bool(forKey: withdrawalKey(pair))
            _ = reconcileCycleSharing()
            if hasPendingCycleShareWithdrawal { scheduleHistorySync(delay: .milliseconds(300)) }
        }
        refreshCycleForecasts()

        if let pairID = snapshot.pairConfiguration?.pairID,
           let cachedPeer = try? peerSyncStore.load(),
           cachedPeer.pairID == pairID {
            peerSessions = cachedPeer.sessions
        }

        if let initialLocation = try? locationStore.load() {
            locationMatchedSessions = initialLocation.matchedSessions
        }

        sink = { [weak self] visit, arrivalUnknown in
            self?.handleCapturedVisit(visit, arrivalUnknown: arrivalUnknown)
        }
        pointSink = { [weak self] point in
            self?.handleCapturedPoint(point)
        }
        wakeSink = { [weak self] source in
            guard let self else { return }
            let isFirstBackgroundWake = !hasHandledForegroundOrLocationWake
                && UIApplication.shared.applicationState == .background
            hasHandledForegroundOrLocationWake = true
            if isFirstBackgroundWake {
                handleBackgroundLocationLaunch()
            } else {
                engine.handleBackgroundWake(source: source)
            }
        }
        shouldSkipWake = { [weak self] in
            (self?.snapshot.activeLinkCount ?? 0) > 0
        }

        #if DEBUG
        if isSandboxDemo {
            seedBaselineCompletedMissionsIfNeeded()
            evaluateBubbleUnlocks(allowNotification: false)
            evaluateMissionUnlocks(allowNotification: false)
            unseenUnlockedItemIDs.removeAll()
            unseenUnlockedHomeDecorIDs.removeAll()
            pairSpaceStatus = .connected(scope: .privateDB, shareURL: initialSnapshot.pairConfiguration?.cloudShareURL, sameAppleID: false)
            historySyncState = .synced(.now, peerSessions: 0)
            return
        }
        #endif
        if let pair = initialSnapshot.pairConfiguration {
            restorePendingPushLocation(for: pair)
        }
        seedBaselineCompletedMissionsIfNeeded()
        evaluateBubbleUnlocks(allowNotification: false)
        evaluateMissionUnlocks(allowNotification: false)
        refreshNotificationAuthorizationStatus()
        let snapshots = engine.snapshotStream()
        subscription = Task { [weak self] in
            for await publishedSnapshot in snapshots {
                guard let self else { break }
                let value = publishedSnapshot.pairConfiguration == self.snapshot.pairConfiguration
                    ? publishedSnapshot : engine.currentSnapshot()
                let previousNonActive = self.snapshot.sessions.filter { $0.status != .active }
                let nextNonActive = value.sessions.filter { $0.status != .active }
                self.snapshot = value
                self.refreshPermissionStates()
                guard nextNonActive != previousNonActive else { continue }
                let newlyCompletedOrEnded = nextNonActive.filter { !previousNonActive.contains($0) }
                let launchCleanupOnly = !newlyCompletedOrEnded.isEmpty
                    && newlyCompletedOrEnded.allSatisfy { $0.endReason == .terminatedWhileActive }
                self.evaluateBubbleUnlocks(allowNotification: true)
                self.requestAppReviewIfAppropriate()
                guard !launchCleanupOnly || UIApplication.shared.applicationState == .active else { continue }
                self.historyInputRevision += 1
                if value.isPaired { self.scheduleHistorySync(delay: .seconds(1.5)) }
                self.handleBLETransitionForLocationSyncIfNeeded()
            }
        }
        accountChangeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged) {
                guard let self else { break }
                self.invalidatePairSpaceForAccountOrZoneChange()
            }
        }
        plusManager.onEntitlementsUpdated = { [weak self] in
            self?.syncLocalPlusEntitlementIfNeeded()
            self?.scheduleWidgetSnapshot()
        }
        plusManager.start()
        startNetworkMonitor()
        widgetPublishingEnabled = true
        lastPublishedWidgetFingerprint = WidgetSnapshotStore.load()
        #if DEBUG
        observeWidgetDebugOverride()
        #endif
        publishWidgetSnapshot()
    }

    deinit {
        subscription?.cancel()
        accountChangeTask?.cancel()
        scheduledSyncTask?.cancel()
        scheduledHistorySyncTask?.cancel()
        remoteCloudKitPushTask?.cancel()
        scheduledAssetSyncTask?.cancel()
        foregroundSyncTask?.cancel()
        networkMonitor?.cancel()
        secretPopUnlockTask?.cancel()
        reviewPromptTask?.cancel()
        assetSyncTask?.cancel()
        widgetPublishTask?.cancel()
    }

    private func handleBLETransitionForLocationSyncIfNeeded() {
        guard locationMonitor.isEnabled, isAutoRecordingEnabled,
              let config = snapshot.pairConfiguration else { return }
        let generation = pairGeneration
        let stateGeneration = locationSyncStateGeneration
        guard Date.now.timeIntervalSince(lastBLEEndedLocationSyncAt) >= Self.bleEndedLocationSyncCooldownSeconds else { return }
        Task { [weak self] in
            guard let self,
                  await locationSync.hasPendingLocalUploads(
                      config: config, store: locationStore, context: activePairSpaceContext
                  ),
                  isPairActive(config, generation: generation), stateGeneration == locationSyncStateGeneration,
                  isAutoRecordingEnabled, locationMonitor.isEnabled,
                  Date.now.timeIntervalSince(lastBLEEndedLocationSyncAt) >= Self.bleEndedLocationSyncCooldownSeconds else { return }
            lastBLEEndedLocationSyncAt = .now
            scheduleLocationSync(delay: .seconds(2), mode: .incremental)
        }
    }

    private var partnerProfile: SyncedRoleProfile? {
        guard let role = snapshot.pairConfiguration?.localRole else { return nil }
        return journal.profile(for: role.opposite)
    }

    var partnerBubbleColor: BubbleColorTheme? { partnerProfile?.bubbleColor }
    var partnerBubbleExpression: BubbleExpression { partnerProfile?.expression ?? .classic }
    var partnerBubbleExpressionRotation: [BubbleExpression] { partnerProfile?.expressionRotationPool ?? [] }
    var partnerBubbleDecorations: BubbleDecorationLoadout { partnerProfile?.decorations ?? .none }
    var partnerBirthday: CalendarDateValue? { partnerProfile?.birthday }
    var partnerAvatarAssetID: UUID? { partnerProfile?.avatarAssetID }
    var localAvatarImage: UIImage? { localAvatarAssetID.flatMap { cachedOrLoadedImage(kind: .avatar, id: $0) } }
    var partnerAvatarImage: UIImage? { partnerAvatarAssetID.flatMap { cachedOrLoadedImage(kind: .avatar, id: $0) } }
    var anniversaryDate: CalendarDateValue? { journal.anniversary?.date }

    var resolvedPlusStatus: ResolvedPlusStatus {
        #if DEBUG
        let override = plusManager.debugOverride
        #else
        let override = PlusDebugOverride.automatic
        #endif
        let previousShareableOwn = plusManager.lastVerifiedActiveSubscriptionGrant
            ?? snapshot.pairConfiguration.flatMap { journal.profile(for: $0.localRole)?.plusEntitlement }
        return PlusEntitlementEvaluator.evaluate(
            localPurchases: plusManager.localPurchases,
            partnerEntitlement: partnerProfile?.plusEntitlement,
            previousShareableOwnEntitlement: previousShareableOwn,
            hasRecentRevocation: plusManager.hasRecentRevocation,
            debugOverride: override
        )
    }

    var isPlusActive: Bool {
        resolvedPlusStatus.isPlus
    }

    func handleDeepLink(_ url: URL) {
        if WidgetDeepLink.destination(for: url) == .plusWidget, !isPlusActive {
            activePaywallTrigger = .widget
        }
    }

    private func scheduleWidgetSnapshot(forceReload: Bool = false) {
        if forceReload {
            widgetPublishTask?.cancel()
            widgetPublishTask = nil
            publishWidgetSnapshot(forceReload: true)
            return
        }
        guard widgetPublishingEnabled, widgetPublishTask == nil else { return }
        // Publish after synchronous updates finish so pair transitions are visible as a single state.
        widgetPublishTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            widgetPublishTask = nil
            publishWidgetSnapshot()
        }
    }

    #if DEBUG
    private func observeWidgetDebugOverride() {
        withObservationTracking {
            _ = plusManager.debugOverride
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeWidgetDebugOverride()
                self?.scheduleWidgetSnapshot(forceReload: true)
            }
        }
    }
    #endif

    func publishWidgetSnapshot(forceReload: Bool = false) {
        guard widgetPublishingEnabled else { return }
        let now = Date.now
        let nextPlan = upcomingPlanEvents(asOf: now).first.map {
            WidgetUpcomingPlan(
                id: $0.id, title: $0.title, startDayKey: $0.startDayKey,
                endDayKey: $0.endDayKey, symbolName: $0.icon.symbolName
            )
        }
        let sessionStart = activeSessionStartDate
        let isTogetherNow = sessionStart != nil
        let currentCalendar = Calendar.current
        let monthComponents = currentCalendar.dateComponents([.year, .month], from: now)
        let summaries = daySummaries(forMonth: now)
        let monthlyCalendarDays: [WidgetCalendarDay] = summaries.values.compactMap { summary in
            let intensity = summary.bubbleIntensity
            guard intensity != .none else { return nil }
            let dayNum = currentCalendar.component(.day, from: summary.date)
            return WidgetCalendarDay(
                day: dayNum,
                intensityRaw: intensity.rawValue,
                continuesFromPreviousDay: summary.continuesFromPreviousDay,
                continuesToNextDay: summary.continuesToNextDay
            )
        }
        .sorted { $0.day < $1.day }

        let mascotPair = resolvedWidgetPairMascotImage(isTogether: isTogetherNow)
        let shouldEmbedPNGFallback = !WidgetSnapshotStore.isAppGroupContainerAvailable
        let widgetSnapshot = WidgetSharedSnapshot(
            generatedAt: now,
            isPaired: snapshot.isPaired,
            isPlusActive: isPlusActive,
            partnerName: partnerNickname,
            isTogetherNow: isTogetherNow,
            activeSessionStartDate: sessionStart,
            daysTogether: daysTogetherCount(asOf: now),
            monthlySeconds: monthlyRecordedSeconds(forMonth: now),
            monthlyMetDays: metDayCount(forMonth: now),
            lifetimeSeconds: lifetimeRecordedSeconds(),
            localBubbleColorRaw: localBubbleColor.rawValue,
            partnerBubbleColorRaw: partnerBubbleColor?.rawValue,
            nextPlan: nextPlan,
            calendarYear: monthComponents.year ?? 2026,
            calendarMonth: monthComponents.month ?? 1,
            monthlyCalendarDays: monthlyCalendarDays,
            mascotAppearanceKey: mascotPair.key,
            localMascotPNG: nil,
            partnerMascotPNG: nil,
            pairMascotPNG: shouldEmbedPNGFallback ? mascotPair.png : nil
        )
        if !forceReload, let previous = lastPublishedWidgetFingerprint,
           widgetSnapshot.hasSameWidgetContent(as: previous),
           WidgetSnapshotStore.load() != nil,
           (!WidgetSnapshotStore.isAppGroupContainerAvailable || WidgetSnapshotStore.loadPairMascotImage() != nil) {
            return
        }
        WidgetSnapshotStore.savePairMascotImage(mascotPair.png)
        WidgetSnapshotStore.saveMascotImages(local: nil, partner: nil)
        WidgetSnapshotStore.save(widgetSnapshot)
        lastPublishedWidgetFingerprint = widgetSnapshot
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: "OurHoursStatusWidget")
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private func resolvedWidgetPairMascotImage(isTogether: Bool) -> (key: String, png: Data?) {
        let localExpr = resolvedSnapshotExpression(
            base: localBubbleExpression,
            rotation: localBubbleExpressionRotation
        )
        let partnerColor = partnerBubbleColor
        let partnerExpr = resolvedSnapshotExpression(
            base: partnerBubbleExpression,
            rotation: partnerBubbleExpressionRotation
        )
        let partnerDecor = partnerBubbleDecorations
        let key = [
            "v2",
            localBubbleColor.rawValue,
            localExpr.rawValue,
            localBubbleDecorations.sortKey,
            snapshot.isPaired ? "paired" : "unpaired",
            partnerColor?.rawValue ?? "nil",
            partnerExpr.rawValue,
            partnerDecor.sortKey,
            isTogether ? "together" : "apart"
        ].joined(separator: "#")

        if cachedWidgetMascotAppearanceKey == key,
           cachedWidgetPairMascotPNG != nil {
            return (key, cachedWidgetPairMascotPNG)
        }

        let pairPNG = renderWidgetPairMascotPNG(
            isPaired: snapshot.isPaired,
            isTogether: isTogether,
            localExpr: localExpr,
            partnerColor: partnerColor,
            partnerExpr: partnerExpr,
            partnerDecorations: partnerDecor
        )

        cachedWidgetMascotAppearanceKey = key
        cachedWidgetPairMascotPNG = pairPNG
        return (key, pairPNG)
    }

    private func resolvedSnapshotExpression(
        base: BubbleExpression,
        rotation: [BubbleExpression]
    ) -> BubbleExpression {
        rotation.first ?? base
    }

    private func renderWidgetPairMascotPNG(
        isPaired: Bool,
        isTogether: Bool,
        localExpr: BubbleExpression,
        partnerColor: BubbleColorTheme?,
        partnerExpr: BubbleExpression,
        partnerDecorations: BubbleDecorationLoadout
    ) -> Data? {
        let bubbleSize: CGFloat = 108
        let size = FoamMascotPairScene.canvasSize(
            bubbleSize: bubbleSize,
            isPaired: isPaired,
            isTogether: isTogether
        )
        let sceneView = FoamMascotPairScene(
            isTogether: isTogether,
            isPaired: isPaired,
            localColor: localBubbleColor,
            localExpression: localExpr,
            localDecorations: localBubbleDecorations,
            partnerColor: partnerColor,
            partnerExpression: partnerExpr,
            partnerDecorations: partnerDecorations,
            bubbleSize: bubbleSize,
            animated: false,
            glowLayoutSize: 120
        )
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: sceneView)
        renderer.scale = 2.0
        renderer.isOpaque = false
        guard let rendered = renderer.uiImage else { return nil }
        return Self.trimmedPNGData(from: rendered, alphaThreshold: 20, paddingPixels: 6) ?? rendered.pngData()
    }

    private static func trimmedPNGData(
        from image: UIImage,
        alphaThreshold: UInt8 = 20,
        paddingPixels: Int = 6
    ) -> Data? {
        guard let cgImage = image.cgImage else { return image.pngData() }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return image.pngData() }

        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? cgImage.colorSpace,
              let context = CGContext(
                  data: &buffer,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else {
            return image.pngData()
        }

        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            let rowStart = y * bytesPerRow
            for x in 0..<width {
                if buffer[rowStart + x * 4 + 3] >= alphaThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return image.pngData()
        }

        let cropMinX = max(0, minX - paddingPixels)
        let cropMinY = max(0, minY - paddingPixels)
        let cropMaxX = min(width - 1, maxX + paddingPixels)
        let cropMaxY = min(height - 1, maxY + paddingPixels)
        let cropRect = CGRect(
            x: cropMinX,
            y: cropMinY,
            width: cropMaxX - cropMinX + 1,
            height: cropMaxY - cropMinY + 1
        )

        guard let normalized = context.makeImage(),
              let cropped = normalized.cropping(to: cropRect) else {
            return image.pngData()
        }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: .up).pngData()
    }

    var isPartnerSharingPlus: Bool {
        if case .partnerShared = resolvedPlusStatus.source {
            return true
        }
        return false
    }

    var currentAlbumPhotoCount: Int {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.dayPhotos.count { item in
            item.mediaKind == .photo && (pairID == nil || item.pairID == nil || item.pairID == pairID)
        }
    }

    var canAddVideo: Bool {
        isPlusActive
    }

    var remainingFreePhotoSlots: Int {
        if isPlusActive { return Int.max }
        return max(0, PlusFeatureLimits.freePhotoLimit - currentAlbumPhotoCount)
    }

    func canAddMorePhotos(additionalCount: Int = 1) -> Bool {
        isPlusActive || (currentAlbumPhotoCount + max(1, additionalCount)) <= PlusFeatureLimits.freePhotoLimit
    }

    func presentPlusPaywall(_ trigger: PlusPaywallTrigger) {
        activePaywallTrigger = trigger
    }

    func dismissPlusPaywall() {
        activePaywallTrigger = nil
    }

    func avatarImage(for role: PeerRole?) -> UIImage? {
        guard let role else { return nil }
        if role == snapshot.pairConfiguration?.localRole { return localAvatarImage }
        if role == snapshot.pairConfiguration?.localRole.opposite { return partnerAvatarImage }
        return journal.profile(for: role)?.avatarAssetID.flatMap { cachedOrLoadedImage(kind: .avatar, id: $0) }
    }

    func dayPhotoImage(id: UUID) -> UIImage? {
        cachedOrLoadedImage(kind: .dayPhoto, id: id)
    }

    func dayMediaThumbnail(for item: DayPhotoAttachment) -> UIImage? {
        _ = assetRevision
        let id = item.thumbnailAssetID ?? item.id
        if assetStore.exists(kind: .dayPhoto, id: id) {
            return dayPhotoImage(id: id)
        }
        if assetStore.hasThumbnail(id) {
            let key = "thumb:\(id.uuidString)" as NSString
            if let image = imageCache.object(forKey: key) { return image }
            if let image = UIImage(contentsOfFile: assetStore.thumbnailURL(id).path) {
                imageCache.setObject(image, forKey: key)
                return image
            }
        }
        return dayPhotoImage(id: id)
    }

    func dayThumbnailImage(id: UUID, maxPixelSize: Int) async -> UIImage? {
        guard maxPixelSize > 0 else { return nil }
        let generation = pairGeneration
        let revision = imageVersions[id, default: 0]
        let key = "\(id.uuidString):\(maxPixelSize):\(revision)"
        if let image = dayThumbnailCache.object(forKey: key as NSString) { return image }

        let task: Task<CGImage?, Never>
        let startedTask: Bool
        if let existing = dayThumbnailTasks[key] {
            task = existing
            startedTask = false
        } else {
            startedTask = true
            let lease = assetStore.pin(.dayPhoto, id)
            let useThumbnail = !assetStore.exists(kind: .dayPhoto, id: id) && assetStore.hasThumbnail(id)
            let url = useThumbnail ? assetStore.thumbnailURL(id) : assetStore.fileURL(kind: .dayPhoto, id: id)
            task = Task.detached(priority: .utility) {
                defer { withExtendedLifetime(lease) {} }
                guard !Task.isCancelled,
                      let source = CGImageSourceCreateWithURL(url as CFURL, [
                        kCGImageSourceShouldCache: false
                      ] as CFDictionary) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary)
            }
            dayThumbnailTasks[key] = task
        }

        let thumbnail = await task.value
        guard generation == pairGeneration, revision == imageVersions[id, default: 0] else { return nil }
        if startedTask { dayThumbnailTasks.removeValue(forKey: key) }
        if let image = dayThumbnailCache.object(forKey: key as NSString) { return image }
        guard let thumbnail else {
            if !assetStore.exists(kind: .dayPhoto, id: id) {
                requestMissingAssetSyncIfNeeded(kind: .dayPhoto, id: id)
            }
            return nil
        }
        let image = UIImage(cgImage: thumbnail)
        dayThumbnailCache.setObject(image, forKey: key as NSString, cost: thumbnail.bytesPerRow * thumbnail.height)
        return image
    }

    func dayVideoURL(id: UUID) -> URL? {
        _ = assetRevision
        guard assetStore.exists(kind: .dayVideo, id: id) else {
            return nil
        }
        return assetStore.fileURL(kind: .dayVideo, id: id)
    }

    func mediaAttachment(id: UUID) -> DayPhotoAttachment? {
        _ = memoryMapPinRevision
        if let mediaAttachmentsByID { return mediaAttachmentsByID[id] }

        let pairID = snapshot.pairConfiguration?.pairID
        let photos = journal.dayPhotos
        var lookup: [UUID: DayPhotoAttachment] = [:]
        lookup.reserveCapacity(photos.count)
        for photo in photos where pairID == nil || photo.pairID == nil || photo.pairID == pairID {
            // Preserve the first match if an older journal contains duplicate IDs.
            if lookup[photo.id] == nil { lookup[photo.id] = photo }
        }
        mediaAttachmentsByID = lookup
        return lookup[id]
    }

    private func cachedOrLoadedImage(kind: PairAssetKind, id: UUID) -> UIImage? {
        _ = assetRevision
        let key = "\(kind.rawValue):\(id.uuidString)" as NSString
        if let cached = imageCache.object(forKey: key) { return cached }
        let fallback = kind == .dayPhoto && assetStore.hasThumbnail(id)
        guard let data = assetStore.loadData(kind: kind, id: id) ?? (fallback ? try? Data(contentsOf: assetStore.thumbnailURL(id)) : nil),
              let image = UIImage(data: data) else {
            if !assetStore.exists(kind: kind, id: id) {
                requestMissingAssetSyncIfNeeded(kind: kind, id: id)
            }
            return nil
        }
        imageCache.setObject(image, forKey: key)
        return image
    }

    private func requestMissingAssetSyncIfNeeded(kind: PairAssetKind, id: UUID) {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard snapshot.isPaired, UIApplication.shared.applicationState == .active else { return }
        guard !assetStore.wasEvicted(kind, id) else { return }
        let token = "\(kind.rawValue):\(id.uuidString)"
        let now = Date.now
        if let last = lastMissingAssetRequestAt[token],
           now.timeIntervalSince(last) < Self.missingAssetRetryCooldownSeconds {
            return
        }
        lastMissingAssetRequestAt[token] = now
        scheduleAssetSync(delay: .milliseconds(150))
    }

    func localMemoText(forDayKey dayKey: String) -> String {
        let pairID = snapshot.pairConfiguration?.pairID
        if let localRole = snapshot.pairConfiguration?.localRole {
            let roleKey = DailyMemo.roleMemoKey(dayKey: dayKey, role: localRole)
            if let roleMemo = journal.roleDailyMemos[roleKey],
               pairID == nil || roleMemo.pairID == nil || roleMemo.pairID == pairID {
                return roleMemo.text
            }
            if journal.deletedRoleMemoKeys[roleKey] != nil {
                return ""
            }
            if let legacy = journal.dailyMemos[dayKey],
               pairID == nil || legacy.pairID == nil || legacy.pairID == pairID,
               legacy.authorRole == nil || legacy.authorRole == localRole {
                return legacy.text
            }
            return ""
        }
        if let legacy = journal.dailyMemos[dayKey],
           pairID == nil || legacy.pairID == nil || legacy.pairID == pairID {
            return legacy.text
        }
        return ""
    }

    func partnerMemoText(forDayKey dayKey: String) -> String? {
        guard let pair = snapshot.pairConfiguration else { return nil }
        let partnerRole = pair.localRole.opposite
        let roleKey = DailyMemo.roleMemoKey(dayKey: dayKey, role: partnerRole)
        if let roleMemo = journal.roleDailyMemos[roleKey],
           roleMemo.pairID == nil || roleMemo.pairID == pair.pairID {
            let trimmed = roleMemo.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : roleMemo.text
        }
        if journal.deletedRoleMemoKeys[roleKey] != nil {
            return nil
        }
        if let legacy = journal.dailyMemos[dayKey],
           legacy.pairID == nil || legacy.pairID == pair.pairID,
           legacy.authorRole == partnerRole {
            let trimmed = legacy.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : legacy.text
        }
        return nil
    }

    func memo(forDayKey dayKey: String) -> DailyMemo? {
        let pairID = snapshot.pairConfiguration?.pairID
        let candidates = [
            snapshot.pairConfiguration.map { journal.roleDailyMemos[DailyMemo.roleMemoKey(dayKey: dayKey, role: $0.localRole)] } ?? nil,
            snapshot.pairConfiguration.map { journal.roleDailyMemos[DailyMemo.roleMemoKey(dayKey: dayKey, role: $0.localRole.opposite)] } ?? nil,
            journal.dailyMemos[dayKey]
        ].compactMap { memo -> DailyMemo? in
            guard let memo, pairID == nil || memo.pairID == nil || memo.pairID == pairID else { return nil }
            let trimmed = memo.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : memo
        }
        return candidates.max { $0.updatedAt < $1.updatedAt }
    }

    func photos(forDayKey dayKey: String) -> [DayPhotoAttachment] {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.dayPhotos
            .filter { photo in
                photo.visibleDayKeys.contains(dayKey) && (pairID == nil || photo.pairID == nil || photo.pairID == pairID)
            }
            .sorted {
                let lhsDate = $0.capturedAt ?? $0.createdAt
                let rhsDate = $1.capturedAt ?? $1.createdAt
                return (lhsDate, $0.createdAt, $0.id.uuidString) < (rhsDate, $1.createdAt, $1.id.uuidString)
            }
    }

    func placeTags(forDayKey dayKey: String) -> [DayPlaceTag] {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.dayPlaceTags
            .filter { tag in
                tag.dayKey == dayKey && (pairID == nil || tag.pairID == nil || tag.pairID == pairID)
            }
            .sorted {
                ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
            }
    }

    var allMediaAttachments: [DayPhotoAttachment] {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.dayPhotos
            .filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
            .sorted { lhs, rhs in
                if lhs.dayKey != rhs.dayKey { return lhs.dayKey > rhs.dayKey }
                let lhsDate = lhs.capturedAt ?? lhs.createdAt
                let rhsDate = rhs.capturedAt ?? rhs.createdAt
                return (lhsDate, lhs.createdAt, lhs.id.uuidString) > (rhsDate, rhs.createdAt, rhs.id.uuidString)
            }
    }

    static let presetPhotoTags: [String] = [
        OHText("ご飯", "吃飯"), OHText("自炊", "下廚"), OHText("カフェ", "咖啡廳"), OHText("お出かけ", "出遊"), "旅行", OHText("デート", "約會"), OHText("おうち", "在家"), OHText("記念日", "紀念日")
    ]

    var allPhotoTags: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in allMediaAttachments {
            for tag in item.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.tag.localizedStandardCompare(rhs.tag) == .orderedAscending
            }
    }

    func mediaAttachments(linkedToPlaceTagID tagID: UUID, onDayKey dayKey: String) -> [DayPhotoAttachment] {
        guard journal.dayPlaceTags.contains(where: { $0.id == tagID && $0.dayKey == dayKey }) else { return [] }
        return allMediaAttachments.filter { $0.allPlaceTagIDs.contains(tagID) }
    }

    var allPlanEvents: [PairPlanEvent] {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.planEvents
            .filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
            .sorted { lhs, rhs in
                if lhs.startDayKey != rhs.startDayKey { return lhs.startDayKey > rhs.startDayKey }
                if lhs.endDayKey != rhs.endDayKey { return lhs.endDayKey > rhs.endDayKey }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    func planEvent(id: UUID) -> PairPlanEvent? {
        allPlanEvents.first { $0.id == id }
    }

    func planEvents(forDayKey dayKey: String) -> [PairPlanEvent] {
        allPlanEvents
            .filter { $0.contains(dayKey: dayKey) }
            .sorted { lhs, rhs in
                if lhs.startDayKey != rhs.startDayKey { return lhs.startDayKey < rhs.startDayKey }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    func planEvents(overlappingMonth monthDate: Date) -> [PairPlanEvent] {
        let cal = CalendarDateValue.gregorianCurrent
        let comps = cal.dateComponents([.year, .month], from: monthDate)
        let monthKey = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
        return allPlanEvents
            .filter { $0.overlaps(monthKey: monthKey) }
            .sorted { lhs, rhs in
                if lhs.startDayKey != rhs.startDayKey { return lhs.startDayKey < rhs.startDayKey }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    func upcomingPlanEvents(asOf date: Date = .now) -> [PairPlanEvent] {
        let todayKey = EncounterCalendarAggregator.dayKey(for: date, calendar: CalendarDateValue.gregorianCurrent)
        return allPlanEvents
            .filter { $0.endDayKey >= todayKey }
            .sorted { lhs, rhs in
                if lhs.startDayKey != rhs.startDayKey { return lhs.startDayKey < rhs.startDayKey }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    func mediaAttachments(for plan: PairPlanEvent) -> [DayPhotoAttachment] {
        PairPlanAlbumResolver.mediaAttachments(
            for: plan,
            in: journal.dayPhotos,
            pairID: snapshot.pairConfiguration?.pairID
        )
    }

    func placeTags(for plan: PairPlanEvent) -> [DayPlaceTag] {
        PairPlanAlbumResolver.placeTags(
            for: plan,
            in: journal.dayPlaceTags,
            pairID: snapshot.pairConfiguration?.pairID
        )
    }

    func effectivePlan(for photo: DayPhotoAttachment) -> PairPlanEvent? {
        PairPlanAlbumResolver.effectivePlan(for: photo, among: allPlanEvents)
    }

    func recordedSeconds(for plan: PairPlanEvent, asOf now: Date = .now) -> TimeInterval {
        let cal = CalendarDateValue.gregorianCurrent
        let startDayStart = cal.startOfDay(for: plan.startDate(calendar: cal))
        let endDayStart = cal.startOfDay(for: plan.endDate(calendar: cal))
        guard let rangeEnd = cal.date(byAdding: .day, value: 1, to: endDayStart),
              rangeEnd > startDayStart else {
            return 0
        }
        let targetInterval = DateInterval(start: startDayStart, end: rangeEnd)
        let intervals: [DateInterval] = resolvedEncounters.compactMap { enc in
            let endDate: Date? = switch enc.status {
            case .completed: enc.endedAt
            case .active: max(enc.startedAt, now)
            case .unknownEnd: nil
            }
            guard let endDate, endDate > enc.startedAt else { return nil }
            let clampedStart = max(enc.startedAt, targetInterval.start)
            let clampedEnd = min(endDate, targetInterval.end)
            guard clampedEnd > clampedStart else { return nil }
            return DateInterval(start: clampedStart, end: clampedEnd)
        }
        guard !intervals.isEmpty else { return 0 }
        let sorted = intervals.sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var curStart = sorted[0].start
        var curEnd = sorted[0].end
        for interval in sorted.dropFirst() {
            if interval.start <= curEnd {
                curEnd = max(curEnd, interval.end)
            } else {
                total += curEnd.timeIntervalSince(curStart)
                curStart = interval.start
                curEnd = interval.end
            }
        }
        total += curEnd.timeIntervalSince(curStart)
        return total
    }

    var memoryMapPins: [MemoryMapPin] {
        _ = memoryMapPinRevision
        if let cachedMemoryMapPins { return cachedMemoryMapPins }
        let pins = MemoryMapPinBuilder.buildPins(from: journal, pairID: snapshot.pairConfiguration?.pairID)
        cachedMemoryMapPins = pins
        return pins
    }

    var mapConquestSummary: MapConquestSummary {
        let pins = memoryMapPins
        let regions = mapRegionResolver.cache
        if let cachedMapConquest, cachedMapConquest.regions == regions {
            return cachedMapConquest.summary
        }
        let summary = MapRegionCatalog.summarize(pins: pins, resolvedByCoordinateKey: regions)
        cachedMapConquest = (regions, summary)
        return summary
    }

    private func invalidateMapPins() {
        cachedMemoryMapPins = nil
        cachedMapConquest = nil
        memoryMapPinRevision &+= 1
    }

    func refreshMapRegionsIfNeeded() async {
        #if DEBUG
        let allowNetwork = !isSandboxDemo
        #else
        let allowNetwork = true
        #endif
        await mapRegionResolver.resolveMissingRegions(for: memoryMapPins, allowNetworkLookup: allowNetwork)
        evaluateMissionUnlocks(allowNotification: allowNetwork)
    }

    var allWishItems: [PairWishItem] {
        let pairID = snapshot.pairConfiguration?.pairID
        return journal.wishItems
            .filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
            .sorted { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
                if lhs.isCompleted {
                    let lKey = lhs.completedDayKey ?? ""
                    let rKey = rhs.completedDayKey ?? ""
                    if lKey != rKey { return lKey > rKey }
                }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    func wishItem(id: UUID) -> PairWishItem? {
        allWishItems.first { $0.id == id }
    }

    func completedWishItems(forDayKey dayKey: String) -> [PairWishItem] {
        allWishItems
            .filter { $0.isCompleted && $0.completedDayKey == dayKey }
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    @discardableResult
    func addWishItem(title: String, category: PairWishCategory = .outing) -> PairWishItem? {
        saveWishItem(
            existingID: nil,
            title: title,
            category: category,
            isCompleted: false,
            completedDayKey: nil,
            linkedPhotoIDs: [],
            note: nil
        )
    }

    @discardableResult
    func saveWishItem(
        existingID: UUID? = nil,
        title: String,
        category: PairWishCategory,
        isCompleted: Bool,
        completedDayKey: String?,
        linkedPhotoIDs: [UUID],
        note: String?
    ) -> PairWishItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let existing = existingID.flatMap { wishItem(id: $0) }
        let item = PairWishItem(
            id: existing?.id ?? existingID ?? UUID(),
            pairID: existing?.pairID ?? snapshot.pairConfiguration?.pairID,
            title: trimmed,
            category: category,
            isCompleted: isCompleted,
            completedDayKey: completedDayKey,
            linkedPhotoIDs: linkedPhotoIDs,
            note: note,
            authorRole: existing?.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: existing?.createdAt ?? .now,
            updatedAt: .now
        )
        write { try $0.upsertWishItem(item) }
        scheduleHistorySyncIfPaired(priority: .immediate)
        return wishItem(id: item.id) ?? item
    }

    func toggleWishCompletion(
        id: UUID,
        todayDayKey: String = EncounterCalendarAggregator.dayKey(for: .now)
    ) {
        guard let existing = wishItem(id: id) else { return }
        let nextCompleted = !existing.isCompleted
        let nextDayKey = nextCompleted ? (existing.completedDayKey ?? todayDayKey) : existing.completedDayKey
        let updated = PairWishItem(
            id: existing.id,
            pairID: existing.pairID ?? snapshot.pairConfiguration?.pairID,
            title: existing.title,
            category: existing.category,
            isCompleted: nextCompleted,
            completedDayKey: nextDayKey,
            linkedPhotoIDs: existing.linkedPhotoIDs,
            note: existing.note,
            authorRole: existing.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: existing.createdAt,
            updatedAt: .now
        )
        write { try $0.upsertWishItem(updated) }
        scheduleHistorySyncIfPaired(priority: .batched)
        if nextCompleted {
            requestAppReviewIfAppropriate()
        }
    }

    func deleteWishItem(id: UUID) {
        write { try $0.deleteWishItem(id: id) }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func pairMissionProgressList(asOf date: Date = .now) -> [PairMissionProgress] {
        let conquest = mapConquestSummary
        let input = PairMissionEvaluator.buildInput(
            resolvedEncounters: resolvedEncounters,
            journal: journal,
            pairID: snapshot.pairConfiguration?.pairID,
            mapPinCount: memoryMapPins.count,
            visitedPrefectureCount: conquest.visitedPrefectureCount,
            visitedCountryCount: conquest.visitedCountryCount,
            calendar: CalendarDateValue.gregorianCurrent,
            now: date
        )
        return PairMissionEvaluator.evaluate(input: input)
    }

    var daysTogetherCount: Int? {
        guard let anniversaryDate else { return nil }
        return SpecialDayCalculator.daysTogether(since: anniversaryDate)
    }

    func daysTogetherCount(asOf date: Date) -> Int? {
        guard let anniversaryDate else { return nil }
        return SpecialDayCalculator.daysTogether(since: anniversaryDate, asOf: date)
    }

    var togetherStatusTitle: String {
        let trimmed = partnerNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? OHText("いっしょにいるよ", "我們在一起囉") : OHText("\(trimmed)といっしょにいるよ", "正在和\(trimmed)一起度過時光")
    }

    func specialDayEvents(on date: Date) -> [SpecialDayEvent] {
        SpecialDayCalculator.events(
            on: date, anniversary: anniversaryDate, myBirthday: localBirthday, partnerBirthday: partnerBirthday
        )
    }

    func visibleCalendarSpecialDayEvents(on date: Date) -> [SpecialDayEvent] {
        specialDayEvents(on: date).filter { event in
            switch event {
            case .anniversary: anniversaryMarkStyle != .none
            case .myBirthday: myBirthdayMarkStyle != .none
            case .partnerBirthday: partnerBirthdayMarkStyle != .none
            case .seasonal: true
            }
        }
    }

    var displayPartnerName: String {
        let trimmed = partnerNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? OHText("パートナー", "另一半") : trimmed
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        userDefaults.set(true, forKey: DefaultsKey.onboarding)
    }

    func setLocalBubbleColor(_ color: BubbleColorTheme) {
        localBubbleColor = color
        userDefaults.set(color.rawValue, forKey: DefaultsKey.color)
        publishLocalProfile()
    }

    func setLocalBubbleExpression(_ expression: BubbleExpression) {
        localBubbleExpression = expression
        userDefaults.set(expression.rawValue, forKey: DefaultsKey.expression)
        publishLocalProfile()
    }

    func setLocalBubbleExpressionRotation(_ pool: [BubbleExpression]) {
        var seen = Set<BubbleExpression>()
        let deduplicated = pool.filter { seen.insert($0).inserted }
        localBubbleExpressionRotation = deduplicated
        userDefaults.set(deduplicated.map(\.rawValue), forKey: DefaultsKey.expressionRotation)
        publishLocalProfile()
    }

    func setLocalBubbleDecorations(_ decorations: BubbleDecorationLoadout) {
        localBubbleDecorations = decorations
        if let encoded = try? JSONEncoder().encode(decorations) {
            userDefaults.set(encoded, forKey: DefaultsKey.decorations)
        }
        publishLocalProfile()
    }

    func setLocalBirthday(_ birthday: CalendarDateValue?) {
        localBirthday = birthday
        let encoded = birthday.flatMap { try? JSONEncoder().encode($0) }
        userDefaults.set(encoded, forKey: DefaultsKey.birthday)
        publishLocalProfile(priority: .immediate)
        evaluateBubbleUnlocks(allowNotification: true)
    }

    private func publishLocalProfile(priority: SyncDebouncePriority = .batched, allowAssetSync: Bool = true) {
        guard let role = snapshot.pairConfiguration?.localRole else { return }
        let shareablePlus: SyncedPlusEntitlement? = plusManager.hasCompletedInitialEntitlementRefresh
            ? resolvedPlusStatus.shareableOwnEntitlement
            : nil
        write {
            try $0.setRoleProfile(
                role: role,
                bubbleColor: localBubbleColor,
                birthday: localBirthday,
                avatarAssetID: localAvatarAssetID,
                expression: localBubbleExpression,
                expressionRotationPool: localBubbleExpressionRotation,
                decorations: localBubbleDecorations,
                plusEntitlement: shareablePlus
            )
        }
        scheduleHistorySyncIfPaired(priority: priority, allowAssetSync: allowAssetSync)
    }

    private func syncLocalPlusEntitlementIfNeeded() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard plusManager.hasCompletedInitialEntitlementRefresh else { return }
        guard let role = snapshot.pairConfiguration?.localRole else { return }
        let shareable = resolvedPlusStatus.shareableOwnEntitlement
        let existing = journal.profile(for: role)?.plusEntitlement
        guard !shareable.hasSameGrant(as: existing) else { return }
        publishLocalProfile()
    }

    @discardableResult
    func setLocalAvatar(rawImageData: Data) -> Bool {
        guard let jpegData = PhotoMetadataProcessor.processAvatar(from: rawImageData) else { return false }
        return setLocalAvatar(croppedJPEGData: jpegData)
    }

    @discardableResult
    func setLocalAvatar(croppedJPEGData jpegData: Data) -> Bool {
        let newID = UUID()
        do {
            try assetStore.saveData(jpegData, kind: .avatar, id: newID)
        } catch {
            journalError = error.localizedDescription
            return false
        }
        let previousID = localAvatarAssetID
        localAvatarAssetID = newID
        userDefaults.set(newID.uuidString, forKey: DefaultsKey.avatarAssetID)
        if let image = UIImage(data: jpegData) {
            imageCache.setObject(image, forKey: "\(PairAssetKind.avatar.rawValue):\(newID.uuidString)" as NSString)
        }
        if let previousID {
            assetStore.deleteData(kind: .avatar, id: previousID)
            imageCache.removeObject(forKey: "\(PairAssetKind.avatar.rawValue):\(previousID.uuidString)" as NSString)
            deleteRemoteAssetBestEffort(kind: .avatar, id: previousID)
        }
        assetRevision += 1
        publishLocalProfile(priority: .immediate)
        scheduleAssetSync(delay: .milliseconds(300))
        return true
    }

    func clearLocalAvatar() {
        let previousID = localAvatarAssetID
        localAvatarAssetID = nil
        userDefaults.removeObject(forKey: DefaultsKey.avatarAssetID)
        if let previousID {
            assetStore.deleteData(kind: .avatar, id: previousID)
            imageCache.removeObject(forKey: "\(PairAssetKind.avatar.rawValue):\(previousID.uuidString)" as NSString)
            deleteRemoteAssetBestEffort(kind: .avatar, id: previousID)
        }
        assetRevision += 1
        publishLocalProfile(priority: .immediate)
    }

    func setPartnerNickname(_ nickname: String) {
        partnerNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        userDefaults.set(partnerNickname, forKey: DefaultsKey.nickname)
    }

    func setAnniversaryDate(_ date: CalendarDateValue?) {
        write { try $0.setAnniversary(date) }
        evaluateBubbleUnlocks(allowNotification: true)
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func setAnniversaryMarkStyle(_ style: AnniversaryMarkStyle) {
        anniversaryMarkStyle = style
        userDefaults.set(style.rawValue, forKey: DefaultsKey.anniversaryMarkStyle)
    }

    func setMyBirthdayMarkStyle(_ style: BirthdayMarkStyle) {
        myBirthdayMarkStyle = style
        userDefaults.set(style.rawValue, forKey: DefaultsKey.myBirthdayMarkStyle)
    }

    func setPartnerBirthdayMarkStyle(_ style: BirthdayMarkStyle) {
        partnerBirthdayMarkStyle = style
        userDefaults.set(style.rawValue, forKey: DefaultsKey.partnerBirthdayMarkStyle)
    }

    func requestBluetoothPermission() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        engine.start()
        refreshPermissionStates()
    }

    func refreshPermissionStates() {
        bluetoothAuthorization = CBManager.authorization
    }

    var isAutoRecordingEnabled: Bool { snapshot.isAutoRecordingEnabled }

    var isTogetherNow: Bool { activeSessionStartDate != nil }
    var activeSessionStartDate: Date? {
        #if DEBUG
        if let debugSimulatedActiveSessionStart { return debugSimulatedActiveSessionStart }
        #endif
        return EncounterCalendarAggregator.coalescedActiveSessionStart(
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal
        )
    }

    private var activePairPeerSessions: [SyncedPeerSession] {
        guard let pairID = snapshot.pairConfiguration?.pairID else { return [] }
        return peerSessions.filter { $0.pairID == pairID }
    }

    var syncedPeerSessionCount: Int { activePairPeerSessions.count }

    var resolvedEncounters: [ResolvedEncounter] {
        EncounterCalendarAggregator.resolveEncounters(
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal
        )
    }

    var historySyncStatusText: String {
        switch historySyncState {
        case .idle:
            return snapshot.isPaired ? OHText("未同期", "尚未同步") : OHText("ペア設定後に同期します", "配對後就會同步")
        case .syncing:
            return OHText("CloudKit 同期中…", "正在同步 CloudKit…")
        case let .synced(date, peerCount):
            return OHText("\(date.formatted(date: .omitted, time: .shortened)) 同期済み（相手 \(peerCount) 件）", "\(date.formatted(date: .omitted, time: .shortened)) 已同步（對方有 \(peerCount) 筆）")
        case let .unavailable(reason), let .failed(reason):
            return reason
        }
    }

    var isHistorySyncing: Bool {
        if case .syncing = historySyncState { return true }
        return false
    }

    var pairSpaceStatusText: String {
        switch pairSpaceStatus {
        case .idle:
            return OHText("未設定", "尚未設定")
        case .settingUp:
            return lastHistorySyncBackend == .publicFallback
                ? OHText("Public DB（共有スペースを準備中）", "公開資料庫（正在準備共享空間）") : OHText("共有スペースを準備中…", "正在準備共享空間…")
        case .connected(.privateDB, _, true):
            return OHText("Private DB（同一Apple ID）", "私人資料庫（同一個 Apple ID）")
        case .connected(.privateDB, _, false):
            return OHText("Private DB 共有", "共享私人資料庫")
        case .connected(.sharedDB, _, _):
            return OHText("Shared DB 接続中", "正在連接共享資料庫")
        case let .unavailable(reason), let .failed(reason):
            return lastHistorySyncBackend == .publicFallback ? OHText("Public DB（移行待機中）\n\(reason)", "公開資料庫（等待移轉）\n\(reason)") : reason
        }
    }

    var locationSyncStatusText: String {
        switch locationSyncState {
        case .idle:
            return snapshot.isPaired ? OHText("未同期", "尚未同步") : OHText("ペア設定後に同期します", "配對後就會同步")
        case .syncing:
            return OHText("CloudKit 同期中…", "正在同步 CloudKit…")
        case let .synced(date, peerDays):
            return OHText("\(date.formatted(date: .omitted, time: .shortened)) 同期済み（相手 \(peerDays) 日分）", "\(date.formatted(date: .omitted, time: .shortened)) 已同步（對方有 \(peerDays) 天的紀錄）")
        case let .unavailable(reason), let .failed(reason):
            return reason
        }
    }

    var isLocationSyncing: Bool {
        if case .syncing = locationSyncState { return true }
        return false
    }

    private func write(_ operation: (JournalStore) throws -> JournalSnapshot) {
        do {
            journal = try operation(journalStore)
            journalError = nil
            historyInputRevision += 1
            evaluateMissionUnlocks(allowNotification: true)
        } catch { journalError = error.localizedDescription }
    }

    func currentResolvedEncounter(for encounter: ResolvedEncounter) -> ResolvedEncounter? {
        let probeIDs = Set(encounter.linkedSessionIDs.isEmpty ? [encounter.id] : encounter.linkedSessionIDs)
        return resolvedEncounters.first { candidate in
            candidate.id == encounter.id || !probeIDs.isDisjoint(with: candidate.linkedSessionIDs)
        }
    }

    func previewMerge(editing target: ResolvedEncounter?, startedAt: Date, endedAt: Date?, now: Date = .now) -> EncounterMergePlan {
        let resolvedTarget: ResolvedEncounter?
        if let target {
            guard let current = currentResolvedEncounter(for: target) else {
                return EncounterMergePlan(target: target, absorbed: [], mergedStart: startedAt, mergedEnd: endedAt)
            }
            resolvedTarget = current
        } else {
            resolvedTarget = nil
        }
        return EncounterMergePlanner.plan(
            editing: resolvedTarget,
            proposedStart: startedAt,
            proposedEnd: endedAt,
            among: resolvedEncounters,
            now: now
        )
    }

    func addManualEncounter(startedAt: Date, endedAt: Date, now: Date = .now) {
        let plan = previewMerge(editing: nil, startedAt: startedAt, endedAt: endedAt, now: now)
        applyMergePlan(plan)
    }

    func updateResolvedEncounter(_ encounter: ResolvedEncounter, startedAt: Date, endedAt: Date, now: Date = .now) {
        guard let current = currentResolvedEncounter(for: encounter) else { return }
        let plan = previewMerge(editing: current, startedAt: startedAt, endedAt: endedAt, now: now)
        applyMergePlan(plan)
    }

    func deleteResolvedEncounter(_ encounter: ResolvedEncounter) {
        let current = currentResolvedEncounter(for: encounter) ?? encounter
        switch current.source {
        case let .manual(id):
            write { try $0.deleteManualRecord(id: id) }
        case .auto, .peerAuto, .peerCompleted, .autoEdited, .locationMatched:
            let ids = current.linkedSessionIDs.isEmpty ? [current.id] : current.linkedSessionIDs
            let updates = Dictionary(uniqueKeysWithValues: ids.map { ($0, SessionOverrideAction.deleted) })
            write { try $0.setSessionOverrides(updates, pairID: snapshot.pairConfiguration?.pairID) }
        }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func completeUnknownEnd(_ encounter: ResolvedEncounter, startedAt: Date? = nil, endedAt: Date, now: Date = .now) {
        guard let current = currentResolvedEncounter(for: encounter) else { return }
        let plan = previewMerge(editing: current, startedAt: startedAt ?? current.startedAt, endedAt: endedAt, now: now)
        applyMergePlan(plan)
    }

    func updateActiveEncounterStart(_ encounter: ResolvedEncounter, startedAt: Date, now: Date = .now) {
        guard let current = currentResolvedEncounter(for: encounter) else { return }
        switch current.status {
        case .completed:
            guard let end = current.endedAt, end > startedAt else {
                journalError = OHText("記録が終了したため、終了時刻より前に調整してください", "這段紀錄已結束，請調整至結束時間之前")
                return
            }
            updateResolvedEncounter(current, startedAt: startedAt, endedAt: end, now: now)
        case .active, .unknownEnd:
            guard startedAt <= max(current.startedAt, now) else {
                journalError = OHText("開始時刻は現在時刻より前に設定してください", "開始時間必須早於現在")
                return
            }
            if current.status == .active {
                applyMergePlan(previewMerge(editing: current, startedAt: startedAt, endedAt: nil, now: now))
            } else {
                var updates: [UUID: SessionOverrideAction] = [current.id: .adjustedStart(startedAt: startedAt)]
                for id in current.linkedSessionIDs where id != current.id { updates[id] = .deleted }
                write { try $0.setSessionOverrides(updates, pairID: snapshot.pairConfiguration?.pairID) }
                scheduleHistorySyncIfPaired(priority: .immediate)
            }
        }
    }

    func saveMemo(dayKey: String, text: String) {
        if let localRole = snapshot.pairConfiguration?.localRole {
            write {
                try $0.setRoleMemo(
                    dayKey: dayKey,
                    role: localRole,
                    text: text,
                    pairID: snapshot.pairConfiguration?.pairID
                )
            }
        } else {
            write {
                try $0.setMemo(dayKey: dayKey, text: text, pairID: nil, authorRole: nil)
            }
        }
        scheduleHistorySyncIfPaired()
    }

    func updateDayPhotoLocation(
        id: UUID,
        coordinate: GeoCoordinate?,
        locationName: String?,
        placeTagID: UUID? = nil
    ) {
        write {
            try $0.updateDayPhotoLocation(
                id: id,
                coordinate: coordinate,
                locationName: locationName,
                placeTagID: placeTagID
            )
        }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func updateDayPhotoTags(id: UUID, tags: [String]) {
        write {
            try $0.updateDayPhotoTags(id: id, tags: tags)
        }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func linkMedia(id: UUID, to placeTag: DayPlaceTag) {
        guard var photo = mediaAttachment(id: id), !photo.allPlaceTagIDs.contains(placeTag.id) else { return }
        photo.setPlaceTagLinked(placeTag.id, linked: true)
        write { try $0.addDayPhoto(photo) }
        scheduleHistorySyncIfPaired()
    }

    private func unlinkMedia(_ photo: DayPhotoAttachment, fromPlaceTag id: UUID) {
        if photo.linkedPlaceTagIDs.contains(id) {
            var updated = photo
            updated.setPlaceTagLinked(id, linked: false)
            write { try $0.addDayPhoto(updated) }
        }
        if photo.placeTagID == id {
            updateDayPhotoLocation(id: photo.id, coordinate: photo.coordinate, locationName: photo.locationName, placeTagID: nil)
        }
        scheduleHistorySyncIfPaired()
    }

    func updateLinkedMedia(from initial: Set<UUID>, to selected: Set<UUID>, for tag: DayPlaceTag) {
        for id in selected.subtracting(initial) {
            linkMedia(id: id, to: tag)
        }
        for id in initial.subtracting(selected) {
            if let photo = mediaAttachment(id: id), photo.allPlaceTagIDs.contains(tag.id) {
                unlinkMedia(photo, fromPlaceTag: tag.id)
            }
        }
    }

    func canUnlinkDay(_ photo: DayPhotoAttachment, day: String) -> Bool {
        photo.dayKey != day || photo.visibleDayKeys.count > 1 || !photo.allPlaceTagIDs.isEmpty ||
        journal.wishItems.contains { $0.linkedPhotoIDs.contains(photo.id) } ||
        allPlanEvents.contains { !PairPlanAlbumResolver.mediaAttachments(for: $0, in: [photo], pairID: photo.pairID).isEmpty }
    }

    func unlinkDayPhoto(id: UUID, day: String) {
        guard var photo = mediaAttachment(id: id) else { return }
        // Preserve albums whose date-based membership would otherwise disappear with this day.
        let albums = allPlanEvents.filter { !PairPlanAlbumResolver.mediaAttachments(for: $0, in: [photo], pairID: photo.pairID).isEmpty }
        photo.setDayLinked(day, linked: false)
        for plan in albums where PairPlanAlbumResolver.mediaAttachments(for: plan, in: [photo], pairID: photo.pairID).isEmpty {
            photo.setPlanLinked(plan.id, linked: true)
        }
        write { try $0.addDayPhoto(photo) }
        scheduleHistorySyncIfPaired()
    }

    func deleteDayPhoto(id: UUID) {
        let existing = mediaAttachment(id: id)
        write { try $0.deleteDayPhoto(id: id) }
        guard journalError == nil else { return }
        let displayID = existing?.thumbnailAssetID ?? id
        invalidateImage(displayID)
        imageCache.removeObject(forKey: "thumb:\(displayID.uuidString)" as NSString)
        if existing?.mediaKind == .video {
            assetStore.deleteData(kind: .dayVideo, id: id)
            deleteRemoteAssetBestEffort(kind: .dayVideo, id: id)
            if let thumbID = existing?.thumbnailAssetID {
                assetStore.deleteData(kind: .dayPhoto, id: thumbID)
                imageCache.removeObject(forKey: "\(PairAssetKind.dayPhoto.rawValue):\(thumbID.uuidString)" as NSString)
                deleteRemoteAssetBestEffort(kind: .dayPhoto, id: thumbID)
            }
        } else {
            assetStore.deleteData(kind: .dayPhoto, id: id)
            imageCache.removeObject(forKey: "\(PairAssetKind.dayPhoto.rawValue):\(id.uuidString)" as NSString)
            deleteRemoteAssetBestEffort(kind: .dayPhoto, id: id)
        }
        do { try photoLibraryStore.update(mediaScope) { $0.assets[id] = nil } }
        catch { journalError = error.localizedDescription }
        assetRevision += 1
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    @discardableResult
    func addDayPlaceTag(
        dayKey: String,
        name: String,
        address: String? = nil,
        coordinate: GeoCoordinate? = nil
    ) -> DayPlaceTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let tag = DayPlaceTag(
            pairID: snapshot.pairConfiguration?.pairID,
            dayKey: dayKey,
            name: trimmed,
            address: address,
            coordinate: coordinate,
            authorRole: snapshot.pairConfiguration?.localRole
        )
        write { try $0.addDayPlaceTag(tag) }
        scheduleHistorySyncIfPaired(priority: .immediate)
        return tag
    }

    @discardableResult
    func updateDayPlaceTag(
        _ existing: DayPlaceTag,
        name: String,
        address: String?,
        coordinate: GeoCoordinate?
    ) -> DayPlaceTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let updated = DayPlaceTag(
            id: existing.id,
            pairID: existing.pairID ?? snapshot.pairConfiguration?.pairID,
            dayKey: existing.dayKey,
            name: trimmed,
            address: address,
            coordinate: coordinate,
            authorRole: existing.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: existing.createdAt,
            updatedAt: .now
        )
        write { try $0.addDayPlaceTag(updated) }
        for photo in photos(forDayKey: existing.dayKey) where photo.placeTagID == existing.id {
            updateDayPhotoLocation(
                id: photo.id,
                coordinate: updated.coordinate ?? photo.coordinate,
                locationName: updated.name,
                placeTagID: updated.id
            )
        }
        scheduleHistorySyncIfPaired(priority: .immediate)
        return updated
    }

    func deleteDayPlaceTag(id: UUID) {
        let linkedPhotos = journal.dayPhotos.filter { $0.allPlaceTagIDs.contains(id) }
        write { try $0.deleteDayPlaceTag(id: id) }
        for photo in linkedPhotos { unlinkMedia(photo, fromPlaceTag: id) }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    @discardableResult
    func savePlanEvent(
        existingID: UUID? = nil,
        title: String,
        startDayKey: String,
        endDayKey: String,
        icon: PairPlanIcon,
        memo: String?,
        checklist: [PairPlanChecklistItem]
    ) -> PairPlanEvent? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let existing = existingID.flatMap { planEvent(id: $0) }
        let normalizedChecklist = checklist.compactMap { item -> PairPlanChecklistItem? in
            let itemTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !itemTitle.isEmpty else { return nil }
            return PairPlanChecklistItem(
                id: item.id,
                title: itemTitle,
                isDone: item.isDone,
                kind: item.kind,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            )
        }
        let event = PairPlanEvent(
            id: existing?.id ?? existingID ?? UUID(),
            pairID: existing?.pairID ?? snapshot.pairConfiguration?.pairID,
            title: trimmed,
            startDayKey: startDayKey,
            endDayKey: endDayKey,
            icon: icon,
            memo: memo,
            checklist: normalizedChecklist,
            deletedChecklistItemIDs: existing?.deletedChecklistItemIDs ?? [:],
            detailsUpdatedAt: existing?.detailsUpdatedAt,
            authorRole: existing?.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: existing?.createdAt ?? .now,
            updatedAt: .now
        )
        write { try $0.upsertPlanEvent(event) }
        scheduleHistorySyncIfPaired(priority: .immediate)
        return planEvent(id: event.id) ?? event
    }

    @discardableResult
    func appendPlanChecklistItem(planID: UUID, title: String, kind: PairPlanChecklistKind) -> PairPlanChecklistItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let plan = planEvent(id: planID) else { return nil }
        let newItem = PairPlanChecklistItem(title: trimmed, isDone: false, kind: kind, createdAt: .now, updatedAt: .now)
        var checklist = plan.checklist
        checklist.append(newItem)
        let updated = PairPlanEvent(
            id: plan.id,
            pairID: plan.pairID ?? snapshot.pairConfiguration?.pairID,
            title: plan.title,
            startDayKey: plan.startDayKey,
            endDayKey: plan.endDayKey,
            icon: plan.icon,
            memo: plan.memo,
            checklist: checklist,
            deletedChecklistItemIDs: plan.deletedChecklistItemIDs,
            detailsUpdatedAt: plan.detailsUpdatedAt,
            authorRole: plan.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: plan.createdAt,
            updatedAt: .now
        )
        write { try $0.upsertPlanEvent(updated) }
        scheduleHistorySyncIfPaired(priority: .batched)
        return newItem
    }

    func removePlanChecklistItem(planID: UUID, itemID: UUID) {
        guard let plan = planEvent(id: planID) else { return }
        let filtered = plan.checklist.filter { $0.id != itemID }
        guard filtered.count != plan.checklist.count else { return }
        let updated = PairPlanEvent(
            id: plan.id,
            pairID: plan.pairID ?? snapshot.pairConfiguration?.pairID,
            title: plan.title,
            startDayKey: plan.startDayKey,
            endDayKey: plan.endDayKey,
            icon: plan.icon,
            memo: plan.memo,
            checklist: filtered,
            deletedChecklistItemIDs: plan.deletedChecklistItemIDs,
            detailsUpdatedAt: plan.detailsUpdatedAt,
            authorRole: plan.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: plan.createdAt,
            updatedAt: .now
        )
        write { try $0.upsertPlanEvent(updated) }
        scheduleHistorySyncIfPaired(priority: .batched)
    }

    func togglePlanChecklistItem(planID: UUID, itemID: UUID) {
        guard let plan = planEvent(id: planID),
              let index = plan.checklist.firstIndex(where: { $0.id == itemID }) else { return }
        var checklist = plan.checklist
        checklist[index].isDone.toggle()
        let updated = PairPlanEvent(
            id: plan.id,
            pairID: plan.pairID ?? snapshot.pairConfiguration?.pairID,
            title: plan.title,
            startDayKey: plan.startDayKey,
            endDayKey: plan.endDayKey,
            icon: plan.icon,
            memo: plan.memo,
            checklist: checklist,
            deletedChecklistItemIDs: plan.deletedChecklistItemIDs,
            detailsUpdatedAt: plan.detailsUpdatedAt,
            authorRole: plan.authorRole ?? snapshot.pairConfiguration?.localRole,
            createdAt: plan.createdAt,
            updatedAt: .now
        )
        write { try $0.upsertPlanEvent(updated) }
        scheduleHistorySyncIfPaired(priority: .batched)
    }

    func deletePlanEvent(id: UUID) {
        write { try $0.deletePlanEvent(id: id) }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    func setPlanLinked(id: UUID, planID: UUID, linked: Bool) {
        guard mediaAttachment(id: id) != nil else { return }
        write { try $0.setDayPhotoPlanLinked(id: id, planID: planID, linked: linked) }
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    private func applyMergePlan(_ plan: EncounterMergePlan) {
        let survivor = plan.survivingActiveEncounter ?? plan.target
        var removed = plan.absorbed.filter { $0.id != survivor?.id }
        if let target = plan.target, target.id != survivor?.id { removed.append(target) }

        var deleteManualIDs: [UUID] = []
        var sessionOverrideUpdates: [UUID: SessionOverrideAction] = [:]
        for encounter in removed {
            if case let .manual(id) = encounter.source {
                deleteManualIDs.append(id)
            } else {
                let ids = encounter.linkedSessionIDs.isEmpty ? [encounter.id] : encounter.linkedSessionIDs
                for id in ids { sessionOverrideUpdates[id] = .deleted }
            }
        }

        var keepManualID: UUID?
        if let active = plan.survivingActiveEncounter {
            for id in active.linkedSessionIDs { sessionOverrideUpdates[id] = .deleted }
            sessionOverrideUpdates[active.id] = .adjustedStart(startedAt: plan.mergedStart)
        } else {
            guard let end = plan.mergedEnd, end > plan.mergedStart else { return }
            if let target = plan.target {
                if case let .manual(id) = target.source {
                    keepManualID = id
                } else {
                    for id in target.linkedSessionIDs { sessionOverrideUpdates[id] = .deleted }
                    sessionOverrideUpdates[target.id] = .edited(startedAt: plan.mergedStart, endedAt: end)
                }
            }
        }

        write { store in
            try store.applyMergedMutation(
                pairID: snapshot.pairConfiguration?.pairID,
                keepManualID: keepManualID,
                createManual: survivor == nil,
                mergedStart: plan.mergedStart,
                mergedEnd: plan.mergedEnd,
                deleteManualIDs: deleteManualIDs,
                sessionOverrideUpdates: sessionOverrideUpdates
            )
        }
        evaluateBubbleUnlocks(allowNotification: true)
        scheduleHistorySyncIfPaired(priority: .immediate)
    }

    private enum SyncDebouncePriority {
        case immediate
        case batched

        var delay: Duration {
            switch self {
            case .immediate: .milliseconds(300)
            case .batched: .seconds(1)
            }
        }
    }

    private func scheduleHistorySyncIfPaired(
        priority: SyncDebouncePriority = .batched,
        allowAssetSync: Bool = true
    ) {
        guard journalError == nil, snapshot.isPaired else { return }
        scheduleHistorySync(delay: priority.delay, allowAssetSync: allowAssetSync)
    }

    func daySummaries(forMonth monthDate: Date) -> [String: DaySummary] {
        EncounterCalendarAggregator.daySummaries(
            forMonth: monthDate,
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal,
            activeReferenceDate: .now
        )
    }

    func daySummary(for date: Date) -> DaySummary {
        EncounterCalendarAggregator.daySummary(
            for: date,
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal,
            activeReferenceDate: .now
        )
    }

    func monthlyRecordedSeconds(forMonth monthDate: Date) -> TimeInterval {
        EncounterCalendarAggregator.monthlyRecordedSeconds(
            forMonth: monthDate,
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal,
            activeReferenceDate: .now
        )
    }

    func metDayCount(forMonth monthDate: Date) -> Int {
        EncounterCalendarAggregator.metDayCount(
            forMonth: monthDate,
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal,
            activeReferenceDate: .now
        )
    }

    func lifetimeRecordedSeconds() -> TimeInterval {
        EncounterCalendarAggregator.lifetimeRecordedSeconds(
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal
        )
    }

    func lifetimeMetDayCount(asOf date: Date = .now) -> Int {
        EncounterCalendarAggregator.lifetimeMetDayCount(
            autoSessions: snapshot.sessions,
            peerSessions: activePairPeerSessions,
            locationSessions: locationMatchedSessions,
            journal: journal,
            activeReferenceDate: date
        )
    }

    func currentCumulativeSeconds(asOf date: Date = .now) -> TimeInterval {
        let base = lifetimeRecordedSeconds()
        let activeElapsed: TimeInterval
        if let start = activeSessionStartDate {
            activeElapsed = max(0, date.timeIntervalSince(start))
        } else {
            activeElapsed = 0
        }
        #if DEBUG
        return base + activeElapsed + max(0, debugBonusHours) * 3600.0
        #else
        return base + activeElapsed
        #endif
    }

    func currentEffectiveDays(asOf date: Date = .now) -> Int {
        let anniversaryDays = daysTogetherCount(asOf: date) ?? 0
        let metDays = lifetimeMetDayCount(asOf: date)
        let base = max(anniversaryDays, metDays)
        #if DEBUG
        return base + max(0, debugBonusDays)
        #else
        return base
        #endif
    }

    private func detectedEventsSnapshot(asOf date: Date) -> Set<BubbleEventKind> {
        let encounterDates = resolvedEncounters.flatMap { encounter -> [Date] in
            if let end = encounter.endedAt {
                return [encounter.startedAt, end]
            }
            return [encounter.startedAt]
        }
        var detected = BubbleEventDetector.detectedEvents(
            asOf: date,
            encounterDates: encounterDates,
            anniversary: anniversaryDate,
            myBirthday: localBirthday,
            partnerBirthday: partnerBirthday
        )
        detected.formUnion(achievedBubbleEvents)
        #if DEBUG
        detected.formUnion(debugSimulatedEvents)
        #endif
        return detected
    }

    func setHomeDecorLoadout(_ loadout: HomeDecorLoadout) {
        homeDecorLoadout = loadout
        if let encoded = try? JSONEncoder().encode(loadout) {
            userDefaults.set(encoded, forKey: DefaultsKey.homeDecorLoadout)
        }
    }

    func resetHomeDecorLoadout() {
        homeDecorLoadout = .none
        userDefaults.removeObject(forKey: DefaultsKey.homeDecorLoadout)
    }

    func markHomeDecorUnlocksSeen() {
        guard !unseenUnlockedHomeDecorIDs.isEmpty else { return }
        unseenUnlockedHomeDecorIDs.removeAll()
        userDefaults.removeObject(forKey: DefaultsKey.unseenUnlockedHomeDecorIDs)
    }

    func missionCompletionSnapshot(asOf date: Date = .now) -> (completedIDs: Set<String>, fractions: [String: Double]) {
        let progressList = pairMissionProgressList(asOf: date)
        let completedIDs = Set(progressList.filter(\.isCompleted).map(\.id))
        let fractions = Dictionary(uniqueKeysWithValues: progressList.map { ($0.id, $0.fraction) })
        return (completedIDs, fractions)
    }

    func homeDecorUnlockProgress(asOf date: Date = .now) -> HomeDecorUnlockProgress {
        let missionSnapshot = missionCompletionSnapshot(asOf: date)
        #if DEBUG
        let unlockAll = debugUnlockAllBubbleItems
        #else
        let unlockAll = false
        #endif
        return HomeDecorUnlockProgress(
            completedMissionIDs: missionSnapshot.completedIDs,
            missionFractions: missionSnapshot.fractions,
            hasPlus: isPlusActive,
            unlockAllOverride: unlockAll
        )
    }

    func bubbleUnlockProgress(asOf date: Date = .now) -> BubbleUnlockProgress {
        let missionSnapshot = missionCompletionSnapshot(asOf: date)
        #if DEBUG
        let unlockAll = debugUnlockAllBubbleItems
        #else
        let unlockAll = false
        #endif
        return BubbleUnlockProgress(
            cumulativeSeconds: currentCumulativeSeconds(asOf: date),
            effectiveDays: currentEffectiveDays(asOf: date),
            hasDiscoveredSecretPop: hasDiscoveredSecretPop,
            achievedEvents: detectedEventsSnapshot(asOf: date),
            completedMissionIDs: missionSnapshot.completedIDs,
            missionFractions: missionSnapshot.fractions,
            hasPlus: isPlusActive,
            unlockAllOverride: unlockAll
        )
    }

    func evaluateBubbleUnlocks(asOf date: Date = .now, allowNotification: Bool = true) {
        defer {
            evaluateMissionUnlocks(asOf: date, allowNotification: allowNotification)
        }
        let detected = detectedEventsSnapshot(asOf: date)
        #if DEBUG
        let persistentEvents = isSandboxDemo
            ? detected
            : detected.subtracting(debugSimulatedEvents)
        #else
        let persistentEvents = detected
        #endif
        if !persistentEvents.isSubset(of: achievedBubbleEvents) {
            achievedBubbleEvents.formUnion(persistentEvents)
            userDefaults.set(achievedBubbleEvents.map(\.rawValue).sorted(), forKey: DefaultsKey.achievedBubbleEvents)
        }

        let missionSnapshot = missionCompletionSnapshot(asOf: date)
        let progress = BubbleUnlockProgress(
            cumulativeSeconds: currentCumulativeSeconds(asOf: date),
            effectiveDays: currentEffectiveDays(asOf: date),
            hasDiscoveredSecretPop: hasDiscoveredSecretPop,
            achievedEvents: detected,
            completedMissionIDs: missionSnapshot.completedIDs,
            missionFractions: missionSnapshot.fractions,
            hasPlus: isPlusActive,
            unlockAllOverride: {
                #if DEBUG
                return debugUnlockAllBubbleItems
                #else
                return false
                #endif
            }()
        )
        let newlyUnlocked = progress.unlockedNonStarterItems.filter {
            !$0.requirement.isPlus && !seenUnlockedItemIDs.contains($0.id)
        }
        guard !newlyUnlocked.isEmpty else { return }

        for item in newlyUnlocked {
            seenUnlockedItemIDs.insert(item.id)
            unseenUnlockedItemIDs.insert(item.id)
        }
        userDefaults.set(Array(seenUnlockedItemIDs).sorted(), forKey: DefaultsKey.seenUnlockedItems)
        userDefaults.set(Array(unseenUnlockedItemIDs).sorted(), forKey: DefaultsKey.unseenUnlockedItems)

        // Mission-gated bubble rewards are highlighted by the MissionAchievementToastBanner instead of a duplicate toast.
        let nonMissionUnlocks = newlyUnlocked.filter { !$0.requirement.isMission }
        var canShowBanner = allowNotification && hasCompletedOnboarding && !nonMissionUnlocks.isEmpty
        #if DEBUG
        if ScreenshotScene.current != nil {
            canShowBanner = false
        }
        #endif
        if canShowBanner {
            if let existing = activeUnlockBanner {
                var merged = existing.items
                for item in nonMissionUnlocks where !merged.contains(where: { $0.id == item.id }) {
                    merged.append(item)
                }
                activeUnlockBanner = BubbleUnlockBanner(items: merged)
            } else {
                activeUnlockBanner = BubbleUnlockBanner(items: nonMissionUnlocks)
            }
        }
    }

    private func seedBaselineCompletedMissionsIfNeeded() {
        let firstMissionSeed = userDefaults.object(forKey: DefaultsKey.seenCompletedMissions) == nil
        let firstHomeDecorSeed = userDefaults.object(forKey: DefaultsKey.seenUnlockedHomeDecorIDs) == nil
        guard firstMissionSeed || firstHomeDecorSeed else { return }

        let missionSnapshot = missionCompletionSnapshot()
        if firstMissionSeed {
            seenCompletedMissionIDs = missionSnapshot.completedIDs
            userDefaults.set(Array(missionSnapshot.completedIDs).sorted(), forKey: DefaultsKey.seenCompletedMissions)

            // Seed pre-existing mission-gated bubble items quietly so upgrades don't fire stale NEW badges.
            for item in BubbleUnlockCatalog.nonStarterItems where item.requirement.isMission {
                if case let .mission(reqID) = item.requirement, missionSnapshot.completedIDs.contains(reqID) {
                    seenUnlockedItemIDs.insert(item.id)
                }
            }
            userDefaults.set(Array(seenUnlockedItemIDs).sorted(), forKey: DefaultsKey.seenUnlockedItems)
        }

        if firstHomeDecorSeed {
            let decorProgress = HomeDecorUnlockProgress(
                completedMissionIDs: missionSnapshot.completedIDs,
                missionFractions: missionSnapshot.fractions,
                hasPlus: isPlusActive,
                unlockAllOverride: false
            )
            let baselineIDs = Set(decorProgress.unlockedNonStarterItems.map(\.id))
            seenUnlockedHomeDecorIDs.formUnion(baselineIDs)
            userDefaults.set(Array(seenUnlockedHomeDecorIDs).sorted(), forKey: DefaultsKey.seenUnlockedHomeDecorIDs)
        }
    }

    func evaluateMissionUnlocks(asOf date: Date = .now, allowNotification: Bool = true) {
        let completed = pairMissionProgressList(asOf: date).filter(\.isCompleted)
        let newlyAchieved = completed.filter { !seenCompletedMissionIDs.contains($0.id) }.map(\.definition)
        guard !newlyAchieved.isEmpty else { return }

        for mission in newlyAchieved {
            seenCompletedMissionIDs.insert(mission.id)
        }
        userDefaults.set(Array(seenCompletedMissionIDs).sorted(), forKey: DefaultsKey.seenCompletedMissions)

        let decorProgress = homeDecorUnlockProgress(asOf: date)
        let newlyUnlockedDecor = decorProgress.unlockedNonStarterItems.filter {
            !$0.requirement.isPlus && !seenUnlockedHomeDecorIDs.contains($0.id)
        }
        for item in newlyUnlockedDecor {
            seenUnlockedHomeDecorIDs.insert(item.id)
            unseenUnlockedHomeDecorIDs.insert(item.id)
        }
        if !newlyUnlockedDecor.isEmpty {
            userDefaults.set(Array(seenUnlockedHomeDecorIDs).sorted(), forKey: DefaultsKey.seenUnlockedHomeDecorIDs)
            userDefaults.set(Array(unseenUnlockedHomeDecorIDs).sorted(), forKey: DefaultsKey.unseenUnlockedHomeDecorIDs)
        }

        let achievedIDs = Set(newlyAchieved.map(\.id))
        let unlockedBubbleParts = BubbleUnlockCatalog.nonStarterItems.filter { item in
            switch item.requirement {
            case let .mission(reqID):
                return achievedIDs.contains(reqID)
            case let .completedMissionCount(count):
                return seenCompletedMissionIDs.count >= count && !seenUnlockedItemIDs.contains(item.id)
            default:
                return false
            }
        }
        let freshBubbleParts = unlockedBubbleParts.filter { !seenUnlockedItemIDs.contains($0.id) }
        if !freshBubbleParts.isEmpty {
            for item in freshBubbleParts {
                seenUnlockedItemIDs.insert(item.id)
                unseenUnlockedItemIDs.insert(item.id)
            }
            userDefaults.set(Array(seenUnlockedItemIDs).sorted(), forKey: DefaultsKey.seenUnlockedItems)
            userDefaults.set(Array(unseenUnlockedItemIDs).sorted(), forKey: DefaultsKey.unseenUnlockedItems)
        }

        var rewardNames: [String] = []
        rewardNames.append(contentsOf: unlockedBubbleParts.map(\.title))
        let milestoneAndVisualDecor = newlyUnlockedDecor.filter { item in
            if item.category != .titleBadge { return true }
            if case .completedMissionCount = item.requirement { return true }
            return false
        }
        rewardNames.append(contentsOf: milestoneAndVisualDecor.map {
            $0.category == .titleBadge ? OHText("ランク「\($0.title)」", "等級「\($0.title)」") : $0.title
        })
        if rewardNames.isEmpty {
            rewardNames.append(contentsOf: newlyAchieved.map { OHText("称号「\($0.title)」", "稱號「\($0.title)」") })
        }

        var canNotify = allowNotification && hasCompletedOnboarding
        #if DEBUG
        if isSandboxDemo || ScreenshotScene.current != nil {
            canNotify = false
        }
        #endif
        guard canNotify else { return }

        let primaryBubbleCat = unlockedBubbleParts.first?.category
        let primaryHomeCat = milestoneAndVisualDecor.first?.category
            ?? (newlyUnlockedDecor.isEmpty ? nil : .titleBadge)

        if let existing = activeMissionBanner {
            var mergedMissions = existing.missions
            for item in newlyAchieved where !mergedMissions.contains(where: { $0.id == item.id }) {
                mergedMissions.append(item)
            }
            var mergedRewards = existing.rewardNames
            for name in rewardNames where !mergedRewards.contains(name) {
                mergedRewards.append(name)
            }
            activeMissionBanner = MissionAchievementBanner(
                missions: mergedMissions,
                rewardNames: mergedRewards,
                primaryBubbleCategory: existing.primaryBubbleCategory ?? primaryBubbleCat,
                primaryHomeDecorCategory: existing.primaryHomeDecorCategory ?? primaryHomeCat
            )
        } else {
            activeMissionBanner = MissionAchievementBanner(
                missions: newlyAchieved,
                rewardNames: rewardNames,
                primaryBubbleCategory: primaryBubbleCat,
                primaryHomeDecorCategory: primaryHomeCat
            )
        }
        scheduleMissionLocalNotification(for: newlyAchieved, rewardNames: rewardNames)
        requestAppReviewIfAppropriate(asOf: date)
    }

    func requestAppReviewIfAppropriate(asOf date: Date = .now) {
        guard hasCompletedOnboarding, journalError == nil else { return }
        #if DEBUG
        if isSandboxDemo || ScreenshotScene.current != nil {
            return
        }
        #endif
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.1"
        let completedMissionCount = pairMissionProgressList(asOf: date).count(where: \.isCompleted)
        let metDayCount = lifetimeMetDayCount(asOf: date)
        let completedWishCount = allWishItems.count(where: \.isCompleted)
        guard ReviewPromptPolicy.shouldRequestReview(
            state: reviewPromptState,
            currentVersion: currentVersion,
            completedMissionCount: completedMissionCount,
            metDayCount: metDayCount,
            completedWishCount: completedWishCount,
            now: date
        ) else {
            return
        }
        reviewPromptState = ReviewPromptPolicy.recordingPrompt(
            from: reviewPromptState,
            version: currentVersion,
            at: date
        )
        if let encoded = try? JSONEncoder().encode(reviewPromptState) {
            userDefaults.set(encoded, forKey: DefaultsKey.reviewPromptState)
        }
        reviewPromptTask?.cancel()
        reviewPromptTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled, let self else { return }
            self.reviewPromptRequestToken += 1
        }
    }

    func dismissMissionBanner() {
        activeMissionBanner = nil
    }

    func refreshNotificationAuthorizationStatus() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        Task { @MainActor [weak self] in
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            self?.notificationAuthorizationStatus = settings.authorizationStatus
        }
    }

    func requestNotificationPermission() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        Task { @MainActor [weak self] in
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            self?.refreshNotificationAuthorizationStatus()
        }
    }

    private func scheduleMissionLocalNotification(
        for missions: [PairMissionDefinition],
        rewardNames: [String] = []
    ) {
        guard !missions.isEmpty else { return }
        #if DEBUG
        if isSandboxDemo || ScreenshotScene.current != nil { return }
        #endif
        Task { @MainActor [weak self] in
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            self?.notificationAuthorizationStatus = settings.authorizationStatus
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                break
            default:
                return
            }

            let rewardSummary: String? = rewardNames.isEmpty
                ? nil
                : OHText(
                    "報酬「\(rewardNames.prefix(2).joined(separator: "・"))\(rewardNames.count > 2 ? " ほか" : "")」を解放しました",
                    "已解鎖獎勵「\(rewardNames.prefix(2).joined(separator: "・"))\(rewardNames.count > 2 ? "等" : "")」"
                )

            let content = UNMutableNotificationContent()
            content.title = OHText("ミッション達成！", "任務完成！")
            if missions.count == 1, let first = missions.first {
                if let rewardSummary {
                    content.body = OHText("「\(first.title)」を達成！\(rewardSummary)", "完成了「\(first.title)」！\(rewardSummary)")
                } else {
                    content.body = OHText("「\(first.title)」を達成しました！\(first.subtitle)", "完成了「\(first.title)」！\(first.subtitle)")
                }
            } else {
                let preview = missions.prefix(2).map(\.title).joined(separator: "・")
                let suffix = missions.count > 2 ? OHText(" ほか", "等") : ""
                if let rewardSummary {
                    content.body = OHText("\(missions.count)個のミッションを達成（\(preview)\(suffix)）！\(rewardSummary)", "完成了 \(missions.count) 個任務（\(preview)\(suffix)）！\(rewardSummary)")
                } else {
                    content.body = OHText("\(missions.count)個のミッションを達成しました（\(preview)\(suffix)）", "完成了 \(missions.count) 個任務（\(preview)\(suffix)）")
                }
            }
            content.sound = .default
            content.userInfo = ["ourhoursRoute": "missions"]

            let request = UNNotificationRequest(
                identifier: "ourhours.mission.\(UUID().uuidString)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            )
            try? await center.add(request)
        }
    }

    func recordSecretBubblePop() {
        let alreadyDiscovered = hasDiscoveredSecretPop
        if !alreadyDiscovered {
            hasDiscoveredSecretPop = true
            userDefaults.set(true, forKey: DefaultsKey.discoveredSecretPop)
        }
        guard !alreadyDiscovered else { return }
        secretPopUnlockTask?.cancel()
        let delay: Duration = UIAccessibility.isReduceMotionEnabled ? .milliseconds(450) : .milliseconds(2700)
        secretPopUnlockTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.evaluateBubbleUnlocks(allowNotification: true)
        }
    }

    func dismissUnlockBanner() {
        activeUnlockBanner = nil
    }

    func markBubbleUnlocksSeen() {
        guard !unseenUnlockedItemIDs.isEmpty else { return }
        unseenUnlockedItemIDs.removeAll()
        userDefaults.removeObject(forKey: DefaultsKey.unseenUnlockedItems)
    }

    func startInvitePairing() throws -> String {
        let bundle = PairingPayloadCodec.makePairingBundle()
        try configure(bundle.localConfiguration)
        return bundle.peerQRPayload
    }

    func prepareInvitePairing(cloudSetupTimeout: Duration = .seconds(2.5)) async throws -> String {
        try Task.checkCancellation()
        let bundle = PairingPayloadCodec.makePairingBundle()
        try configure(bundle.localConfiguration)
        let generation = pairGeneration
        let setupTask = Task { await ensurePairSpaceReady() }
        let (completion, continuation) = AsyncStream<Void>.makeStream()
        Task {
            _ = await setupTask.value
            continuation.finish()
        }
        let timer = Task {
            do {
                try await Task.sleep(for: cloudSetupTimeout)
                continuation.finish()
            } catch is CancellationError {
                return
            } catch {
                continuation.finish()
            }
        }
        defer { timer.cancel() }
        var iterator = completion.makeAsyncIterator()
        _ = await iterator.next()
        try Task.checkCancellation()
        guard isPairActive(bundle.localConfiguration, generation: generation),
              let updated = snapshot.pairConfiguration else { throw CancellationError() }
        return updated.cloudShareURL == nil ? bundle.peerQRPayload : PairingPayloadCodec.encode(updated, for: .partnerB)
    }

    func ensureInviteShareURLForExistingPair() async -> String? {
        guard let pair = snapshot.pairConfiguration, pair.localRole == .partnerA else { return nil }
        let generation = pairGeneration
        if pair.cloudShareURL == nil {
            await ensurePairSpaceReady()
        }
        guard isPairActive(pair, generation: generation), let current = snapshot.pairConfiguration else { return nil }
        return PairingPayloadCodec.encode(current, for: .partnerB)
    }

    @discardableResult
    func ensurePairSpaceReady() async -> PairSpaceContext? {
        #if DEBUG
        if isSandboxDemo { return nil }
        #endif
        guard !Task.isCancelled, let config = snapshot.pairConfiguration else { return nil }
        if let activePairSpaceContext, !activePairSpaceContext.needsMaintenance { return activePairSpaceContext }
        if let pairSpaceSetupTask { return await pairSpaceSetupTask.value }
        return await resolvePairSpace(config: config)
    }

    private func resolvePairSpace(config: PairConfiguration, metadata: CKShare.Metadata? = nil) async -> PairSpaceContext? {
        let generation = pairGeneration
        let reset = pairSpaceResetTask
        if activePairSpaceContext == nil {
            pairSpaceStatus = .settingUp
        }
        let setup = Task { [weak self, pairSpace] () -> PairSpaceContext? in
            await reset?.value
            guard let self, generation == pairGeneration else { return nil }
            defer { if generation == pairGeneration { pairSpaceSetupTask = nil } }
            guard !Task.isCancelled else { return nil }
            let result: PairSpaceResolutionResult
            if let metadata {
                result = await pairSpace.acceptExternalShareMetadata(metadata, expectedConfig: config)
            } else {
                result = await pairSpace.resolveContext(for: config)
            }
            guard generation == pairGeneration else { return nil }
            guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
            if result.context != nil || activePairSpaceContext == nil {
                pairSpaceStatus = result.status
                activePairSpaceContext = result.context
            }
            if let current = snapshot.pairConfiguration, let shareURL = result.discoveredShareURL,
               shareURL != current.cloudShareURL {
                engine.configurePair(current.withCloudShareURL(shareURL))
                snapshot = engine.currentSnapshot()
            }
            return activePairSpaceContext
        }
        pairSpaceSetupTask = setup
        return await withTaskCancellationHandler {
            await setup.value
        } onCancel: {
            setup.cancel()
        }
    }

    private func isPairActive(_ config: PairConfiguration, generation: Int) -> Bool {
        pairGeneration == generation && snapshot.pairConfiguration?.matchesCredentials(of: config) == true
    }

    func completePairing(fromURLString value: String) throws {
        let configuration = try PairingPayloadCodec.decode(value)
        guard configuration.localRole == .partnerB else { throw PairingPayloadError.invalidRole }
        try configure(configuration)
    }

    private func configure(_ configuration: PairConfiguration) throws {
        #if DEBUG
        if isSandboxDemo { throw PairSetupError.saveFailed }
        #endif
        let previous = snapshot.pairConfiguration
        let changedPair = previous?.matchesCredentials(of: configuration) != true
        if changedPair { try resetCycleConsent() }
        engine.configurePair(configuration)
        snapshot = engine.currentSnapshot()
        guard snapshot.pairConfiguration == configuration else {
            throw PairSetupError.saveFailed
        }
        if changedPair {
            resetLocationSyncState(for: previous)
            resetPairSpace()
            historySyncState = .idle
            locationSyncState = .idle
        }
        write {
            try $0.prepareForPairTransition(from: previous?.pairID, to: configuration.pairID, resetCycleSharing: changedPair)
        }
        if previous == nil {
            do { try photoLibraryStore.adoptLocalMedia(into: mediaScope) }
            catch { journalError = error.localizedDescription }
            resumeMediaImports()
        }
        let transitionError = journalError
        confirmedPeerPairID = nil
        if let cachedPeer = try? peerSyncStore.load(), cachedPeer.pairID == configuration.pairID {
            peerSessions = cachedPeer.sessions
        } else {
            peerSessions = []
        }
        if previous?.pairID != configuration.pairID {
            if previous != nil {
                _ = try? locationStore.clearAll()
                locationMatchedSessions = []
            }
            write { try $0.clearRoleProfiles() }
        }
        let shareablePlus: SyncedPlusEntitlement? = plusManager.hasCompletedInitialEntitlementRefresh
            ? resolvedPlusStatus.shareableOwnEntitlement
            : nil
        write {
            try $0.setRoleProfile(
                role: configuration.localRole,
                bubbleColor: localBubbleColor,
                birthday: localBirthday,
                avatarAssetID: localAvatarAssetID,
                expression: localBubbleExpression,
                expressionRotationPool: localBubbleExpressionRotation,
                decorations: localBubbleDecorations,
                plusEntitlement: shareablePlus
            )
        }
        if let transitionError { journalError = transitionError }
        if let metadata = pendingExternalShareMetadata {
            pendingExternalShareMetadata = nil
            if metadata.share.recordID.zoneID.zoneName == PairSpaceCrypto.zoneName(for: configuration) {
                handleAcceptedExternalShare(metadata)
            }
        }
        engine.start()
        scheduleHistorySync(delay: .seconds(1))
        scheduleAssetSync(delay: .seconds(2))
        if UIApplication.shared.applicationState == .active {
            startForegroundSyncMonitor()
        }
        if locationMonitor.isEnabled {
            locationMonitor.startIfAuthorized()
            scheduleLocationSync(delay: .seconds(1))
        }
    }

    var hasPartnerConnectedForCurrentPair: Bool {
        guard let pair = snapshot.pairConfiguration else { return false }
        if confirmedPeerPairID == pair.pairID { return true }
        if snapshot.activeLinkCount > 0 { return true }
        if let lastAuth = snapshot.lastAuthDate, lastAuth >= pair.createdAt { return true }
        if journal.profile(for: pair.localRole.opposite) != nil { return true }
        return false
    }

    func unpair() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        pendingExternalShareMetadata = nil
        let previousConfig = snapshot.pairConfiguration
        let previousContext = activePairSpaceContext
        do { try resetCycleConsent() } catch {
            // Never let a corrupted local cycle file block unpairing; clear in-memory consent and partner notifications.
            journalError = error.localizedDescription
            cycle.sharingPairID = nil
            cycle.consentUpdatedAt = max(.now, cycle.consentUpdatedAt.addingTimeInterval(0.001))
            if let previousConfig { setWithdrawalPending(false, for: previousConfig) }
            CycleNotifications.update(own: cycle.selfNotificationsEnabled ? ownCycleForecast : nil, partner: nil)
        }
        engine.unpair()
        snapshot = engine.currentSnapshot()
        guard !snapshot.isPaired else { return }
        confirmedPeerPairID = nil
        if let previousConfig {
            CloudKitHistorySync.clearObservedPeerState(for: previousConfig)
        }
        resetLocationSyncState(for: previousConfig)
        write { try $0.prepareForPairTransition(from: previousConfig?.pairID, to: nil) }
        let transitionError = journalError
        write { try $0.clearRoleProfiles() }
        if let transitionError { journalError = transitionError }
        setPartnerNickname("")
        scheduledSyncTask?.cancel()
        scheduledHistorySyncTask?.cancel()
        scheduledAssetSyncTask?.cancel()
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
        pendingAssetSyncRequested = false
        lastMissingAssetRequestAt.removeAll()
        assetSyncTask?.cancel()
        _ = try? locationStore.clearAll()
        try? peerSyncStore.clearAll()
        peerSessions = []
        historySyncState = .idle
        locationMatchedSessions = []
        locationSyncState = .idle
        resetPairSpace(purging: previousConfig, context: previousContext)
    }

    private func resetPairSpace(purging config: PairConfiguration? = nil, context: PairSpaceContext? = nil) {
        var thumbnailsToDelete = Set<UUID>()
        if let config {
            for photo in journal.dayPhotos where photo.pairID == config.pairID {
                thumbnailsToDelete.insert(photo.id)
                if let thumbID = photo.thumbnailAssetID { thumbnailsToDelete.insert(thumbID) }
            }
            thumbnailsToDelete.formUnion(journal.deletedDayPhotos.keys)
        }
        pairGeneration += 1
        uploadWake?.finish()
        uploadWake = nil
        trimTask?.cancel()
        activeCheckpoint?.invalidate()
        if let config {
            UploadCheckpoint.clear(defaults: userDefaults, key: "ourhours.uploadedAssets." + PairSpaceCrypto.zoneName(for: config))
        }
        assetStore.resetSync()
        resetTransfer()
        mediaImportProgress = nil
        activeCheckpoint = nil
        activePendingDeletes = nil
        for slot in fullDownloads.values { slot.cancelAll() }
        fullDownloads.removeAll()
        if !thumbnailsToDelete.isEmpty {
            assetStore.deleteThumbnails(thumbnailsToDelete, clearingEvictions: true)
        }
        imageCache.removeAllObjects()
        imageVersions.removeAll()
        dayThumbnailCache.removeAllObjects()
        for task in dayThumbnailTasks.values { task.cancel() }
        dayThumbnailTasks.removeAll()
        activePairSpaceContext = nil
        pairSpaceStatus = .idle
        lastHistorySyncBackend = nil
        assetDownloadProgress = nil
        uploadingMediaIDs = []

        if let config { engine.enqueuePendingPurge(config) }

        let previousReset = pairSpaceResetTask
        let setup = pairSpaceSetupTask
        let history = historySyncTask
        let location = locationSyncTask
        let assets = assetSyncTask
        pairSpaceSetupTask = nil
        historySyncTask = nil
        locationSyncTask = nil
        locationSyncTaskMode = nil
        locationSyncTaskPeerDays.removeAll()
        assetSyncTask = nil
        assetSyncWaiters.removeAll()
        pairSpaceResetTask = Task { [weak self, pairSpace] in
            await previousReset?.value
            _ = await setup?.value
            _ = await history?.value
            _ = await location?.value
            _ = await assets?.value
            await pairSpace.invalidate()
            await self?.drainPendingPurges(priorityConfig: config, context: context)
        }
    }

    private func drainPendingPurges(
        priorityConfig: PairConfiguration? = nil, context: PairSpaceContext? = nil
    ) async {
        var pending = engine.loadPendingPurges()
        if let priorityConfig {
            pending.removeAll { $0.matchesCredentials(of: priorityConfig) }
            pending.insert(priorityConfig, at: 0)
        }
        for config in pending {
            guard snapshot.pairConfiguration?.matchesCredentials(of: config) != true else { continue }
            let cachedContext = priorityConfig?.matchesCredentials(of: config) == true ? context : nil
            let historyPurged = await historySync.purgeOwnRecord(config: config, context: cachedContext, pairSpace: pairSpace)
            let locationPurged = await locationSync.purgeOwnRecords(config: config, context: cachedContext, pairSpace: pairSpace)
            // Keep the zone accessible until both record purges have succeeded.
            if historyPurged, locationPurged,
               snapshot.pairConfiguration?.matchesCredentials(of: config) != true,
               await pairSpace.purgePairSpace(config: config) {
                engine.removePendingPurge(config)
            }
        }
    }

    private func invalidatePairSpaceForAccountOrZoneChange() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        if let config = snapshot.pairConfiguration {
            resetLocationSyncState(for: config)
            let key = "ourhours.uploadedAssets." + PairSpaceCrypto.zoneName(for: config)
            activeCheckpoint?.invalidate()
            UploadCheckpoint.clear(defaults: userDefaults, key: key)
        }
        resetPairSpace()
        pairSpaceStatus = snapshot.isPaired ? .settingUp : .idle
        guard snapshot.isPaired else { return }
        Task { await syncSharedHistoryNow() }
        if locationMonitor.isEnabled && isAutoRecordingEnabled {
            Task { await syncLocationNow(requestFreshFix: false, mode: .full) }
        }
    }

    func setAutoRecordingEnabled(_ enabled: Bool) {
        engine.setAutoRecordingEnabled(enabled)
        if enabled && locationMonitor.isEnabled {
            scheduleLocationSync(delay: .seconds(1))
        }
    }

    func clearLogs() {
        engine.clearLogs()
        resetLocationSyncState(for: snapshot.pairConfiguration)
        _ = try? locationStore.clearAll()
        try? peerSyncStore.clearAll()
        peerSessions = []
        historySyncState = .idle
        locationMatchedSessions = []
        locationSyncState = .idle
    }

    private func resetLocationSyncState(for config: PairConfiguration?) {
        locationSyncStateGeneration += 1
        scheduledSyncTask?.cancel()
        endScheduledBgTask(\.pendingLocationSyncBgTaskID)
        locationSyncTask?.cancel()
        lastFullLocationSyncAt = .distantPast
        lastBLEEndedLocationSyncAt = .distantPast
        lastPushLocationSyncAt = .distantPast
        clearPendingPushLocation(for: config)
        remoteCloudKitPushTask?.cancel()
        if let config {
            CloudKitLocationSync.clearLocalSyncState(for: config)
            CloudKitPairSpace.clearZoneChangeTokens(for: config)
        }
    }

    func handleForegroundActivation() {
        refreshCycleDay()
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        resumeMediaImports()
        schedulePhotoGeocoding()
        hasHandledForegroundOrLocationWake = true
        refreshPermissionStates()
        refreshNotificationAuthorizationStatus()
        engine.handleForegroundActivation()
        locationMonitor.startIfAuthorized()
        scheduleWidgetSnapshot()
        if !engine.loadPendingPurges().isEmpty {
            let priorReset = pairSpaceResetTask
            pairSpaceResetTask = Task { [weak self] in
                await priorReset?.value
                await self?.drainPendingPurges()
            }
        }
        if snapshot.isPaired {
            if hasPendingMediaUploads {
                requestContinuedUpload?()
                scheduleAssetSync(delay: .zero)
            }
            lastMissingAssetRequestAt.removeAll()
            Task { await syncSharedHistoryNow() }
            startForegroundSyncMonitor()
        }
        Task { await plusManager.refreshEntitlements() }
        if !plusManager.hasLoadedProducts {
            Task { await plusManager.loadProducts() }
        }
        if locationMonitor.isEnabled && snapshot.isPaired && isAutoRecordingEnabled {
            let captureStale = locationMonitor.lastCaptureDate.map { Date.now.timeIntervalSince($0) > 300 } ?? true
            let shouldRefreshFix = UIApplication.shared.applicationState == .active
                && snapshot.activeSession == nil && captureStale
            let mode: LocationSyncMode = Date.now.timeIntervalSince(lastFullLocationSyncAt)
                >= Self.foregroundFullLocationSyncIntervalSeconds ? .full : .incremental
            Task { await syncLocationAndDrainPending(requestFreshFix: shouldRefreshFix, mode: mode) }
        }
        evaluateBubbleUnlocks(allowNotification: true)
    }

    func handleForegroundDeactivation() {
        foregroundSyncTask?.cancel()
        foregroundSyncTask = nil
    }

    func refreshPairSyncFromUserPull() async {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard snapshot.isPaired else { return }
        lastMissingAssetRequestAt.removeAll()
        await syncSharedHistoryNow(allowAssetSync: true)
        if activePairSpaceContext != nil {
            await syncEncryptedAssetsIfNeeded()
        }
        if locationMonitor.isEnabled && isAutoRecordingEnabled {
            _ = await syncLocationAndDrainPending(requestFreshFix: false, mode: .incremental)
        }
    }

    private func startNetworkMonitor() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.handleNetworkPathUpdate(isSatisfied: isSatisfied)
            }
        }
        monitor.start(queue: DispatchQueue(label: "io.github.inazumimakoto.OurHours.networkMonitor", qos: .utility))
        networkMonitor = monitor
    }

    private func handleNetworkPathUpdate(isSatisfied: Bool) {
        let previous = lastNetworkSatisfied
        lastNetworkSatisfied = isSatisfied
        guard isSatisfied, previous == false, snapshot.isPaired else { return }
        let isForeground = UIApplication.shared.applicationState == .active
        let historyFailed: Bool = if case .failed = historySyncState { true } else { false }
        if isForeground || historyFailed {
            lastMissingAssetRequestAt.removeAll()
            Task { [weak self] in
                await self?.syncSharedHistoryNow(allowAssetSync: isForeground)
            }
        }
        if isForeground, locationMonitor.isEnabled, isAutoRecordingEnabled {
            Task { [weak self] in
                await self?.syncLocationAndDrainPending(requestFreshFix: false, mode: .incremental)
            }
        }
    }

    private func startForegroundSyncMonitor() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        foregroundSyncTask?.cancel()
        guard snapshot.isPaired else {
            foregroundSyncTask = nil
            return
        }
        foregroundSyncTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(Self.foregroundSyncPollIntervalSeconds))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                guard UIApplication.shared.applicationState == .active, snapshot.isPaired else { return }
                await pollForegroundChanges()
            }
        }
    }

    private func pollForegroundChanges() async {
        guard snapshot.isPaired,
              UIApplication.shared.applicationState == .active else { return }
        if activePairSpaceContext != nil {
            _ = await handleRemoteCloudKitPush(isForegroundPoll: true)
        } else {
            _ = await syncSharedHistoryNow(allowAssetSync: true)
        }
    }

    func handleBackgroundLocationLaunch() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        engine.handleBackgroundWake(source: "launchLocation")
        locationMonitor.startIfAuthorized()
    }

    @discardableResult
    func syncSharedHistoryNow(allowAssetSync: Bool = true) async -> HistorySyncOutcome? {
        #if DEBUG
        if isSandboxDemo { return nil }
        #endif
        guard !Task.isCancelled, let config = snapshot.pairConfiguration else { return nil }
        if let historySyncTask {
            let outcome = await historySyncTask.value
            guard !Task.isCancelled else { return nil }
            if allowAssetSync, outcome?.succeeded == true, activePairSpaceContext != nil {
                scheduleAssetSync(delay: .zero)
            }
            return outcome
        }
        let generation = pairGeneration
        historySyncState = .syncing
        let task = Task { [weak self] () -> HistorySyncOutcome? in
            guard let self else { return nil }
            let outcome = await performHistorySync(config: config, generation: generation, allowAssetSync: allowAssetSync)
            if generation == pairGeneration {
                historySyncTask = nil
                if historySyncState == .syncing { historySyncState = .idle }
            }
            return outcome
        }
        historySyncTask = task
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func performHistorySync(
        config: PairConfiguration, generation: Int, allowAssetSync: Bool
    ) async -> HistorySyncOutcome? {
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        guard reconcileCycleSharing() else { return nil }
        let startedRevision = historyInputRevision
        var bgTaskID = UIBackgroundTaskIdentifier.invalid
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "OurHoursHistorySync") {
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
        }
        defer {
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
            }
        }

        let context = await ensurePairSpaceReady()
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        let outcome = await historySync.sync(
            config: config,
            localSessions: snapshot.sessions,
            journalStore: journalStore,
            peerSyncStore: peerSyncStore,
            context: context,
            pairSpace: pairSpace,
            onPendingWithdrawal: { [weak self] prefs in
                guard let self else { return }
                cycle = prefs
                setWithdrawalPending(true, for: config)
            },
            isPairActive: { [weak self] in
                !Task.isCancelled && self?.isPairActive(config, generation: generation) == true
            }
        )
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        if outcome.succeeded, !sharesOwnCycle, !CloudKitHistorySync.needsLegacyCleanup(for: config),
           (!CloudKitHistorySync.hasObservedZone(for: config) || outcome.backend != .publicFallback),
           let sent = outcome.journal?.roleCycles[config.localRole.shortCode], !sent.isSharingEnabled,
           let latest = try? journalStore.load(), latest.roleCycles[config.localRole.shortCode] == sent {
            setWithdrawalPending(false, for: config)
        }
        historySyncState = outcome.state
        lastHistorySyncBackend = outcome.backend
        if outcome.peerRecordDetected {
            confirmedPeerPairID = config.pairID
        }
        if !outcome.recoveredOwnSessions.isEmpty {
            engine.importRecoveredSessions(outcome.recoveredOwnSessions)
            snapshot = engine.currentSnapshot()
        }
        var journalChangedDuringSync = false
        if let updatedJournal = outcome.journal {
            // Local edits can reach disk while CloudKit is uploading its earlier snapshot.
            journal = (try? journalStore.load()) ?? updatedJournal
            journalChangedDuringSync = journal != updatedJournal
            let profile = journal.profile(for: config.localRole)
            if localAvatarAssetID == nil, let recoveredAvatar = profile?.avatarAssetID {
                localAvatarAssetID = recoveredAvatar
                userDefaults.set(recoveredAvatar.uuidString, forKey: DefaultsKey.avatarAssetID)
                assetRevision += 1
            }
            let entitlementOutOfSync = plusManager.hasCompletedInitialEntitlementRefresh
                && !resolvedPlusStatus.shareableOwnEntitlement.hasSameGrant(as: profile?.plusEntitlement)
            if profile?.bubbleColor != localBubbleColor
                || profile?.birthday != localBirthday
                || profile?.avatarAssetID != localAvatarAssetID
                || profile?.expression != localBubbleExpression
                || profile?.expressionRotationPool != localBubbleExpressionRotation
                || profile?.decorations != localBubbleDecorations
                || entitlementOutOfSync {
                publishLocalProfile(allowAssetSync: allowAssetSync)
            }
        }
        if let updatedPeer = outcome.peerSessions {
            peerSessions = updatedPeer
        }
        evaluateBubbleUnlocks(allowNotification: true)
        if outcome.invalidateContext {
            activePairSpaceContext = nil
            pairSpaceStatus = .settingUp
            await pairSpace.invalidate()
        } else if context != nil, allowAssetSync, UIApplication.shared.applicationState == .active {
            scheduleAssetSync(delay: .zero)
        }
        if isPairActive(config, generation: generation),
           historyInputRevision != startedRevision || journalChangedDuringSync {
            scheduleHistorySyncIfPaired(allowAssetSync: allowAssetSync)
        }
        return outcome
    }

    @discardableResult
    func syncLocationNow(
        requestFreshFix: Bool, mode: LocationSyncMode = .full, extraPeerDays: Set<String> = []
    ) async -> LocationSyncOutcome? {
        #if DEBUG
        if isSandboxDemo { return nil }
        #endif
        guard let config = snapshot.pairConfiguration, isAutoRecordingEnabled, locationMonitor.isEnabled else {
            return nil
        }
        let generation = pairGeneration
        let stateGeneration = locationSyncStateGeneration
        let allowFreshFix = requestFreshFix && UIApplication.shared.applicationState != .background
        if allowFreshFix {
            await locationMonitor.requestFreshFixAndWait(source: .manualSyncFix, timeoutSeconds: 4.0)
        }
        while !Task.isCancelled, isPairActive(config, generation: generation),
              stateGeneration == locationSyncStateGeneration,
              isAutoRecordingEnabled, locationMonitor.isEnabled {
            if let locationSyncTask {
                let needsFollowUp = locationSyncTask.isCancelled || (locationSyncTaskMode != .full
                    && (mode == .full || !extraPeerDays.isSubset(of: locationSyncTaskPeerDays)))
                let outcome = await locationSyncTask.value
                guard !Task.isCancelled, isPairActive(config, generation: generation),
                      stateGeneration == locationSyncStateGeneration else { return nil }
                if !needsFollowUp && !locationSyncTask.isCancelled { return outcome }
                continue
            }
            locationSyncState = .syncing
            let task = Task { [weak self] () -> LocationSyncOutcome? in
                guard let self else { return nil }
                defer {
                    if generation == pairGeneration {
                        locationSyncTask = nil
                        locationSyncTaskMode = nil
                        locationSyncTaskPeerDays.removeAll()
                        if locationSyncState == .syncing { locationSyncState = .idle }
                    }
                }
                return await performLocationSync(
                    config: config, generation: generation, mode: mode, extraPeerDays: extraPeerDays
                )
            }
            locationSyncTask = task
            locationSyncTaskMode = mode
            locationSyncTaskPeerDays = extraPeerDays
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
        }
        return nil
    }

    private func performLocationSync(
        config: PairConfiguration, generation: Int, mode: LocationSyncMode, extraPeerDays: Set<String>
    ) async -> LocationSyncOutcome? {
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        let startedRevision = locationInputRevision
        var bgTaskID = UIBackgroundTaskIdentifier.invalid
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "OurHoursLocationSync") {
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
                bgTaskID = .invalid
            }
        }
        defer {
            if bgTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskID)
            }
        }

        let context = await ensurePairSpaceReady()
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        let outcome = await locationSync.sync(
            config: config,
            store: locationStore,
            context: context,
            pairSpace: pairSpace,
            mode: mode,
            extraPeerDays: extraPeerDays,
            isPairActive: { [weak self] in
                !Task.isCancelled && self?.isPairActive(config, generation: generation) == true
            }
        )
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return nil }
        locationSyncState = outcome.state
        if mode == .full, case .synced = outcome.state {
            lastFullLocationSyncAt = .now
        }
        if let updated = try? locationStore.load() {
            locationMatchedSessions = updated.matchedSessions
        }
        evaluateBubbleUnlocks(allowNotification: true)
        if outcome.invalidateContext {
            activePairSpaceContext = nil
            pairSpaceStatus = .settingUp
            await pairSpace.invalidate()
        }
        if UIApplication.shared.applicationState == .active,
           !Task.isCancelled, isPairActive(config, generation: generation), locationInputRevision != startedRevision {
            scheduleLocationSync(delay: .seconds(2), mode: .incremental)
        }
        return outcome
    }

    func handleRemoteCloudKitPush(isForegroundPoll: Bool = false) async -> UIBackgroundFetchResult {
        if !isForegroundPoll {
            hasHandledForegroundOrLocationWake = true
        }
        #if DEBUG
        if isSandboxDemo { return .noData }
        #endif
        guard let config = snapshot.pairConfiguration else { return .noData }
        let generation = pairGeneration
        // Concurrent notifications must read and commit their zone checkpoints in order.
        while !Task.isCancelled, let current = remoteCloudKitPushTask {
            _ = await current.value
        }
        guard !Task.isCancelled else { return .failed }
        guard isPairActive(config, generation: generation) else { return .noData }
        let task = Task { [weak self] in
            guard let self else { return UIBackgroundFetchResult.noData }
            defer { remoteCloudKitPushTask = nil }
            return await processCloudKitPush(config: config, generation: generation, isForegroundPoll: isForegroundPoll)
        }
        remoteCloudKitPushTask = task
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func processCloudKitPush(
        config: PairConfiguration,
        generation: Int,
        isForegroundPoll: Bool = false
    ) async -> UIBackgroundFetchResult {
        _ = await historySyncTask?.value
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
        let context = await ensurePairSpaceReady()
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
        let savedToken = context.flatMap { CloudKitPairSpace.loadZoneChangeToken(for: config, context: $0) }
        var summary: PairZoneChangeSummary?
        var needsFullSync = false
        if let context {
            summary = try? await pairSpace.fetchZoneChanges(in: context, since: savedToken)
            needsFullSync = savedToken == nil || summary == nil || summary?.tokenExpired == true
            if summary?.tokenExpired == true, !Task.isCancelled {
                // Read the replacement checkpoint before fetching the full data, so intervening writes can be replayed.
                summary = try? await pairSpace.fetchZoneChanges(in: context, since: nil)
            }
        }
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }

        let isForeground = UIApplication.shared.applicationState == .active
        let hasAssetChanges = summary?.hasAssetChanges == true
        let historyPreviouslyFailed: Bool = if case .failed = historySyncState { true } else { false }
        let needsHistory = context == nil || needsFullSync || summary?.hasJournalChanges == true
            || hasPendingCycleShareWithdrawal
            || (isForegroundPoll && (historyPreviouslyFailed || sharesOwnCycle || hasSharedPartnerCycle))
        let recordNames = summary?.changedLocationRecordNames ?? []
        let now = Date.now
        let changedPeerDays = CloudKitLocationSync.matchingUTCDayKeys(
            forRecordNames: recordNames, config: config, role: config.localRole.opposite, now: now
        )
        let changedOwnDays = CloudKitLocationSync.matchingUTCDayKeys(
            forRecordNames: recordNames, config: config, role: config.localRole, now: now
        )
        let needsLocation = context == nil || needsFullSync || !changedPeerDays.isEmpty || !changedOwnDays.isEmpty
            || pendingPushLocationSync
        let locationEnabled = locationMonitor.isEnabled && isAutoRecordingEnabled
        let scopeKey = CloudKitLocationSync.storageScopeKey(for: context, config: config)
        if needsLocation && locationEnabled {
            pendingPushLocationSync = true
            pendingPushPeerDays.formUnion(changedPeerDays)
            let retentionDays = LocationDayKey.recentUTCDayKeys(endingAt: now, days: LocationTimelineStore.retentionDays)
            pendingPushPeerDays.formIntersection(retentionDays)
            if needsFullSync {
                pendingPushPeerDays = Set(retentionDays)
            }
            pendingPushLocationRevision += 1
            if context != nil { pendingPushLocationScopeKey = scopeKey }
            var pending: [String: Any] = ["peerDays": pendingPushPeerDays.sorted()]
            pending["scopeKey"] = pendingPushLocationScopeKey
            userDefaults.set(pending, forKey: Self.pendingPushLocationKey(for: config))
        }

        var history: HistorySyncOutcome?
        if needsHistory {
            // A sync started while the metadata was loading may have fetched an earlier journal.
            while !Task.isCancelled, let current = historySyncTask { _ = await current.value }
            guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
            history = await syncSharedHistoryNow(allowAssetSync: isForeground)
        }
        guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
        if isForeground && (hasAssetChanges || (needsFullSync && context != nil)) {
            lastMissingAssetRequestAt.removeAll()
            scheduleAssetSync(delay: .milliseconds(200))
        }
        let expectedHistoryBackend: SyncStorageBackend = switch context?.scope {
        case .privateDB: .privateZone
        case .sharedDB: .sharedZone
        case nil: .publicFallback
        }
        let historySucceeded = !needsHistory || (history?.succeeded == true && history?.backend == expectedHistoryBackend)

        var location: LocationSyncOutcome?
        var locationAttempted = false
        if needsLocation && locationEnabled {
            while !Task.isCancelled, let current = locationSyncTask { _ = await current.value }
            guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
            if locationMonitor.isEnabled, isAutoRecordingEnabled,
               Date.now.timeIntervalSince(lastPushLocationSyncAt) >= Self.pushLocationSyncCooldownSeconds {
                locationAttempted = true
                if context == nil {
                    location = await syncLocationNow(requestFreshFix: false, mode: .incremental, extraPeerDays: pendingPushPeerDays)
                } else {
                    location = await syncLocationAndDrainPending(
                        mode: needsFullSync ? .full : .incremental, extraPeerDays: changedPeerDays
                    )
                }
                guard !Task.isCancelled, isPairActive(config, generation: generation) else { return .failed }
                if let completedScope = location?.storageScopeKey, context == nil || completedScope == scopeKey {
                    lastPushLocationSyncAt = .now
                    if context == nil, pendingPushLocationScopeKey == nil || pendingPushLocationScopeKey == completedScope {
                        clearPendingPushLocation(for: config)
                    }
                }
            }
        }
        let locationSucceeded = context == nil ? location?.storageScopeKey != nil : location?.storageScopeKey == scopeKey
        if let context, let summary, !summary.tokenExpired, historySucceeded,
           !needsLocation || !locationEnabled || locationSucceeded,
           CloudKitLocationSync.storageScopeKey(for: activePairSpaceContext, config: config) == scopeKey {
            CloudKitPairSpace.saveZoneChangeToken(summary.serverChangeToken, for: config, context: context)
        }
        if history?.didApplyRemoteChanges == true || location?.didApplyRemoteChanges == true || (isForeground && hasAssetChanges) {
            return .newData
        }
        if !historySucceeded || (locationAttempted && !locationSucceeded) { return .failed }
        return .noData
    }

    private func syncLocationAndDrainPending(
        requestFreshFix: Bool = false, mode: LocationSyncMode, extraPeerDays: Set<String> = []
    ) async -> LocationSyncOutcome? {
        guard let config = snapshot.pairConfiguration else { return nil }
        let generation = pairGeneration
        let stateGeneration = locationSyncStateGeneration
        if pendingPushLocationSync {
            // A pass already in flight may have read a requested day before the push arrived.
            while !Task.isCancelled, let current = locationSyncTask { _ = await current.value }
        }
        guard !Task.isCancelled, isPairActive(config, generation: generation),
              stateGeneration == locationSyncStateGeneration else { return nil }
        let revision = pendingPushLocationRevision
        let requiredScope = pendingPushLocationScopeKey
        let outcome = await syncLocationNow(
            requestFreshFix: requestFreshFix, mode: mode, extraPeerDays: pendingPushPeerDays.union(extraPeerDays)
        )
        if !Task.isCancelled, pendingPushLocationSync, pendingPushLocationRevision == revision,
           let completedScope = outcome?.storageScopeKey, requiredScope == nil || requiredScope == completedScope {
            clearPendingPushLocation(for: config)
        }
        return outcome
    }

    private static func pendingPushLocationKey(for config: PairConfiguration) -> String {
        "ourhours.pendingPushLocation.\(CloudKitLocationSync.storageScopeKey(for: nil, config: config))"
    }

    private func restorePendingPushLocation(for config: PairConfiguration) {
        guard let pending = userDefaults.dictionary(forKey: Self.pendingPushLocationKey(for: config)) else { return }
        pendingPushLocationSync = true
        pendingPushPeerDays = Set(pending["peerDays"] as? [String] ?? [])
        pendingPushLocationScopeKey = pending["scopeKey"] as? String
        pendingPushLocationRevision += 1
    }

    private func clearPendingPushLocation(for config: PairConfiguration?) {
        pendingPushLocationSync = false
        pendingPushPeerDays.removeAll()
        pendingPushLocationScopeKey = nil
        pendingPushLocationRevision += 1
        if let config { userDefaults.removeObject(forKey: Self.pendingPushLocationKey(for: config)) }
    }

    func handleProtectedDataAvailable() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        let previousPair = snapshot.pairConfiguration
        engine.reloadConfigurationIfNeeded()
        snapshot = engine.currentSnapshot()
        if let pair = snapshot.pairConfiguration {
            if previousPair == nil { restorePendingPushLocation(for: pair) }
            do { try photoLibraryStore.adoptLocalMedia(into: pair.pairID.uuidString) }
            catch { journalError = error.localizedDescription }
            if let loadedJournal = try? journalStore.prepareForPairTransition(from: nil, to: pair.pairID) {
                journal = loadedJournal
            }
            if let cachedPeer = try? peerSyncStore.load(), cachedPeer.pairID == pair.pairID {
                peerSessions = cachedPeer.sessions
            }
        }
        resumeMediaImports()
        if let loadedLocation = try? locationStore.load() {
            locationMatchedSessions = loadedLocation.matchedSessions
        }
        locationMonitor.startIfAuthorized()
        Task { await plusManager.refreshEntitlements() }
        if UIApplication.shared.applicationState != .background, snapshot.isPaired {
            scheduleHistorySync(delay: .seconds(1))
            if locationMonitor.isEnabled && isAutoRecordingEnabled {
                scheduleLocationSync(delay: .seconds(1))
            }
        }
    }

    func handleBackgroundAppRefresh() async -> Bool {
        hasHandledForegroundOrLocationWake = true
        #if DEBUG
        if isSandboxDemo { return false }
        #endif
        await plusManager.refreshEntitlements()
        guard !Task.isCancelled, snapshot.isPaired else { return false }
        var locationSucceeded = true
        if isAutoRecordingEnabled {
            engine.handleBackgroundWake(source: "bgAppRefresh")
            if locationMonitor.isEnabled {
                locationSucceeded = await syncLocationAndDrainPending(mode: .incremental)?.storageScopeKey != nil
            }
        }
        guard !Task.isCancelled else { return false }
        let history = await syncSharedHistoryNow(allowAssetSync: false)
        return !Task.isCancelled && locationSucceeded && history?.succeeded == true
    }

    func handleBackgroundProcessing() async -> Bool {
        hasHandledForegroundOrLocationWake = true
        #if DEBUG
        if isSandboxDemo { return false }
        #endif
        await plusManager.refreshEntitlements()
        processingMedia = true
        defer {
            processingMedia = false
            if Task.isCancelled && continuedUploadTask == nil { expireMediaWorkIfBackground() }
        }
        if hasPendingMediaImports {
            resumeMediaImports()
            wakeUploadConsumer()
            if let importTask { await waitForSharedTask(importTask) }
            guard !Task.isCancelled else { return false }
            if !snapshot.isPaired { return !hasPendingMediaImports }
        }
        guard !Task.isCancelled, snapshot.isPaired else { return false }
        let uploadsPending = hasPendingMediaUploads
        if uploadsPending {
            await syncEncryptedAssetsIfNeeded(allowBackground: true)
            guard !Task.isCancelled else { return false }
        }
        var locationSucceeded = true
        if isAutoRecordingEnabled && locationMonitor.isEnabled {
            locationSucceeded = await syncLocationAndDrainPending(mode: .full)?.storageScopeKey != nil
        }
        guard !Task.isCancelled else { return false }
        let history = await syncSharedHistoryNow(allowAssetSync: false)
        guard !Task.isCancelled, locationSucceeded, history?.succeeded == true else { return false }
        if !uploadsPending { await syncEncryptedAssetsIfNeeded(allowBackground: true) }
        return !Task.isCancelled && !hasPendingMediaImports && !hasPendingMediaUploads
    }

    func handleAcceptedExternalShare(_ metadata: CKShare.Metadata) {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard let config = snapshot.pairConfiguration else {
            pendingExternalShareMetadata = metadata
            return
        }
        guard metadata.share.recordID.zoneID.zoneName == PairSpaceCrypto.zoneName(for: config) else { return }
        let generation = pairGeneration
        Task { [weak self] in
            guard let self else { return }
            while let setup = pairSpaceSetupTask, generation == pairGeneration {
                _ = await setup.value
            }
            guard generation == pairGeneration else { return }
            guard await resolvePairSpace(config: config, metadata: metadata) != nil,
                  isPairActive(config, generation: generation) else { return }
            _ = await handleRemoteCloudKitPush()
        }
    }

    private func handleCapturedVisit(_ visit: LocationVisitRecord, arrivalUnknown: Bool) {
        guard let config = snapshot.pairConfiguration, isAutoRecordingEnabled else { return }
        locationInputRevision += 1
        _ = try? locationStore.recordVisit(visit, role: config.localRole, arrivalUnknown: arrivalUnknown, now: .now)
        guard UIApplication.shared.applicationState == .active else { return }
        if let matched = try? locationStore.recomputeMatches(pairID: config.pairID, now: .now) {
            locationMatchedSessions = matched.matchedSessions
        }
        scheduleLocationSync(delay: .seconds(2), mode: .incremental)
    }

    private func handleCapturedPoint(_ point: LocationPointSample) {
        guard let config = snapshot.pairConfiguration, isAutoRecordingEnabled else { return }
        locationInputRevision += 1
        _ = try? locationStore.recordPoint(point, role: config.localRole, now: .now)
        guard UIApplication.shared.applicationState == .active else { return }
        if let matched = try? locationStore.recomputeMatches(pairID: config.pairID, now: .now) {
            locationMatchedSessions = matched.matchedSessions
        }
        scheduleLocationSync(delay: .seconds(2), mode: .incremental)
    }

    private func endScheduledBgTask(
        _ keyPath: ReferenceWritableKeyPath<AppModel, UIBackgroundTaskIdentifier>,
        matching expectedID: UIBackgroundTaskIdentifier? = nil
    ) {
        let current = self[keyPath: keyPath]
        guard current != .invalid else { return }
        if let expectedID, current != expectedID { return }
        self[keyPath: keyPath] = .invalid
        UIApplication.shared.endBackgroundTask(current)
    }

    private func scheduleLocationSync(delay: Duration, mode: LocationSyncMode = .incremental) {
        scheduledSyncTask?.cancel()
        endScheduledBgTask(\.pendingLocationSyncBgTaskID)
        let effectiveDelay = delay
        var bgID = UIBackgroundTaskIdentifier.invalid
        bgID = UIApplication.shared.beginBackgroundTask(withName: "OurHoursLocationSyncSchedule") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, pendingLocationSyncBgTaskID == bgID else { return }
                scheduledSyncTask?.cancel()
                endScheduledBgTask(\.pendingLocationSyncBgTaskID, matching: bgID)
            }
        }
        pendingLocationSyncBgTaskID = bgID
        let assignedID = bgID
        scheduledSyncTask = Task { [weak self] in
            defer {
                self?.endScheduledBgTask(\.pendingLocationSyncBgTaskID, matching: assignedID)
            }
            do {
                try await Task.sleep(for: effectiveDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            scheduledSyncTask = nil
            await syncLocationNow(requestFreshFix: false, mode: mode)
        }
    }

    private func scheduleHistorySync(delay: Duration, allowAssetSync: Bool = true) {
        scheduledHistorySyncTask?.cancel()
        endScheduledBgTask(\.pendingHistorySyncBgTaskID)
        let effectiveDelay = UIApplication.shared.applicationState == .background ? .milliseconds(250) : delay
        var bgID = UIBackgroundTaskIdentifier.invalid
        bgID = UIApplication.shared.beginBackgroundTask(withName: "OurHoursHistorySyncSchedule") { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduledHistorySyncTask?.cancel()
                self?.endScheduledBgTask(\.pendingHistorySyncBgTaskID, matching: bgID)
            }
        }
        pendingHistorySyncBgTaskID = bgID
        let assignedID = bgID
        scheduledHistorySyncTask = Task { [weak self] in
            defer {
                self?.endScheduledBgTask(\.pendingHistorySyncBgTaskID, matching: assignedID)
            }
            do {
                try await Task.sleep(for: effectiveDelay)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            scheduledHistorySyncTask = nil
            await syncSharedHistoryNow(allowAssetSync: allowAssetSync)
        }
    }

    private func scheduleAssetSync(delay: Duration = .seconds(1)) {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard snapshot.isPaired, UIApplication.shared.applicationState == .active else { return }
        if assetSyncTask != nil {
            pendingAssetSyncRequested = true
            return
        }
        scheduledAssetSyncTask?.cancel()
        scheduledAssetSyncTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.syncEncryptedAssetsIfNeeded()
        }
    }

    private func deleteRemoteAssetBestEffort(kind: PairAssetKind, id: UUID) {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard let config = snapshot.pairConfiguration else { return }
        let token = "\(kind.rawValue):\(id.uuidString)"
        let pendingDeletes = pendingRemoteDeletes(for: config)
        pendingDeletes.insert(token)
        activeCheckpoint?.remove(token)
        guard let context = activePairSpaceContext else { return }
        let generation = pairGeneration
        Task { [weak self, pairSpace] in
            do {
                try await pairSpace.deleteEncryptedAsset(kind: kind, assetID: id, config: config, context: context)
                await MainActor.run {
                    guard let self, self.isPairActive(config, generation: generation) else { return }
                    pendingDeletes.remove(token)
                }
            } catch {
                // Remains queued in pendingDeletes and will be retried on the next asset sync pass.
            }
        }
    }

    func syncEncryptedAssetsIfNeeded(allowBackground: Bool = false) async {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        guard !Task.isCancelled, allowBackground || UIApplication.shared.applicationState == .active,
              let config = snapshot.pairConfiguration else { return }
        let waiter = UUID()
        assetSyncWaiters[waiter] = allowBackground
        if let assetSyncTask {
            pendingAssetSyncRequested = true
            await waitForAssetSync(assetSyncTask, waiter: waiter)
            return
        }
        let generation = pairGeneration
        let task = Task { [weak self] in
            guard let self else { return }
            repeat {
                pendingAssetSyncRequested = false
                await performAssetSync(config: config, generation: generation, startedInBackground: allowBackground)
            } while pendingAssetSyncRequested
                && !Task.isCancelled
                && isPairActive(config, generation: generation)
                && canRunAssetSync(startedInBackground: allowBackground)
            if generation == pairGeneration {
                assetSyncWaiters.removeAll()
                assetSyncTask = nil
                if importTask == nil && continuedUploadTask == nil && !transfer.isEmpty { resetTransfer() }
            }
        }
        assetSyncTask = task
        await waitForAssetSync(task, waiter: waiter)
    }

    private func waitForAssetSync(_ task: Task<Void, Never>, waiter: UUID) async {
        await waitForSharedTask(task)
        assetSyncWaiters[waiter] = nil
        if Task.isCancelled, assetSyncTask == task, assetSyncWaiters.isEmpty,
           UIApplication.shared.applicationState != .active {
            task.cancel()
        }
    }

    private func wakeUploadConsumer() {
        guard snapshot.isPaired else { return }
        if let uploadWake { uploadWake.notify(); return }
        if assetSyncTask != nil { pendingAssetSyncRequested = true; return }
        let background = continuedUploadTask != nil || processingMedia
        guard background || UIApplication.shared.applicationState == .active else { return }
        scheduledAssetSyncTask?.cancel()
        scheduledAssetSyncTask = Task { [weak self] in
            await self?.syncEncryptedAssetsIfNeeded(allowBackground: background)
        }
    }

    private func resetTransfer() {
        progressDismissal?.cancel()
        progressDismissal = nil
        transfer.reset()
        assetUploadProgress = nil
    }

    private func publishTransfer(finished: Bool = false) {
        guard !transfer.isEmpty else { return }
        progressDismissal?.cancel()
        assetUploadProgress = transfer.progress(importing: mediaImportProgress != nil, paired: snapshot.isPaired, finished: finished)
        updateContinuedProgress()
    }

    private func completeTransfer() {
        guard !transfer.isEmpty else { return }
        publishTransfer(finished: true)
        transfer.reset()
        progressDismissal = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.assetUploadProgress = nil
        }
    }

    private func updateContinuedProgress() {
        guard let task = continuedUploadTask else { return }
        let progress = assetUploadProgress
        task.progress.totalUnitCount = 1000
        task.progress.completedUnitCount = max(task.progress.completedUnitCount, Int64((progress?.overallFraction ?? 0) * 1000))
        task.updateTitle(OHText("思い出の取り込みと送信", "匯入並傳送回憶"),
                         subtitle: progress?.detailText ?? OHText("残りの項目を確認中", "正在檢查剩餘項目"))
    }

    // Cancelling a subscriber ends its wait immediately. The owner controls the transfer.
    private func waitForSharedTask(_ task: Task<Void, Never>) async {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let observer = Task { await task.value; continuation.finish() }
        for await _ in stream {}
        observer.cancel()
    }

    private func expireMediaWorkIfBackground() {
        guard UIApplication.shared.applicationState != .active else { return }
        scheduledAssetSyncTask?.cancel()
        importTask?.cancel()
        uploadWake?.finish()
        assetSyncTask?.cancel()
        if !transfer.isEmpty { resetTransfer() }
    }

    func processContinuedMedia() async -> Bool {
        defer { if Task.isCancelled && !processingMedia { expireMediaWorkIfBackground() } }
        let scope = mediaScope
        updateContinuedProgress()
        var retryDelay = 2
        while !Task.isCancelled && scope == mediaScope {
            resumeMediaImports()
            wakeUploadConsumer()
            if let importTask { await waitForSharedTask(importTask) }
            guard !Task.isCancelled, scope == mediaScope else { return false }
            if let task = assetSyncTask { await waitForSharedTask(task) }
            else if hasPendingMediaUploads { await syncEncryptedAssetsIfNeeded(allowBackground: true) }
            guard !Task.isCancelled, scope == mediaScope else { return false }
            if (try? photoLibraryStore.read(scope).queue.isEmpty) == true && !hasPendingMediaUploads {
                completeTransfer()
                return true
            }
            continuedUploadTask?.updateTitle(OHText("思い出の取り込みと送信", "匯入並傳送回憶"), subtitle: OHText("未完了の項目を再試行します", "將重試未完成的項目"))
            do { try await Task.sleep(for: .seconds(retryDelay)) } catch { return false }
            retryDelay = min(60, retryDelay * 2)
        }
        return false
    }

    var hasPendingMediaImports: Bool {
        (try? photoLibraryStore.read(mediaScope).queue.isEmpty) == false
    }

    var hasPendingMediaUploads: Bool {
        guard let config = snapshot.pairConfiguration else { return false }
        let key = "ourhours.uploadedAssets." + PairSpaceCrypto.zoneName(for: config)
        if activeCheckpoint?.key != key { activeCheckpoint = UploadCheckpoint(defaults: userDefaults, key: key) }
        guard let uploaded = activeCheckpoint else { return false }
        func pending(_ kind: PairAssetKind, id: UUID) -> Bool {
            !uploaded.contains("\(kind.rawValue):\(id.uuidString)") && assetStore.exists(kind: kind, id: id)
        }
        for id in [localAvatarAssetID, journal.profile(for: config.localRole)?.avatarAssetID].compactMap({ $0 }) {
            if pending(.avatar, id: id) { return true }
        }
        return journal.dayPhotos.contains { photo in
            guard (photo.pairID == nil || photo.pairID == config.pairID), photo.authorRole != config.localRole.opposite else { return false }
            if photo.mediaKind == .photo { return pending(.dayPhoto, id: photo.id) }
            return pending(.dayVideo, id: photo.id) || (photo.thumbnailAssetID.map { pending(.dayPhoto, id: $0) } ?? false)
        }
    }

    private func canRunAssetSync(startedInBackground: Bool) -> Bool {
        UIApplication.shared.applicationState == .active || continuedUploadTask != nil
            || assetSyncWaiters.values.contains(true) || (startedInBackground && !assetSyncWaiters.isEmpty)
    }

    private func performAssetSync(config: PairConfiguration, generation: Int, startedInBackground: Bool) async {
        func canTransferAssets() -> Bool {
            !Task.isCancelled && isPairActive(config, generation: generation)
                && canRunAssetSync(startedInBackground: startedInBackground)
        }
        guard canTransferAssets(),
              let context = await ensurePairSpaceReady(),
              canTransferAssets() else { return }

        defer {
            if isPairActive(config, generation: generation) {
                uploadWake?.finish()
                uploadWake = nil
                assetDownloadProgress = nil
                uploadingMediaIDs = []
            }
        }

        let checkpoint = uploadCheckpoint(context)
        let pendingDeletes = pendingRemoteDeletes(for: config)

        let queuedDeletes = pendingDeletes.allTokens()
        for token in queuedDeletes {
            guard canTransferAssets() else { return }
            let parts = token.split(separator: ":", maxSplits: 1)
            guard parts.count == 2,
                  let kind = PairAssetKind(rawValue: String(parts[0])),
                  let assetID = UUID(uuidString: String(parts[1])) else {
                pendingDeletes.remove(token)
                continue
            }
            if referencesAsset(kind, assetID) {
                pendingDeletes.remove(token)
                continue
            }
            do {
                try await pairSpace.deleteEncryptedAsset(kind: kind, assetID: assetID, config: config, context: context)
                pendingDeletes.remove(token)
                checkpoint.remove(token)
            } catch {
                if Task.isCancelled { return }
            }
        }

        struct Upload: Sendable {
            let item: CloudKitPairSpace.AssetUpload
            let mediaID: UUID?
        }
        let signal = UploadWake()
        uploadWake = signal
        var attempted = Set<String>()
        var pending: [Upload] = []
        var active: [String: UUID] = [:]
        var photoBatches = 0
        var videos = 0
        var waiting = false
        await withTaskGroup(of: [Upload]?.self) { group in
            while canTransferAssets() {
                if signal.takePending() {
                    @MainActor func enqueue(_ kind: PairAssetKind, _ id: UUID?, mediaID: UUID? = nil) {
                        guard let id else { return }
                        let token = "\(kind.rawValue):\(id)"
                        guard !attempted.contains(token), !checkpoint.contains(token), !pendingDeletes.contains(token),
                              assetStore.exists(kind: kind, id: id) else { return }
                        attempted.insert(token)
                        transfer.reserve(token)
                        let item = CloudKitPairSpace.AssetUpload(kind: kind, id: id, file: assetStore.fileURL(kind: kind, id: id),
                            thumbnail: kind == .dayPhoto ? assetStore.thumbnailURL(id) : nil)
                        pending.append(Upload(item: item, mediaID: mediaID))
                        active[token] = mediaID
                    }
                    enqueue(.avatar, localAvatarAssetID)
                    enqueue(.avatar, journal.profile(for: config.localRole)?.avatarAssetID)
                    for photo in journal.dayPhotos where (photo.pairID == nil || photo.pairID == config.pairID) && photo.authorRole != config.localRole.opposite {
                        if photo.mediaKind == .video {
                            enqueue(.dayPhoto, photo.thumbnailAssetID, mediaID: photo.id)
                            enqueue(.dayVideo, photo.id, mediaID: photo.id)
                        } else { enqueue(.dayPhoto, photo.id, mediaID: photo.id) }
                    }
                    uploadingMediaIDs = Set(active.values)
                    publishTransfer()
                }
                pending.removeAll { pendingDeletes.contains($0.item.token) || !referencesAsset($0.item.kind, $0.item.id) }
                for movie in [false, true] {
                    while movie ? videos < 1 : photoBatches < 2 {
                        let batch = Array(pending.lazy.filter { ($0.item.kind == .dayVideo) == movie }.prefix(movie ? 1 : 12))
                        guard let first = batch.first else { break }
                        let tokens = Set(batch.map { $0.item.token })
                        pending.removeAll { tokens.contains($0.item.token) }
                        if movie { videos += 1 } else { photoBatches += 1 }
                        let interactive = UIApplication.shared.applicationState == .active || continuedUploadTask != nil
                        let pins = batch.map { assetStore.pin($0.item.kind, $0.item.id) }
                        group.addTask { [pairSpace, weak self] in
                            defer { withExtendedLifetime(pins) {} }
                            try? await pairSpace.saveEncryptedAssetsBatch(batch.map(\.item), config: config, context: context,
                                interactive: interactive, onVideoProgress: { [weak self] fraction in
                                    Task { @MainActor in
                                        guard let self, self.isPairActive(config, generation: generation),
                                              !checkpoint.contains(first.item.token) else { return }
                                        self.transfer.update(first.item.token, min(0.99, fraction))
                                        self.publishTransfer()
                                    }
                                }) { [weak self] token in
                                    guard !pendingDeletes.contains(token) else { return }
                                    checkpoint.insert(token)
                                    Task { @MainActor in
                                        guard let self, self.isPairActive(config, generation: generation),
                                              self.uploadWake != nil, !pendingDeletes.contains(token) else { return }
                                        self.transfer.update(token, 1)
                                        self.publishTransfer()
                                    }
                                }
                            return batch
                        }
                    }
                }
                // Keep listening even if a new import starts during an upload-only pass.
                guard importTask != nil || videos + photoBatches > 0 else { break }
                if !waiting {
                    waiting = true
                    group.addTask {
                        await signal.wait()
                        return nil
                    }
                }
                guard let result = await group.next(), canTransferAssets() else { break }
                guard let batch = result else { waiting = false; continue }
                if batch.first?.item.kind == .dayVideo { videos -= 1 } else { photoBatches -= 1 }
                for upload in batch {
                    let item = upload.item
                    active[item.token] = nil
                    if pendingDeletes.contains(item.token) || !referencesAsset(item.kind, item.id) {
                        checkpoint.remove(item.token)
                        deleteRemoteAssetBestEffort(kind: item.kind, id: item.id)
                    } else if checkpoint.contains(item.token) {
                        assetStore.markSynced(item.kind, item.id)
                        transfer.update(item.token, 1)
                    }
                }
                uploadingMediaIDs = Set(active.values)
                publishTransfer()
            }
            if generation == pairGeneration { uploadWake = nil }
            signal.finish()
            group.cancelAll()
        }
        guard canTransferAssets() else { return }
        uploadWake = nil
        uploadingMediaIDs = []
        if importTask == nil && !hasPendingMediaImports && !hasPendingMediaUploads { completeTransfer() }
        scheduleMediaTrim()

        if continuedUploadTask != nil { return }
        let photos = journal.dayPhotos.filter { $0.pairID == nil || $0.pairID == config.pairID }
            .sorted { ($0.capturedAt ?? $0.createdAt) > ($1.capturedAt ?? $1.createdAt) }
        var seen = Set<UUID>()
        let ids = photos.compactMap { $0.mediaKind == .video ? $0.thumbnailAssetID : $0.id }
            .filter { seen.insert($0).inserted && assetStore.needsAutomaticDownload(.dayPhoto, $0) }
        let missing = ids.filter { !assetStore.hasThumbnail($0) }
        let avatars = Set([journal.profile(for: config.localRole.opposite)?.avatarAssetID,
                           journal.profile(for: config.localRole)?.avatarAssetID, localAvatarAssetID].compactMap { $0 })
            .filter { !assetStore.exists(kind: .avatar, id: $0) }
        let receiveTotal = missing.count + ids.count + avatars.count
        var received = 0
        func receiving(_ count: Int) {
            let detail = OHText("iCloudから受信中（\(count)/\(receiveTotal)）", "正在從 iCloud 下載（\(count)/\(receiveTotal)）")
            assetDownloadProgress = .init(phase: .downloading, completedCount: count, totalCount: receiveTotal, currentItemFraction: 0, detailText: detail)
        }
        var legacy: [UUID] = []
        var hadTransientFailure = false
        var thumbnailOffset = 0
        while thumbnailOffset < missing.count {
            guard canTransferAssets(), !pendingAssetSyncRequested || importTask == nil else { return }
            let end = min(thumbnailOffset + (thumbnailOffset == 0 ? 16 : 32), missing.count)
            receiving(thumbnailOffset)
            let batch = Array(missing[thumbnailOffset..<end])
            thumbnailOffset = end
            guard let stream = try? await pairSpace.fetchAssets(batch, kind: .dayPhoto, thumbnails: true,
                urgent: true, config: config, context: context) else {
                hadTransientFailure = true
                continue
            }
            for await outcome in stream {
                guard canTransferAssets() else { return }
                switch outcome {
                case .data(let id, let data):
                    guard referencesAsset(.dayPhoto, id), !assetStore.exists(kind: .dayPhoto, id: id) else { continue }
                    do {
                        try assetStore.saveThumbnail(data, id: id, synced: true)
                        invalidateImage(id)
                        publishAssetChange()
                    } catch { journalError = error.localizedDescription }
                case .legacyMissingThumbnail(let id), .decryptionFailed(let id):
                    guard referencesAsset(.dayPhoto, id), !assetStore.exists(kind: .dayPhoto, id: id) else { continue }
                    legacy.append(id)
                case .transientFailure:
                    hadTransientFailure = true
                }
            }
        }
        received = missing.count
        let legacySet = Set(legacy)
        let originals = legacy + ids.filter { !legacySet.contains($0) && assetStore.hasThumbnail($0) }
        for (kind, targets) in [(PairAssetKind.avatar, Array(avatars)), (.dayPhoto, originals)] {
            for start in stride(from: 0, to: targets.count, by: 8) {
                guard canTransferAssets(), !pendingAssetSyncRequested || importTask == nil else { return }
                let batch = targets[start..<min(start + 8, targets.count)].filter { !assetStore.wasEvicted(kind, $0) }
                receiving(received)
                let batchFailed = await downloadOriginals(batch, kind: kind, urgent: kind == .avatar || start < legacy.count,
                                                          config: config, context: context, generation: generation)
                if batchFailed { hadTransientFailure = true }
                received += batch.filter { assetStore.exists(kind: kind, id: $0) }.count
                receiving(received)
            }
        }
        if receiveTotal > 0 { scheduleMediaTrim() }
        if hadTransientFailure, UIApplication.shared.applicationState == .active,
           Date.now.timeIntervalSince(lastTransientDownloadRetryAt) >= 15 {
            lastTransientDownloadRetryAt = .now
            scheduleAssetSync(delay: .seconds(5))
        }
    }

    private func referencesAsset(_ kind: PairAssetKind, _ id: UUID) -> Bool {
        if kind == .avatar {
            guard let role = snapshot.pairConfiguration?.localRole else { return false }
            return [localAvatarAssetID, journal.profile(for: role)?.avatarAssetID,
                    journal.profile(for: role.opposite)?.avatarAssetID].contains(id)
        }
        if let item = mediaAttachment(id: id) { return (item.mediaKind == .video) == (kind == .dayVideo) }
        return kind == .dayPhoto && journal.dayPhotos.contains {
            $0.thumbnailAssetID == id && ($0.pairID == nil || $0.pairID == snapshot.pairConfiguration?.pairID)
        }
    }

    @discardableResult
    private func downloadOriginals(_ ids: [UUID], kind: PairAssetKind, urgent: Bool,
                                   config: PairConfiguration, context: PairSpaceContext, generation: Int) async -> Bool {
        func key(_ id: UUID) -> String { "\(generation):\(kind.rawValue):\(id)" }
        var toFetch: [UUID] = []
        var keysToWait: [String] = []
        for id in ids {
            if assetStore.exists(kind: kind, id: id) { continue }
            let slotKey = key(id)
            if let existing = fullDownloads[slotKey] {
                keysToWait.append(slotKey)
                // If an urgent request hits a background utility batch, start an independent urgent fetch for this ID.
                if urgent && !existing.hasUrgentTask {
                    existing.hasUrgentTask = true
                    toFetch.append(id)
                }
            } else {
                let slot = AssetDownloadSlot(hasUrgentTask: urgent)
                fullDownloads[slotKey] = slot
                keysToWait.append(slotKey)
                toFetch.append(id)
            }
        }

        if !toFetch.isEmpty {
            for id in toFetch {
                fullDownloads[key(id)]?.activeTaskCount += 1
            }
            let fetchIDs = toFetch
            let task = Task(priority: urgent ? .userInitiated : .utility) { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    for id in fetchIDs {
                        let slotKey = key(id)
                        if let slot = self.fullDownloads[slotKey] {
                            slot.activeTaskCount -= 1
                            if slot.activeTaskCount <= 0 {
                                self.fullDownloads[slotKey] = nil
                                slot.finishAll()
                            }
                        }
                    }
                }
                guard self.isPairActive(config, generation: generation),
                      let stream = try? await self.pairSpace.fetchAssets(fetchIDs, kind: kind, thumbnails: false,
                          urgent: urgent, config: config, context: context) else {
                    for id in fetchIDs { self.fullDownloads[key(id)]?.hadTransientFailure = true }
                    return
                }
                for await outcome in stream {
                    guard !Task.isCancelled, self.isPairActive(config, generation: generation) else { return }
                    switch outcome {
                    case .data(let id, let data):
                        guard self.referencesAsset(kind, id) else { continue }
                        do {
                            try self.assetStore.saveData(data, kind: kind, id: id)
                            let token = "\(kind.rawValue):\(id.uuidString)"
                            self.uploadCheckpoint(context).insert(token)
                            self.assetStore.markSynced(kind, id)
                            self.lastMissingAssetRequestAt[token] = nil
                            if kind == .dayPhoto {
                                self.assetStore.deleteThumbnail(id)
                                self.invalidateImage(id)
                            }
                            self.publishAssetChange(immediate: urgent && fetchIDs.count == 1)
                            let slotKey = key(id)
                            if let slot = self.fullDownloads.removeValue(forKey: slotKey) {
                                slot.finishAll()
                            }
                        } catch {
                            self.journalError = error.localizedDescription
                        }
                    case .transientFailure(let id):
                        self.fullDownloads[key(id)]?.hadTransientFailure = true
                    case .legacyMissingThumbnail, .decryptionFailed:
                        break
                    }
                }
            }
            for id in fetchIDs {
                fullDownloads[key(id)]?.tasks.append(task)
            }
        }

        var hadTransientFailure = false
        for slotKey in keysToWait {
            if let slot = fullDownloads[slotKey] {
                let waiterID = UUID()
                await withTaskCancellationHandler {
                    await withCheckedContinuation { continuation in
                        if let activeSlot = fullDownloads[slotKey] {
                            activeSlot.waiters[waiterID] = continuation
                        } else {
                            continuation.resume()
                        }
                    }
                } onCancel: {
                    Task { @MainActor [weak self] in
                        guard let self, let activeSlot = self.fullDownloads[slotKey],
                              let cont = activeSlot.waiters.removeValue(forKey: waiterID) else { return }
                        cont.resume()
                    }
                }
                if slot.hadTransientFailure { hadTransientFailure = true }
            }
        }
        return hadTransientFailure
    }

    func export(_ format: LogExport.Format) -> LogExport {
        LogExport(engine: engine, format: format)
    }

    func diagnosticSummaryText() -> String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let buildVersion = info?["CFBundleVersion"] as? String ?? "1"
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
        #if DEBUG
        let buildType = "DEBUG"
        #else
        let buildType = "RELEASE"
        #endif
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let pairLine: String
        if let pair = snapshot.pairConfiguration {
            let shortID = String(pair.pairID.uuidString.prefix(8))
            pairLine = "Paired (id=\(shortID), role=\(pair.localRole.shortCode), epoch=\(pair.keyEpoch))"
        } else {
            pairLine = "Unpaired"
        }

        let unknownEndCount = snapshot.sessions.count(where: { $0.status == .unknownEnd })
        let activeCount = snapshot.sessions.count(where: { $0.status == .active })
        let pathText = (snapshot.activeSession?.connectionPath ?? snapshot.lastConnectionPath)?.rawValue ?? "none"
        let lastAuthText = snapshot.lastAuthDate.map { iso.string(from: $0) } ?? "none"
        let lastErrorText = snapshot.lastErrorMessage ?? "none"
        let cleanPairSpace = pairSpaceStatusText.replacingOccurrences(of: "\n", with: " / ")

        return [
            "OurHours Diagnostic Summary",
            "Generated: \(iso.string(from: .now))",
            "App: \(shortVersion) (\(buildVersion)) [\(buildType)]",
            "Bundle ID: \(bundleID)",
            "Pair: \(pairLine)",
            "AutoRecording: \(isAutoRecordingEnabled ? "ON" : "OFF")",
            "BLE: central=\(snapshot.centralState), peripheral=\(snapshot.peripheralState), scanning=\(snapshot.isScanning), advertising=\(snapshot.isAdvertising), activeLinks=\(snapshot.activeLinkCount), path=\(pathText), lastAuth=\(lastAuthText)",
            "BLE Sessions: total=\(snapshot.sessions.count), active=\(activeCount), unknownEnd=\(unknownEndCount)",
            "BLE LastError: \(lastErrorText)",
            "CloudKit PairSpace: \(cleanPairSpace)",
            "CloudKit HistorySync: \(historySyncStatusText) (peerSessions=\(syncedPeerSessionCount))",
            "Location: enabled=\(locationMonitor.isEnabled ? "ON" : "OFF"), status=\(locationMonitor.statusDescription)",
            "Location Sync: \(locationSyncStatusText) (matched=\(locationMatchedSessions.count))"
        ].joined(separator: "\n")
    }
}

private extension WidgetSharedSnapshot {
    func hasSameWidgetContent(as other: Self) -> Bool {
        // The active session can advance the monthly total on every BLE update.
        // Compare whole minutes because that's what the widget displays.
        Calendar.current.isDate(generatedAt, equalTo: other.generatedAt, toGranularity: .month)
            && isPaired == other.isPaired
            && isPlusActive == other.isPlusActive
            && partnerName == other.partnerName
            && isTogetherNow == other.isTogetherNow
            && activeSessionStartDate == other.activeSessionStartDate
            && daysTogether == other.daysTogether
            && (monthlySeconds / 60).rounded(.down) == (other.monthlySeconds / 60).rounded(.down)
            && monthlyMetDays == other.monthlyMetDays
            && lifetimeSeconds == other.lifetimeSeconds
            && localBubbleColorRaw == other.localBubbleColorRaw
            && partnerBubbleColorRaw == other.partnerBubbleColorRaw
            && nextPlan == other.nextPlan
            && calendarYear == other.calendarYear
            && calendarMonth == other.calendarMonth
            && monthlyCalendarDays == other.monthlyCalendarDays
            && mascotAppearanceKey == other.mascotAppearanceKey
    }
}

enum PairSetupError: LocalizedError {
    case saveFailed
    var errorDescription: String? { OHText("ペア情報を保存できませんでした。再度お試しください。", "無法儲存配對資訊，請再試一次。") }
}

struct LogExport: Transferable {
    enum Format: String, Sendable {
        case json = "OurHours.json"
        case sessions = "Sessions.csv"
        case events = "Events.csv"
    }

    let engine: OurHoursBLEEngine
    let format: Format

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { item in
            try item.writeFile()
        }
        .exportingCondition { $0.format == .json }
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            try item.writeFile()
        }
        .exportingCondition { $0.format != .json }
    }

    private func writeFile() throws -> SentTransferredFile {
        let data = switch format {
        case .json: engine.exportJSONData()
        case .sessions: engine.exportSessionsCSVData()
        case .events: engine.exportEventsCSVData()
        }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: format.rawValue)
        try data.write(to: file, options: .atomic)
        return SentTransferredFile(file)
    }
}

extension AppModel {
    var sharesOwnCycle: Bool {
        guard let pair = snapshot.pairConfiguration else { return false }
        return cycle.shares(with: pair.pairID)
    }

    func updateCycle(_ change: (inout CyclePreferences) -> Void) {
        var requestedWithdrawal = false
        var attemptedConsentDate: Date?
        do {
            var next = try CyclePreferences.load(in: journalStore.directory)
            let previousPair = next.sharingPairID
            change(&next)
            if !next.isTrackingEnabled { next.sharingPairID = nil }
            if next.sharingPairID != previousPair {
                let lastSlot = snapshot.pairConfiguration.flatMap { journal.roleCycles[$0.localRole.shortCode] }
                let lastDecision = max(next.consentUpdatedAt, lastSlot?.updatedAt ?? .distantPast)
                next.consentUpdatedAt = max(.now, lastDecision.addingTimeInterval(0.001))
                attemptedConsentDate = next.consentUpdatedAt
                requestedWithdrawal = previousPair != nil && next.sharingPairID == nil
            }
            if requestedWithdrawal, let pair = snapshot.pairConfiguration {
                // Record the pending withdrawal before disk writes so a failed save still retries.
                setWithdrawalPending(true, for: pair)
            }
            try next.save(in: journalStore.directory)
            if next.sharingPairID != previousPair, let pair = snapshot.pairConfiguration {
                setWithdrawalPending(next.sharingPairID == nil, for: pair)
            }
            cycleStoreAvailable = true
            cycle = next
            journalError = nil
            let prior = journal.roleCycles
            _ = reconcileCycleSharing()
            if hasPendingCycleShareWithdrawal {
                scheduleHistorySync(delay: .milliseconds(300))
            } else if prior != journal.roleCycles {
                scheduleHistorySyncIfPaired(priority: .immediate)
            }
            refreshCycleForecasts()
        } catch {
            if requestedWithdrawal, let pair = snapshot.pairConfiguration {
                setWithdrawalPending(true, for: pair)
                cycle.sharingPairID = nil
                if let attemptedConsentDate { cycle.consentUpdatedAt = attemptedConsentDate }
                if let updated = try? journalStore.setSharedCycle(
                    role: pair.localRole, pairID: pair.pairID, profile: nil,
                    after: cycle.consentUpdatedAt, consentUpdatedAt: cycle.consentUpdatedAt
                ) {
                    journal = updated
                    historyInputRevision += 1
                }
                scheduleHistorySync(delay: .milliseconds(300))
                refreshCycleForecasts()
            }
            journalError = error.localizedDescription
        }
    }

    private func withdrawalKey(_ pair: PairConfiguration) -> String {
        "ourhours.pendingCycleWithdrawal.\(pair.pairID).\(pair.localRole.shortCode)"
    }

    private func setWithdrawalPending(_ pending: Bool, for pair: PairConfiguration) {
        hasPendingCycleShareWithdrawal = pending
        userDefaults.set(pending, forKey: withdrawalKey(pair))
    }

    private func resetCycleConsent() throws {
        var prefs = try CyclePreferences.load(in: journalStore.directory)
        prefs.sharingPairID = nil
        prefs.consentUpdatedAt = max(.now, prefs.consentUpdatedAt.addingTimeInterval(0.001))
        try prefs.save(in: journalStore.directory)
        cycle = prefs
        if let previous = snapshot.pairConfiguration { setWithdrawalPending(false, for: previous) }
        CycleNotifications.update(own: prefs.selfNotificationsEnabled ? ownCycleForecast : nil, partner: nil)
    }

    private func reconcileCycleSharing() -> Bool {
        guard let pair = snapshot.pairConfiguration else { return true }
        do {
            let prefs = try CyclePreferences.load(in: journalStore.directory)
            if prefs != cycle {
                cycle = prefs
                refreshCycleForecasts()
            }
            cycleStoreAvailable = true
            let slot = try journalStore.load().roleCycles[pair.localRole.shortCode]
            let shared = prefs.shares(with: pair.pairID) ? prefs.profile : nil
            guard slot?.profile != shared || (slot == nil && hasPendingCycleShareWithdrawal)
                    || (shared != nil && slot?.pairID != pair.pairID) else { return true }
            if shared == nil { setWithdrawalPending(true, for: pair) }
            journal = try journalStore.setSharedCycle(role: pair.localRole, pairID: pair.pairID,
                                                      profile: shared, after: prefs.consentUpdatedAt,
                                                      consentUpdatedAt: prefs.consentUpdatedAt)
            historyInputRevision += 1
            return true
        } catch {
            if !sharesOwnCycle, journal.roleCycles[pair.localRole.shortCode]?.isSharingEnabled == true {
                setWithdrawalPending(true, for: pair)
            }
            journalError = error.localizedDescription
            return false
        }
    }

    func refreshCycleDay() {
        if !cycleStoreAvailable, let restored = try? CyclePreferences.load(in: journalStore.directory) {
            cycle = restored
            cycleStoreAvailable = true
            refreshCycleForecasts()
        }
        if cycleToday != CalendarDateValue(date: .now) { refreshCycleForecasts() }
    }

    private func refreshCycleForecasts() {
        let today = CalendarDateValue(date: .now)
        let changedDay = cycleToday != today
        cycleToday = today
        let own = cycle.isTrackingEnabled && cycle.hasAcknowledgedDisclaimer ? cycle.profile : nil
        if changedDay || own != cachedOwnCycle {
            cachedOwnCycle = own
            ownCycleForecast = own.map { CyclePredictor.forecast($0, today: today) }
        }
        let partner = snapshot.pairConfiguration.flatMap { pair in
            journal.roleCycles[pair.localRole.opposite.shortCode].flatMap { $0.pairID == pair.pairID ? $0.profile : nil }
        }
        if changedDay || partner != cachedPartnerCycle {
            cachedPartnerCycle = partner
            partnerCycleForecast = partner.map { CyclePredictor.forecast($0, today: today) }
        }
        updateCycleNotifications()
    }

    private func updateCycleNotifications() {
        #if DEBUG
        if isSandboxDemo { return }
        #endif
        CycleNotifications.update(own: cycle.selfNotificationsEnabled ? ownCycleForecast : nil,
                                  partner: cycle.partnerNotificationsEnabled ? partnerCycleForecast : nil)
    }

    func setCycleNotifications(_ enabled: Bool, partner: Bool) {
        updateCycle {
            if partner { $0.partnerNotificationsEnabled = enabled } else { $0.selfNotificationsEnabled = enabled }
        }
        guard enabled else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
            refreshNotificationAuthorizationStatus()
            updateCycleNotifications()
        }
    }
}

extension AppModel {
    var mediaScope: String { snapshot.pairConfiguration?.pairID.uuidString ?? "local" }

    func enqueueMedia(_ identifiers: [String], destination: MediaImportDestination,
                      onLimit: ((PlusPaywallTrigger) -> Void)? = nil) throws {
        var newIDs: [UUID] = []
        try photoLibraryStore.update(mediaScope) { state in
            for id in identifiers where !state.queue.contains(where: { $0.assetID == id && $0.destination == destination }) {
                let entry = MediaImportEntry(assetID: id, destination: destination)
                state.queue.append(entry)
                newIDs.append(entry.id)
            }
        }
        for id in newIDs { mediaLimitHandlers[id] = onLimit }
        if !newIDs.isEmpty { requestContinuedUpload?() }
        resumeMediaImports()
    }

    func resumeMediaImports() {
        guard importTask == nil else { return }
        let scope = mediaScope
        let generation = pairGeneration
        deferredImportCount = 0
        importTask = Task {
            defer {
                importTask = nil
                if scope == mediaScope {
                    deferredImportCount = (try? photoLibraryStore.read(scope).queue.count) ?? 0
                    unreadableImportCount = (try? photoLibraryStore.read(scope).unreadableCount) ?? 0
                }
                setMediaImportProgress(nil)
                uploadWake?.notify()
                if scope != mediaScope || generation != pairGeneration {
                    resumeMediaImports()
                } else if !hasPendingMediaImports && !hasPendingMediaUploads {
                    completeTransfer()
                } else if !transfer.isEmpty {
                    if hasPendingMediaUploads && (assetSyncTask != nil || continuedUploadTask != nil || deferredImportCount == 0) {
                        publishTransfer()
                    } else if continuedUploadTask == nil && assetSyncTask == nil {
                        resetTransfer()
                    }
                }
            }
            do {
                var attempted = Set<UUID>()
                while scope == mediaScope && generation == pairGeneration && !Task.isCancelled {
                    let index = try photoLibraryStore.read(scope)
                    let remaining = index.queue.filter { !attempted.contains($0.id) }
                    let batch = remaining
                    guard !batch.isEmpty else { break }
                    for entry in batch { transfer.enqueue(entry.id, paired: snapshot.isPaired) }
                    setMediaImportProgress(.init(phase: .importing, completedCount: 0, totalCount: batch.count,
                                                 currentItemFraction: 0, detailText: OHText("思い出を取り込み中", "正在匯入回憶")))
                    publishTransfer()
                    try await importBatch(batch, scope: scope, index: index)
                    attempted.formUnion(batch.map(\.id))
                }
            } catch is CancellationError { return }
            catch { journalError = error.localizedDescription }
        }
    }

    func cancelDeferredImports() {
        guard importTask == nil else { return }
        do {
            let entries = try photoLibraryStore.read(mediaScope).queue
            try photoLibraryStore.update(mediaScope) { $0.queue.removeAll() }
            for entry in entries {
                mediaLimitHandlers[entry.id] = nil
                if let photo = entry.prepared, mediaAttachment(id: entry.id) == nil {
                    assetStore.deleteData(kind: photo.mediaKind == .video ? .dayVideo : .dayPhoto, id: photo.id)
                    if let thumb = photo.thumbnailAssetID { assetStore.deleteData(kind: .dayPhoto, id: thumb) }
                }
            }
            deferredImportCount = 0
            for entry in entries { transfer.imported(entry.id, uploads: []) }
            if !hasPendingMediaUploads { completeTransfer() }
        } catch { journalError = error.localizedDescription }
    }

    func dismissImportFailures() {
        do {
            try photoLibraryStore.update(mediaScope) { $0.unreadableCount = nil }
            unreadableImportCount = 0
        } catch { journalError = error.localizedDescription }
    }

    private func importBatch(_ batch: [MediaImportEntry], scope: String, index: LocalPhotoLibraryIndex) async throws {
        let config = snapshot.pairConfiguration
        let known = journal.dayPhotos.filter { $0.pairID == nil || $0.pairID == config?.pairID }
        let knownHashes = Set(known.compactMap(\.contentFingerprint))
        var resolved: [UUID: DayPhotoAttachment] = [:]
        var prepared: [UUID: MediaPreparation] = [:]
        var pending: [MediaImportEntry] = []
        for entry in batch {
            if let photo = known.first(where: { $0.id == entry.id || index.assets[$0.id]?.contains(entry.assetID) == true }) {
                resolved[entry.id] = photo
            } else if let cached = entry.prepared,
                      assetStore.exists(kind: cached.mediaKind == .video ? .dayVideo : .dayPhoto, id: cached.id),
                      cached.thumbnailAssetID.map({ assetStore.exists(kind: .dayPhoto, id: $0) }) ?? true {
                prepared[entry.id] = .ready(cached)
            } else {
                pending.append(entry)
            }
        }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: pending.map(\.assetID), options: nil)
        var videos = Set<String>()
        fetched.enumerateObjects { asset, _, _ in
            if asset.mediaType == .video { videos.insert(asset.localIdentifier) }
        }
        let generation = pairGeneration
        let cached = batch.filter { resolved[$0.id] != nil || prepared[$0.id] != nil }
        if !cached.isEmpty { try commitImports(cached, scope: scope, prepared: prepared, resolved: resolved) }
        try await Self.runPreparationWindow(pending, videos: videos) { [weak self, assetStore] entry in
            await MediaPreparation.prepare(entry, pairID: config?.pairID, author: config?.localRole,
                                           store: assetStore, knownHashes: knownHashes) { [weak self] fraction in
                Task { @MainActor in
                    guard let self, generation == self.pairGeneration, self.mediaImportProgress != nil else { return }
                    self.transfer.update("import:\(entry.id)", min(fraction, 0.99))
                    self.publishTransfer()
                }
            }
        } consume: { entry, result in
            guard scope == self.mediaScope, generation == self.pairGeneration else { throw CancellationError() }
            if case let .ready(photo) = result {
                try self.photoLibraryStore.update(scope) { state in
                    if let i = state.queue.firstIndex(where: { $0.id == entry.id }) { state.queue[i].prepared = photo }
                }
            }
            try self.commitImports([entry], scope: scope, prepared: [entry.id: result], resolved: [:])
        }
    }

    static func runPreparationWindow(_ pending: [MediaImportEntry], videos: Set<String>,
                                     prepare: @escaping @Sendable (MediaImportEntry) async -> MediaPreparation,
                                     consume: (MediaImportEntry, MediaPreparation) throws -> Void) async throws {
        var photos = pending.filter { !videos.contains($0.assetID) }.makeIterator()
        var movies = pending.filter { videos.contains($0.assetID) }.makeIterator()
        try await withThrowingTaskGroup(of: (MediaImportEntry, MediaPreparation).self) { group in
            func submit(_ entry: MediaImportEntry?) {
                guard let entry else { return }
                group.addTask { (entry, await prepare(entry)) }
            }
            for _ in 0..<3 { submit(photos.next()) }
            submit(movies.next())
            while let (entry, result) = try await group.next() {
                try Task.checkCancellation()
                submit(videos.contains(entry.assetID) ? movies.next() : photos.next())
                try consume(entry, result)
            }
        }
    }

    private func commitImports(_ batch: [MediaImportEntry], scope: String, prepared: [UUID: MediaPreparation],
                               resolved existing: [UUID: DayPhotoAttachment]) throws {
        let config = snapshot.pairConfiguration
        var resolved = existing
        var additions: [DayPhotoAttachment] = []
        var finished = Set<UUID>()
        var photoCount = 0
        var paywall: (UUID, PlusPaywallTrigger)?
        var byFingerprint: [String: DayPhotoAttachment] = [:]
        for photo in journal.dayPhotos where photo.pairID == nil || photo.pairID == config?.pairID {
            if let hash = photo.contentFingerprint { byFingerprint[hash] = photo }
        }
        for entry in batch {
            let destination = entry.destination
            if journal.deletedDayPhotos[entry.id] != nil ||
                destination.planID.flatMap({ journal.deletedPlanEvents[$0] }) != nil ||
                destination.wishID.flatMap({ journal.deletedWishItems[$0] }) != nil ||
                destination.placeTagID.flatMap({ journal.deletedDayPlaceTags[$0] }) != nil {
                if case let .ready(photo) = prepared[entry.id] {
                    assetStore.deleteData(kind: photo.mediaKind == .video ? .dayVideo : .dayPhoto, id: entry.id)
                    if let thumb = photo.thumbnailAssetID { assetStore.deleteData(kind: .dayPhoto, id: thumb) }
                }
                resolved[entry.id] = nil
                finished.insert(entry.id)
                continue
            }
            guard let result = prepared[entry.id] else { continue }
            switch result {
            case .duplicate(let hash):
                resolved[entry.id] = byFingerprint[hash]
            case .retry: continue
            case .missing, .unsupported:
                finished.insert(entry.id)
            case .ready(let photo):
                let duplicate = photo.contentFingerprint.flatMap { byFingerprint[$0] }
                if let duplicate { resolved[entry.id] = duplicate }
                else if photo.mediaKind == .video && !canAddVideo { paywall = (entry.id, .videoUpload) }
                else if photo.mediaKind == .photo && !canAddMorePhotos(additionalCount: photoCount + 1) { paywall = (entry.id, .photoLimit) }
                else {
                    additions.append(photo)
                    if let hash = photo.contentFingerprint { byFingerprint[hash] = photo }
                    resolved[entry.id] = photo
                    if photo.mediaKind == .photo { photoCount += 1 }
                    continue
                }
                assetStore.deleteData(kind: photo.mediaKind == .video ? .dayVideo : .dayPhoto, id: photo.id)
                if let thumb = photo.thumbnailAssetID { assetStore.deleteData(kind: .dayPhoto, id: thumb) }
                finished.insert(entry.id)
            }
        }
        if !additions.isEmpty {
            write { try $0.addDayPhotos(additions) }
            guard journalError == nil else { throw CocoaError(.fileWriteUnknown) }
            assetRevision += 1
            scheduleHistorySyncIfPaired()
            if config != nil { requestContinuedUpload?() }
            schedulePhotoGeocoding()
        }
        for entry in batch {
            let attachment = resolved[entry.id]
            if let attachment, let current = mediaAttachment(id: attachment.id) {
                try linkImportedMedia(current, to: entry.destination)
                finished.insert(entry.id)
            }
            guard finished.contains(entry.id) else { continue }
            try photoLibraryStore.update(scope) { state in
                if let attachment { state.assets[attachment.id, default: []].insert(entry.assetID) }
                switch prepared[entry.id] {
                case .missing, .unsupported: state.unreadableCount = (state.unreadableCount ?? 0) + 1
                default: break
                }
                state.queue.removeAll { $0.id == entry.id }
            }
        }
        libraryRevision += 1
        if let (id, trigger) = paywall {
            if let handler = mediaLimitHandlers[id] { handler(trigger) } else { presentPlusPaywall(trigger) }
        }
        for id in finished {
            var tokens: [String] = []
            if config != nil, let photo = additions.first(where: { $0.id == id }) {
                if photo.mediaKind == .video {
                    tokens.append("dayVideo:\(id)")
                    if let thumb = photo.thumbnailAssetID { tokens.append("dayPhoto:\(thumb)") }
                } else { tokens.append("dayPhoto:\(id)") }
            }
            transfer.imported(id, uploads: tokens)
        }
        publishTransfer()
        if !additions.isEmpty { wakeUploadConsumer() }
        for id in finished { mediaLimitHandlers[id] = nil }
    }

    private func linkImportedMedia(_ attachment: DayPhotoAttachment, to target: MediaImportDestination) throws {
        var current = attachment
        if let day = target.dayKey, !current.visibleDayKeys.contains(day) {
            current.setDayLinked(day, linked: true)
        }
        if let plan = target.planID, current.effectiveLegacyPlanID != plan, !current.linkedPlanIDs.contains(plan) {
            current.setPlanLinked(plan, linked: true)
        }
        if let plan = target.planID { current.excludedPlanIDs.removeAll { $0 == plan } }
        if let tag = target.placeTagID, !current.allPlaceTagIDs.contains(tag) {
            current.setPlaceTagLinked(tag, linked: true)
        }
        if current != attachment {
            write { try $0.addDayPhoto(current) }
            guard journalError == nil else { throw CocoaError(.fileWriteUnknown) }
            scheduleHistorySyncIfPaired()
        }
        if let id = target.wishID, let wish = wishItem(id: id), !wish.linkedPhotoIDs.contains(current.id) {
            _ = saveWishItem(existingID: id, title: wish.title, category: wish.category, isCompleted: wish.isCompleted,
                             completedDayKey: wish.completedDayKey, linkedPhotoIDs: wish.linkedPhotoIDs + [current.id], note: wish.note)
            guard journalError == nil else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    private func schedulePhotoGeocoding() {
        guard geocodingTask == nil else { return }
        let scope = mediaScope
        geocodingTask = Task {
            defer { geocodingTask = nil }
            var attempted = Set<UUID>()
            var cache = (try? photoLibraryStore.read(scope).geocodedLocations) ?? []
            while mediaScope == scope, !Task.isCancelled,
                  let first = journal.dayPhotos.first(where: { ($0.pairID == nil || $0.pairID == snapshot.pairConfiguration?.pairID) && $0.coordinate != nil && $0.locationName == nil && !attempted.contains($0.id) }),
                  let coordinate = first.coordinate {
                attempted.insert(first.id)
                let name: String?
                var origin = coordinate
                if let nearby = cache.min(by: { $0.coordinate.distanceMeters(to: coordinate) < $1.coordinate.distanceMeters(to: coordinate) }),
                   nearby.coordinate.distanceMeters(to: coordinate) <= 150 {
                    origin = nearby.coordinate
                    name = nearby.name
                } else {
                    name = await PhotoMetadataProcessor.reverseGeocodeName(for: coordinate)
                    if let name, scope == mediaScope {
                        cache.append(.init(coordinate: coordinate, name: name))
                        cache = Array(cache.suffix(512))
                        try? photoLibraryStore.update(scope) { $0.geocodedLocations = cache }
                    }
                    try? await Task.sleep(for: .seconds(1.5))
                }
                guard mediaScope == scope, !Task.isCancelled else { return }
                let nearby = journal.dayPhotos.filter { photo in
                    guard photo.pairID == nil || photo.pairID == snapshot.pairConfiguration?.pairID,
                          photo.locationName == nil, let point = photo.coordinate else { return false }
                    let distance = point.distanceMeters(to: origin)
                    return distance <= 150 && !cache.contains { $0.coordinate.distanceMeters(to: point) < distance }
                }
                attempted.formUnion(nearby.map(\.id))
                if let name, !nearby.isEmpty {
                    let coordinates = nearby.reduce(into: [UUID: GeoCoordinate]()) { $0[$1.id] = $1.coordinate }
                    write { try $0.fillMissingPhotoLocations(coordinates, name: name) }
                    scheduleHistorySyncIfPaired()
                }
            }
        }
    }

    func pinMedia(_ photo: DayPhotoAttachment) -> PairAssetStore.Lease {
        assetStore.pin(photo.mediaKind == .video ? .dayVideo : .dayPhoto, photo.id)
    }

    func scheduleMediaTrim() {
        guard let context = activePairSpaceContext, let config = snapshot.pairConfiguration else { return }
        let checkpoint = uploadCheckpoint(context)
        let pending = pendingRemoteDeletes(for: config)
        let generation = assetStore.generation
        let pair = pairGeneration
        let reconcile = reconciledBackupGeneration != generation
        let photos = journal.dayPhotos.filter { $0.pairID == nil || $0.pairID == config.pairID }
        trimTask?.cancel()
        trimTask = Task { [weak self, assetStore] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            let worker = Task.detached(priority: .utility) {
                var removed: [UUID] = []
                if reconcile {
                    // Also cover pre-upgrade acknowledgements and a crash between
                    // CloudKit's save callback and the file attribute update.
                    for photo in photos {
                        guard !Task.isCancelled else { return removed }
                        let kind: PairAssetKind = photo.mediaKind == .video ? .dayVideo : .dayPhoto
                        func reconcileFile(_ kind: PairAssetKind, _ id: UUID) {
                            let token = "\(kind.rawValue):\(id)"
                            if checkpoint.contains(token), !pending.contains(token), assetStore.exists(kind: kind, id: id) {
                                assetStore.markSynced(kind, id, generation: generation)
                            }
                        }
                        reconcileFile(kind, photo.id)
                        if let poster = photo.thumbnailAssetID { reconcileFile(.dayPhoto, poster) }
                    }
                }
                for kind in [PairAssetKind.dayVideo, .dayPhoto] {
                    let ids = Set(photos.compactMap { photo -> UUID? in
                        let token = "\(kind.rawValue):\(photo.id)"
                        guard (photo.mediaKind == .video) == (kind == .dayVideo),
                              checkpoint.contains(token), !pending.contains(token) else { return nil }
                        return photo.id
                    })
                    removed += assetStore.trim(kind, ids: ids, generation: generation)
                }
                return removed
            }
            let ids = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard let self, pair == self.pairGeneration else { return }
            if !Task.isCancelled { self.reconciledBackupGeneration = generation }
            guard !ids.isEmpty else { return }
            for id in ids { self.invalidateImage(id) }
            self.publishAssetChange(immediate: true)
        }
    }

    func exportFile(for photo: DayPhotoAttachment) async throws -> URL {
        try await originalFile(for: photo)
    }

    func originalFile(for photo: DayPhotoAttachment) async throws -> URL {
        let generation = pairGeneration
        let lease = pinMedia(photo)
        defer { withExtendedLifetime(lease) {}; scheduleMediaTrim() }
        let kind: PairAssetKind = photo.mediaKind == .video ? .dayVideo : .dayPhoto
        if !assetStore.exists(kind: kind, id: photo.id) {
            guard let config = snapshot.pairConfiguration, let context = await ensurePairSpaceReady(),
                  isPairActive(config, generation: generation) else { throw CocoaError(.fileReadNoSuchFile) }
            try Task.checkCancellation()
            await downloadOriginals([photo.id], kind: kind, urgent: true, config: config,
                                    context: context, generation: generation)
            guard isPairActive(config, generation: generation), assetStore.exists(kind: kind, id: photo.id)
                else { throw CocoaError(.fileReadNoSuchFile) }
        }
        return assetStore.fileURL(kind: kind, id: photo.id)
    }
}

@MainActor
final class AssetDownloadSlot {
    var hasUrgentTask: Bool
    var activeTaskCount = 0
    var hadTransientFailure = false
    var tasks: [Task<Void, Never>] = []
    var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    init(hasUrgentTask: Bool) {
        self.hasUrgentTask = hasUrgentTask
    }

    func finishAll() {
        let pending = waiters.values
        waiters.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func cancelAll() {
        for task in tasks { task.cancel() }
        tasks.removeAll()
        finishAll()
    }
}

/// CloudKit invokes record callbacks off the main actor. Persist before returning from each callback.
final class UploadCheckpoint: @unchecked Sendable {
    let defaults: UserDefaults
    let key: String
    private struct State {
        var buckets: [Int: Set<String>] = [:]
        var valid = true
    }
    private let saved: Mutex<State>
    private static func bucket(_ token: String) -> Int {
        token.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 63 }
    }

    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults
        self.key = key
        var state = State()
        for index in 0..<64 {
            if let values = defaults.stringArray(forKey: "\(key).v2.\(index)") { state.buckets[index] = Set(values) }
        }
        // Migrate once. Each subsequent acknowledgement writes only its stable shard.
        if let legacy = defaults.stringArray(forKey: key) {
            for token in legacy { state.buckets[Self.bucket(token), default: []].insert(token) }
            for (index, values) in state.buckets { defaults.set(Array(values), forKey: "\(key).v2.\(index)") }
            defaults.removeObject(forKey: key)
        }
        saved = Mutex(state)
    }

    static func clear(defaults: UserDefaults, key: String) {
        defaults.removeObject(forKey: key)
        for index in 0..<64 { defaults.removeObject(forKey: "\(key).v2.\(index)") }
    }

    func invalidate() { saved.withLock { $0.valid = false } }
    var count: Int { saved.withLock { $0.buckets.values.reduce(0) { $0 + $1.count } } }
    func contains(_ token: String) -> Bool { saved.withLock { $0.buckets[Self.bucket(token)]?.contains(token) == true } }
    func insert(_ token: String) { change(token, adding: true) }
    func remove(_ token: String) { change(token, adding: false) }
    private func change(_ token: String, adding: Bool) {
        let index = Self.bucket(token)
        saved.withLock { state in
            guard state.valid else { return }
            if adding {
                guard state.buckets[index, default: []].insert(token).inserted else { return }
            } else {
                guard state.buckets[index]?.remove(token) != nil else { return }
            }
            defaults.set(Array(state.buckets[index] ?? []), forKey: "\(key).v2.\(index)")
        }
    }
}

final class PendingRemoteDeletes: @unchecked Sendable {
    let defaults: UserDefaults
    let key: String
    private let queued: Mutex<Set<String>>

    init(defaults: UserDefaults, key: String) {
        self.defaults = defaults
        self.key = key
        queued = Mutex(Set(defaults.stringArray(forKey: key) ?? []))
    }

    func allTokens() -> [String] { queued.withLock { Array($0) } }
    func contains(_ token: String) -> Bool { queued.withLock { $0.contains(token) } }
    func insert(_ token: String) {
        queued.withLock { state in
            if state.insert(token).inserted { defaults.set(Array(state), forKey: key) }
        }
    }
    func remove(_ token: String) {
        queued.withLock { state in
            if state.remove(token) != nil { defaults.set(Array(state), forKey: key) }
        }
    }
}
