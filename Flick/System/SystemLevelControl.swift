import AppKit
import AudioToolbox
import CoreAudio
import CoreGraphics

/// A system level the trackpad edges can drive, each in 0...1.
enum SystemLevelKind: Hashable {
    case brightness
    case volume
}

/// Reads and writes the system's output volume and display brightness.
///
/// Reads are synchronous (cheap: one CoreAudio property / one DisplayServices call) so a
/// slide can anchor on the current level the instant it begins. Writes go through a serial
/// background queue — DisplayServices in particular can take a few milliseconds, and the
/// gesture pipeline on main must never wait on it.
final class SystemLevelControl {
    static let shared = SystemLevelControl()

    private let writeQueue = DispatchQueue(label: "com.selim.Flick.systemLevel", qos: .userInteractive)
    private let brightness = DisplayBrightness.shared

    func level(of kind: SystemLevelKind) -> Float? {
        switch kind {
        case .volume: return OutputVolume.get()
        case .brightness: return brightness.get(display: Self.targetDisplay())
        }
    }

    /// Whether `kind` can be controlled at all right now (e.g. an HDMI output with no
    /// software volume, or an external monitor DisplayServices can't dim).
    func isAvailable(_ kind: SystemLevelKind) -> Bool {
        level(of: kind) != nil
    }

    func set(_ kind: SystemLevelKind, to value: Float) {
        let clamped = min(max(value, 0), 1)
        let display = Self.targetDisplay()
        writeQueue.async { [brightness] in
            switch kind {
            case .volume: OutputVolume.set(clamped)
            case .brightness: brightness.set(clamped, display: display)
            }
        }
    }

    /// The display under the cursor when DisplayServices can control it, otherwise the
    /// built-in panel — a MacBook driving an external monitor still dims its own screen.
    private static func targetDisplay() -> CGDirectDisplayID {
        let cursor = NSEvent.mouseLocation
        let underCursor = NSScreen.screens.first { $0.frame.contains(cursor) }
            .flatMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
        if let underCursor, DisplayBrightness.shared.get(display: underCursor) != nil {
            return underCursor
        }
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &displays, &count)
        return displays.first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }
}

// MARK: - Volume

/// The default output device's main volume, via CoreAudio's virtual main volume — the
/// same control the volume keys and Control Center slider drive.
private enum OutputVolume {
    private static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    static func get() -> Float? {
        guard let device = defaultOutputDevice() else { return nil }
        var address = volumeAddress
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    static func set(_ value: Float) {
        guard let device = defaultOutputDevice() else { return }
        var address = volumeAddress
        var volume = Float32(value)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)

        // Mirror the volume keys: sliding to zero mutes, sliding back up unmutes.
        var mute = muteAddress
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &mute),
              AudioObjectIsPropertySettable(device, &mute, &settable) == noErr, settable.boolValue
        else { return }
        var muted: UInt32 = value <= 0 ? 1 : 0
        AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &muted)
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device
        )
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }
}

// MARK: - Brightness

private typealias DSGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
private typealias DSSetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

/// Display brightness via the private `DisplayServices.framework` — the public IOKit
/// `IODisplaySetFloatParameter` route no longer works on Apple silicon, and this is what
/// the brightness keys go through. Loaded with `dlopen`/`dlsym` like `MultitouchSupport`.
/// Covers the built-in panel and Apple displays; most third-party monitors (DDC/CI) aren't
/// reachable this way and simply report unavailable.
private final class DisplayBrightness {
    static let shared = DisplayBrightness()

    private var getBrightness: DSGetBrightnessFn?
    private var setBrightness: DSSetBrightnessFn?

    init() {
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW
        ),
            let getSym = dlsym(handle, "DisplayServicesGetBrightness"),
            let setSym = dlsym(handle, "DisplayServicesSetBrightness")
        else { return }
        getBrightness = unsafeBitCast(getSym, to: DSGetBrightnessFn.self)
        setBrightness = unsafeBitCast(setSym, to: DSSetBrightnessFn.self)
    }

    func get(display: CGDirectDisplayID) -> Float? {
        guard let getBrightness else { return nil }
        var value: Float = 0
        guard getBrightness(display, &value) == 0 else { return nil }
        return value
    }

    func set(_ value: Float, display: CGDirectDisplayID) {
        _ = setBrightness?(display, value)
    }
}
