import AppKit
import CoreGraphics

/// The keyboard's media keys, posted as the same `systemDefined` events the hardware keys
/// produce — so they reach whatever app currently owns "Now Playing" (Music, Spotify, a
/// browser tab…), and mute shows the system's own volume overlay.
enum MediaKey: Int {
    // `NX_KEYTYPE_*` from IOKit's ev_keymap.h.
    case mute = 7
    case playPause = 16
    case next = 17
    case previous = 18

    func press() {
        post(down: true)
        post(down: false)
    }

    private func post(down: Bool) {
        let state = down ? 0xA : 0xB
        let event = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: 8, // NX_SUBTYPE_AUX_CONTROL_BUTTONS
            data1: (rawValue << 16) | (state << 8),
            data2: -1
        )
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
}

/// Turns presses on particular spots of the trackpad into media actions: a press in the
/// middle of the top strip toggles play/pause, a double press in the bottom-right corner
/// toggles mute (see `EdgeZoneConfig`).
///
/// A press is either a click (physical, or the system's tap-to-click) or a raw tap seen by
/// `TrackpadTapTracker` — the latter so a light tap works even with tap-to-click off. With
/// it on, one physical tap arrives both ways, in either order; each press carries the
/// multitouch `touchID` it came from, and a touch only ever counts once.
///
/// A click event doesn't say where on the pad it happened, so `fingerPosition` supplies
/// the last one-finger position the multitouch stream saw. The click is swallowed by a
/// HID-level event tap — otherwise it would also land on whatever is under the cursor.
/// For mute only the *second* click is swallowed: the first can't be told apart from an
/// ordinary click until the second one arrives.
final class MediaClickInterceptor {
    static let shared = MediaClickInterceptor()

    /// Normalized trackpad position of the finger behind a click happening now, and the
    /// touch it belongs to — or `nil` if the click didn't come from a single finger on a
    /// trackpad (a mouse, two fingers…).
    var fingerPosition: (() -> (position: CGPoint, touchID: Int)?)?
    /// Whether presses should be acted on (and clicks intercepted) at all right now.
    var isActive: (() -> Bool)?
    /// Current zone geometry and which media actions are switched on.
    var config: () -> EdgeZoneConfig = { EdgeZoneConfig() }
    var onAction: ((MediaKey) -> Void)?

    private var eventTap: CFMachPort?
    /// A mouse-down was swallowed: swallow everything up to and including its mouse-up, so
    /// apps never see a drag or release without the press that started it.
    fileprivate var isSwallowingPress = false
    /// The touch whose press was last counted — a second report of it is the same press.
    private var lastHandledTouchID: Int?
    /// The touch that completed a mute double press; its click (if any) is swallowed.
    private var muteTouchID: Int?
    private var lastMuteCornerPress: CFAbsoluteTime = 0

    /// Max gap between the two presses of a mute double press.
    private static let doublePressInterval: CFAbsoluteTime = 0.5

    /// Created once and left installed; the callback is a cheap pass-through whenever
    /// `isActive` says no. Fails silently without the Accessibility permission — call again
    /// once it's granted.
    func installIfNeeded() {
        guard eventTap == nil else { return }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mediaClickTapCallback,
            userInfo: nil
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        eventTap = tap
    }

    fileprivate func reenableTap() {
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
    }

    /// A raw tap from the multitouch stream.
    func handleTap(at position: CGPoint, touchID: Int) {
        _ = registerPress(at: position, touchID: touchID)
    }

    /// Decides what to do with a mouse-down: `true` swallows it.
    fileprivate func handleMouseDown() -> Bool {
        guard let finger = fingerPosition?() else { return false }
        return registerPress(at: finger.position, touchID: finger.touchID)
    }

    /// Counts a press (once per touch) and returns whether a click for it should be
    /// swallowed.
    private func registerPress(at position: CGPoint, touchID: Int) -> Bool {
        guard isActive?() == true else { return false }
        let isRepeat = touchID == lastHandledTouchID
        let config = config()
        if config.isPlayPause(position) {
            if !isRepeat {
                lastHandledTouchID = touchID
                onAction?(.playPause)
            }
            return true
        }
        if config.isMuteCorner(position) {
            if isRepeat { return touchID == muteTouchID }
            lastHandledTouchID = touchID
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastMuteCornerPress <= Self.doublePressInterval {
                lastMuteCornerPress = 0
                muteTouchID = touchID
                onAction?(.mute)
                return true
            }
            lastMuteCornerPress = now
        }
        return false
    }
}

/// Runs on the main run loop (where the tap's source was added). Non-capturing C callback,
/// so state goes through `MediaClickInterceptor.shared`, same pattern as `CursorFreezer`.
private func mediaClickTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    let interceptor = MediaClickInterceptor.shared
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        interceptor.reenableTap()
    case .leftMouseDown:
        if interceptor.handleMouseDown() {
            interceptor.isSwallowingPress = true
            return nil
        }
    case .leftMouseDragged:
        if interceptor.isSwallowingPress { return nil }
    case .leftMouseUp:
        if interceptor.isSwallowingPress {
            interceptor.isSwallowingPress = false
            return nil
        }
    default:
        break
    }
    return Unmanaged.passUnretained(event)
}
