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

/// Turns clicks on particular spots of the trackpad into media actions: a click in the
/// middle of the top strip toggles play/pause, a double-click in the bottom-right corner
/// toggles mute (see `TrackpadZones`).
///
/// A click event doesn't say where on the pad it happened, so `fingerPosition` supplies
/// the last one-finger position the multitouch stream saw. The click is swallowed by a
/// HID-level event tap — otherwise it would also land on whatever is under the cursor.
/// For mute only the *second* click is swallowed: the first can't be told apart from an
/// ordinary click until the second one arrives.
final class MediaClickInterceptor {
    static let shared = MediaClickInterceptor()

    /// Normalized trackpad position of the finger behind a click happening now, or `nil`
    /// if the click didn't come from a single finger on a trackpad (a mouse, two fingers…).
    var fingerPosition: (() -> CGPoint?)?
    /// Whether clicks should be intercepted at all right now.
    var isActive: (() -> Bool)?
    var onAction: ((MediaKey) -> Void)?

    private var eventTap: CFMachPort?
    /// A mouse-down was swallowed: swallow everything up to and including its mouse-up, so
    /// apps never see a drag or release without the press that started it.
    fileprivate var isSwallowingPress = false
    private var lastMuteCornerClick: CFAbsoluteTime = 0

    /// Max gap between the two clicks of a mute double-click.
    private static let doubleClickInterval: CFAbsoluteTime = 0.4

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

    /// Decides what to do with a mouse-down: `true` swallows it.
    fileprivate func handleMouseDown() -> Bool {
        guard isActive?() == true, let position = fingerPosition?() else { return false }
        if TrackpadZones.isPlayPause(position) {
            onAction?(.playPause)
            return true
        }
        if TrackpadZones.isMuteCorner(position) {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastMuteCornerClick <= Self.doubleClickInterval {
                lastMuteCornerClick = 0
                onAction?(.mute)
                return true
            }
            lastMuteCornerClick = now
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
