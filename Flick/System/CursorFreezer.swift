import AppKit
import CoreGraphics

/// Pins the cursor in place while an edge slide is adjusting brightness/volume — a
/// one-finger touch is also ordinary pointer movement, and the trackpad driver will keep
/// moving the cursor regardless of what Flick does with the finger's raw frames.
///
/// Two layers, because neither is airtight alone: a HID-level event tap swallows the
/// pointer-move events (and warps back to the anchor in case WindowServer already applied
/// them), and `CGAssociateMouseAndMouseCursorPosition` detaches hardware motion from the
/// cursor. Needs the Accessibility permission Flick already requires for everything else.
///
/// A frozen cursor that never thaws would make the Mac unusable, so freezing is guarded
/// by a watchdog: the caller must `keepAlive()` (every slide frame does — the sensor keeps
/// reporting while a finger rests on the pad), and without it for `staleInterval` the
/// cursor is released on its own.
final class CursorFreezer {
    static let shared = CursorFreezer()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var watchdog: Timer?
    private var lastKeepAlive: CFAbsoluteTime = 0
    /// Where the cursor is held, in Quartz global coordinates (top-left origin).
    fileprivate var anchor: CGPoint?

    private static let staleInterval: CFAbsoluteTime = 0.5
    private static let watchdogInterval: TimeInterval = 0.2

    var isFrozen: Bool { anchor != nil }

    /// - Parameter point: Quartz global coordinates — e.g. `CGEvent(source: nil)?.location`
    ///   captured when the finger first touched down, so the bit of travel needed to
    ///   recognize the slide is undone too.
    func freeze(at point: CGPoint) {
        anchor = point
        lastKeepAlive = CFAbsoluteTimeGetCurrent()
        installTapIfNeeded()
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: true) }
        CGAssociateMouseAndMouseCursorPosition(0)
        CGWarpMouseCursorPosition(point)

        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: Self.watchdogInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            if CFAbsoluteTimeGetCurrent() - self.lastKeepAlive >= Self.staleInterval { self.unfreeze() }
        }
    }

    func keepAlive() {
        lastKeepAlive = CFAbsoluteTimeGetCurrent()
    }

    func unfreeze() {
        guard isFrozen else { return }
        anchor = nil
        watchdog?.invalidate()
        watchdog = nil
        if let eventTap { CGEvent.tapEnable(tap: eventTap, enable: false) }
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Created once and then only enabled/disabled — a disabled tap costs nothing, and
    /// re-creating it per slide would add latency right when the finger starts moving.
    private func installTapIfNeeded() {
        guard eventTap == nil else { return }
        // Every `CGWarpMouseCursorPosition` otherwise suppresses local mouse events for
        // ~0.25s, which would make the cursor feel stuck for a moment right after release.
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: cursorFreezerTapCallback,
            userInfo: nil
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        eventTap = tap
        runLoopSource = source
    }

    /// The system disables a tap it judges too slow, or on user input bursts — turn it
    /// back on if that happens mid-freeze.
    fileprivate func reenableTapIfFrozen() {
        guard isFrozen, let eventTap else { return }
        CGEvent.tapEnable(tap: eventTap, enable: true)
    }
}

/// Runs on the main run loop (where the tap's source was added). Non-capturing C callback,
/// so state goes through `CursorFreezer.shared`, same pattern as `MultitouchSupport`.
private func cursorFreezerTapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    let freezer = CursorFreezer.shared
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        freezer.reenableTapIfFrozen()
        return Unmanaged.passUnretained(event)
    }
    guard let anchor = freezer.anchor else { return Unmanaged.passUnretained(event) }
    CGWarpMouseCursorPosition(anchor)
    return nil
}
