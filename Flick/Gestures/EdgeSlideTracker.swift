import CoreGraphics
import Foundation

/// Which vertical edge of the trackpad a one-finger slide is running along — the left edge
/// drives display brightness, the right edge drives output volume.
enum EdgeSlideSide: Equatable {
    case left
    case right
}

/// A one-finger horizontal flick along the trackpad's top strip — next / previous track.
enum MediaSwipeDirection: Equatable {
    case next
    case previous
}

/// Everything user-tunable about the trackpad edge gestures, snapshotted from
/// `GestureSettings` (see `GestureSettings.edgeZoneConfig`). Distances are in normalized
/// trackpad units — fractions of the pad's width or height — so the same values feel the
/// same on a 13" MacBook and a Magic Trackpad.
struct EdgeZoneConfig: Equatable {
    var brightnessEnabled = true
    var volumeEnabled = true
    var trackSwipeEnabled = true
    var playPauseEnabled = true
    var muteEnabled = true
    /// Width of the left/right strips a slide must start in, as a fraction of the pad's width.
    var edgeWidth: CGFloat = 0.07
    /// Height of the top strip track swipes and the play/pause press live in. Taller than
    /// `edgeWidth` by default because the pad is wider than it is tall.
    var topStripHeight: CGFloat = 0.12
    /// Travel along the edge needed before committing — filters out taps, clicks, and the
    /// small rolls of a hand resting on the edge.
    var commitTravel: CGFloat = 0.06
    /// Seconds after touch-down within which `commitTravel` must be reached. A deliberate
    /// slide gets moving right away; a hand resting on the edge sits still and then creeps
    /// slowly, so a touch that hasn't committed in time is rejected for good.
    var commitWindow: TimeInterval = 0.25
    /// Contacts whose MultitouchSupport `size` exceeds this are a palm or the side of the
    /// hand, not a fingertip, and never start an edge gesture or a tap. `0` turns it off.
    var maxContactSize: Float = 2.5

    /// Horizontal span of the top strip a press toggles play/pause in.
    static let playPauseRange: ClosedRange<CGFloat> = 0.3...0.7
    /// Bottom-right corner a double press toggles mute in.
    static let muteCornerSize = CGSize(width: 0.2, height: 0.2)

    func isInTopStrip(_ point: CGPoint) -> Bool {
        point.y >= 1 - topStripHeight
    }

    func isPlayPause(_ point: CGPoint) -> Bool {
        playPauseEnabled && isInTopStrip(point) && Self.playPauseRange.contains(point.x)
    }

    func isMuteCorner(_ point: CGPoint) -> Bool {
        muteEnabled && point.x >= 1 - Self.muteCornerSize.width && point.y <= Self.muteCornerSize.height
    }

    func isPalm(size: Float) -> Bool {
        maxContactSize > 0 && size > maxContactSize
    }
}

/// One frame's worth of the only finger on the pad, when exactly one is touching.
struct SingleFinger {
    /// Normalized position (0...1, origin at the pad's bottom-left, `y` grows *up*).
    var position: CGPoint
    /// MultitouchSupport's contact size — a fingertip is small, a palm much larger.
    var size: Float
}

/// Recognizes a one-finger tap from raw touches — short and nearly still — so the media
/// zones answer a light tap even with "Tap to click" turned off in System Settings.
struct TrackpadTapTracker {
    /// Longest touch that still counts as a tap.
    static let maxDuration: TimeInterval = 0.25
    /// Furthest the finger may wander, in normalized units, and still count as a tap.
    static let maxMovement: CGFloat = 0.03

    private enum Phase {
        case idle
        case tracking(start: CGPoint, time: TimeInterval)
        /// Disqualified (second finger, palm, moved, too long) — wait for every finger to lift.
        case invalid
    }

    private var phase: Phase = .idle

    /// Same inputs as `EdgeSlideTracker.feed`. Returns where the tap landed on the frame
    /// the finger lifts, if the touch was a tap.
    mutating func feed(
        touchingCount: Int, finger: SingleFinger?, now: TimeInterval, config: EdgeZoneConfig
    ) -> CGPoint? {
        if touchingCount == 0 {
            defer { phase = .idle }
            if case .tracking(let start, let time) = phase, now - time <= Self.maxDuration { return start }
            return nil
        }
        guard touchingCount == 1, let finger, !config.isPalm(size: finger.size) else {
            phase = .invalid
            return nil
        }
        switch phase {
        case .idle:
            phase = .tracking(start: finger.position, time: now)
        case .tracking(let start, let time):
            let moved = hypot(finger.position.x - start.x, finger.position.y - start.y)
            if moved > Self.maxMovement || now - time > Self.maxDuration { phase = .invalid }
        case .invalid:
            break
        }
        return nil
    }
}

