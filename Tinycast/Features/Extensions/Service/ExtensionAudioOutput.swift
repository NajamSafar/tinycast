import CoreAudio
import Foundation

/// The C API, because macOS 15 lacks the getter behind `AudioHardwareError.error`: the SDK marks it
/// available there, yet importing it stops the app from launching.
nonisolated enum ExtensionAudioOutput {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    @concurrent static func devices() async throws -> [ExtensionWire.AudioOutput] {
        let current = try defaultDevice()
        var outputs: [ExtensionWire.AudioOutput] = []
        for device in try allDevices() {
            try Task.checkCancellation()
            do {
                guard try canBeDefault(device) else { continue }
                outputs.append(
                    .init(
                        uid: try string(kAudioDevicePropertyDeviceUID, of: device),
                        name: try string(kAudioObjectPropertyName, of: device),
                        isDefault: device == current))
            } catch let error as ExtensionWire.HostCallError where error == .deviceUnavailable {
                continue
            }
        }
        return outputs
    }

    @concurrent static func select(uid: String) async throws {
        guard !uid.isEmpty, let device = try resolve(uid: uid), try canBeDefault(device)
        else { throw ExtensionWire.HostCallError.deviceUnavailable }
        try Task.checkCancellation()
        var address = property(kAudioHardwarePropertyDefaultOutputDevice)
        var selected = device
        try check(
            AudioObjectSetPropertyData(
                system, &address, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &selected))
    }

    static func failure(_ status: OSStatus) -> ExtensionWire.HostCallError {
        switch status {
        case kAudioHardwareBadDeviceError, kAudioHardwareBadObjectError: .deviceUnavailable
        case kAudioDevicePermissionsError: .permissionOff
        default: .failure(message: "Core Audio could not complete the output device request.")
        }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw failure(status) }
    }

    private static func property(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultDevice() throws -> AudioObjectID {
        var address = property(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device))
        return device
    }

    private static func allDevices() throws -> [AudioObjectID] {
        var address = property(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size))
        let stride = MemoryLayout<AudioObjectID>.stride
        var devices = [AudioObjectID](
            repeating: AudioObjectID(kAudioObjectUnknown), count: Int(size) / stride)
        guard !devices.isEmpty else { return [] }
        try check(AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices))
        // A device can disappear between the two calls.
        return Array(devices.prefix(Int(size) / stride))
    }

    private static func resolve(uid: String) throws -> AudioObjectID? {
        var address = property(kAudioHardwarePropertyTranslateUIDToDevice)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let name = uid as CFString
        try withExtendedLifetime(name) {
            var qualifier = Unmanaged.passUnretained(name)
            try check(
                AudioObjectGetPropertyData(
                    system, &address, UInt32(MemoryLayout<Unmanaged<CFString>>.size), &qualifier,
                    &size, &device))
        }
        return device == kAudioObjectUnknown ? nil : device
    }

    private static func canBeDefault(_ device: AudioObjectID) throws -> Bool {
        var address = property(
            kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioObjectPropertyScopeOutput)
        // Not every device answers this, and one that does not cannot be chosen.
        guard AudioObjectHasProperty(device, &address) else { return false }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        try check(AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value))
        return value != 0
    }

    private static func string(
        _ selector: AudioObjectPropertySelector, of device: AudioObjectID
    ) throws -> String {
        var address = property(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try check(AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value))
        guard let value else { throw ExtensionWire.HostCallError.deviceUnavailable }
        return value.takeRetainedValue() as String
    }
}
