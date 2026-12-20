import CoreBluetooth
import Foundation

public enum BLEConstants {
    public static let productionServiceUUIDString = "7A4E0001-9B2C-4F6A-A8D1-3E5F7C9B0001"
    public static let productionAuthCharacteristicUUIDString = "7A4E0002-9B2C-4F6A-A8D1-3E5F7C9B0002"
    public static let devServiceUUIDString = "7A4E0001-9B2C-4F6A-A8D1-3E5F7C9BD001"
    public static let devAuthCharacteristicUUIDString = "7A4E0002-9B2C-4F6A-A8D1-3E5F7C9BD002"

    #if DEBUG
    public static var serviceUUID: CBUUID { CBUUID(string: devServiceUUIDString) }
    public static var authCharacteristicUUID: CBUUID { CBUUID(string: devAuthCharacteristicUUIDString) }
    public static let centralRestoreIdentifier = "io.github.inazumimakoto.OurHours.dev.central"
    public static let peripheralRestoreIdentifier = "io.github.inazumimakoto.OurHours.dev.peripheral"
    public static let isDebugChannel = true
    #else
    public static var serviceUUID: CBUUID { CBUUID(string: productionServiceUUIDString) }
    public static var authCharacteristicUUID: CBUUID { CBUUID(string: productionAuthCharacteristicUUIDString) }
    public static let centralRestoreIdentifier = "io.github.inazumimakoto.OurHours.central"
    public static let peripheralRestoreIdentifier = "io.github.inazumimakoto.OurHours.peripheral"
    public static let isDebugChannel = false
    #endif

    public static let backgroundWakeMinimumIntervalSeconds: TimeInterval = 60
    public static let peripheralReauthBurstWindowSeconds: TimeInterval = 60
    public static let peripheralReauthCooldownBaseSeconds: TimeInterval = 30
    public static let authTimeoutSeconds: TimeInterval = 6
    public static let launchReconnectGraceSeconds: TimeInterval = 25
    public static let activeSessionHeartbeatSeconds: TimeInterval = 180
    public static let terminatedSessionResumeWindowSeconds: TimeInterval = 600
    public static let failedPeerCooldownSeconds: TimeInterval = 300
    public static let knownPeerConnectionFailureCooldownSeconds: TimeInterval = 10
    public static let knownPeerAuthFailureCooldownSeconds: TimeInterval = 10
    public static let invalidHandleRediscoveryDelaySeconds: TimeInterval = 0.6
}