/// Recognizes one-finger gestures that start pressed against an edge of the trackpad:
/// - a vertical slide along the left or right edge (a continuous level), and
/// - a horizontal flick along the top strip (a one-shot track change).
///
/// A single finger at the edge is also just the user moving the cursor, so this stays
/// deliberately strict: the touch must *begin* inside an edge strip, be fingertip-sized,
/// travel `commitTravel` within `commitWindow` of touching down, and do so mostly along
/// the edge. Anything else — a second finger landing, a palm, a move across the edge —
/// rejects the touch until every finger has lifted, so the tail of a two-finger swipe
/// (fingers rarely lift at the exact same frame) can never turn into a slide. A corner
/// touch qualifies for both gestures; the direction it then moves in decides which.
struct EdgeSlideTracker {
    enum Event: Equatable {
        /// `travel` is the vertical distance from where the finger first touched, in
        /// normalized trackpad units (positive = up). Includes the commit travel itself,
        /// so nothing the finger already did is lost.
        case began(EdgeSlideSide, travel: CGFloat)
        case changed(EdgeSlideSide, travel: CGFloat)
        /// A top-strip flick committed. Fires once per touch; the finger is then held
        /// (reported as `.held` every frame) until it lifts.
        case swiped(MediaSwipeDirection)
        case held
        /// The slide or held swipe is over — every finger lifted, or another landed.
        case ended
    }

    /// How much larger travel along the edge must be than travel across it to commit.
    static let directionDominance: CGFloat = 1.5
    /// Consecutive frames without exactly one finger before an *active* slide ends — rides
    /// through the single-frame contact dropouts trackpads occasionally report (same
    /// reasoning as `TouchGestureMonitor.nonPinchFrameGrace`).
    static let dropoutGrace = 2

    private enum Phase {
        case idle
        /// `side` is the vertical edge the touch started on, if any; `top` whether it
        /// started in the top strip. At least one of them is set.
        case candidate(side: EdgeSlideSide?, top: Bool, start: CGPoint, startTime: TimeInterval)
        case active(EdgeSlideSide, startY: CGFloat)
        case swipeHeld
        case rejected
    }

    private var phase: Phase = .idle
    private var dropoutFrames = 0

    /// A slide or swipe has committed and the finger is still down — `.ended` will follow.
    var isEngaged: Bool {
        switch phase {
        case .active, .swipeHeld: return true
        default: return false
        }
    }

    /// A touch has landed in an edge strip but hasn't committed yet — the moment to note
    /// where the cursor was, so a committed slide can put it back there.
    var isCandidate: Bool {
        if case .candidate = phase { return true }
        return false
    }

    /// Feeds one multitouch frame. `finger` is the only touching finger, or `nil` unless
    /// exactly one finger is touching. `now` is the frame's time in seconds, on any
    /// monotonic-enough clock.
    mutating func feed(
        touchingCount: Int, finger: SingleFinger?, now: TimeInterval, config: EdgeZoneConfig
    ) -> Event? {
        guard touchingCount == 1, let finger else {
            if isEngaged {
                dropoutFrames += 1
                guard dropoutFrames >= Self.dropoutGrace else { return nil }
                phase = touchingCount == 0 ? .idle : .rejected
                dropoutFrames = 0
                return .ended
            }
            phase = touchingCount == 0 ? .idle : .rejected
            return nil
        }
        dropoutFrames = 0
        let point = finger.position

        switch phase {
        case .rejected:
            return nil
        case .idle:
            guard !config.isPalm(size: finger.size) else {
                phase = .rejected
                return nil
            }
            let side: EdgeSlideSide? = point.x <= config.edgeWidth && config.brightnessEnabled ? .left
                : point.x >= 1 - config.edgeWidth && config.volumeEnabled ? .right
                : nil
            let top = config.trackSwipeEnabled && config.isInTopStrip(point)
            phase = side != nil || top
                ? .candidate(side: side, top: top, start: point, startTime: now)
                : .rejected
            return nil
        case .candidate(let side, let top, let start, let startTime):
            // A palm lands progressively — its contact grows as the hand settles — so it
            // can start fingertip-sized and only reveal itself a few frames in.
            if config.isPalm(size: finger.size) {
                phase = .rejected
                return nil
            }
            let dx = point.x - start.x
            let dy = point.y - start.y
            if let side, abs(dy) >= config.commitTravel, abs(dy) >= abs(dx) * Self.directionDominance {
                phase = .active(side, startY: start.y)
                return .began(side, travel: dy)
            }
            if top, abs(dx) >= config.commitTravel, abs(dx) >= abs(dy) * Self.directionDominance {
                phase = .swipeHeld
                return .swiped(dx > 0 ? .next : .previous)
            }
            // Moved clearly across the edge(s) it could have been a gesture along.
            let crossTravel = top ? abs(dy) : abs(dx)
            if crossTravel >= config.commitTravel || now - startTime > config.commitWindow {
                phase = .rejected
            }
            return nil
        case .active(let side, let startY):
            return .changed(side, travel: point.y - startY)
        case .swipeHeld:
            return .held
        }
    }

    /// Forgets any touch in progress — e.g. the device is being torn down. Returns `.ended`
    /// if a slide or swipe was engaged, so the caller can close it out cleanly.
    mutating func reset() -> Event? {
        let wasEngaged = isEngaged
        phase = .idle
        dropoutFrames = 0
        return wasEngaged ? .ended : nil
    }
}
