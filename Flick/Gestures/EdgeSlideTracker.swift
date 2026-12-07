import CoreGraphics

/// Which vertical edge of the trackpad a one-finger slide is running along — the left edge
/// drives display brightness, the right edge drives output volume.
enum EdgeSlideSide: Equatable {
    case left
    case right
}

/// Recognizes a one-finger vertical slide that starts pressed against the left or right
/// edge of the trackpad, from raw `MultitouchSupport` finger positions (normalized 0...1,
/// origin at the pad's bottom-left, so `y` grows as the finger moves *up*).
///
/// A single finger at the edge is also just the user moving the cursor, so this stays
/// deliberately strict: the touch must *begin* inside the edge strip, travel
/// `commitTravel` before anything happens, and do so mostly vertically. Anything else —
/// a second finger landing, a mostly horizontal move — rejects the touch until every
/// finger has lifted, so the tail of a two-finger swipe (fingers rarely lift at the exact
/// same frame) can never turn into a slide.
struct EdgeSlideTracker {
    enum Event: Equatable {
        /// `travel` is the vertical distance from where the finger first touched, in
        /// normalized trackpad units (positive = up). Includes the commit travel itself,
        /// so nothing the finger already did is lost.
        case began(EdgeSlideSide, travel: CGFloat)
        case changed(EdgeSlideSide, travel: CGFloat)
        case ended
    }

    /// Width of the edge strip a touch must start in, as a fraction of the pad's width.
    static let edgeWidth: CGFloat = 0.07
    /// Vertical travel needed before committing — filters out taps and clicks at the edge.
    static let commitTravel: CGFloat = 0.03
    /// How much larger vertical travel must be than horizontal travel to commit.
    static let verticalDominance: CGFloat = 1.5
    /// Consecutive frames without exactly one finger before an *active* slide ends — rides
    /// through the single-frame contact dropouts trackpads occasionally report (same
    /// reasoning as `TouchGestureMonitor.nonPinchFrameGrace`).
    static let dropoutGrace = 2

    private enum Phase {
        case idle
        case candidate(EdgeSlideSide, start: CGPoint)
        case active(EdgeSlideSide, startY: CGFloat)
        case rejected
    }

    private var phase: Phase = .idle
    private var dropoutFrames = 0

    var isActive: Bool {
        if case .active = phase { return true }
        return false
    }

    /// A touch has landed in an edge strip but hasn't committed yet — the moment to note
    /// where the cursor was, so a committed slide can put it back there.
    var isCandidate: Bool {
        if case .candidate = phase { return true }
        return false
    }

    /// Feeds one multitouch frame. `singleFinger` is the position of the only touching
    /// finger, or `nil` unless exactly one finger is touching.
    mutating func feed(touchingCount: Int, singleFinger: CGPoint?) -> Event? {
        guard touchingCount == 1, let finger = singleFinger else {
            if isActive {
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

        switch phase {
        case .rejected:
            return nil
        case .idle:
            if finger.x <= Self.edgeWidth {
                phase = .candidate(.left, start: finger)
            } else if finger.x >= 1 - Self.edgeWidth {
                phase = .candidate(.right, start: finger)
            } else {
                phase = .rejected
            }
            return nil
        case .candidate(let side, let start):
            let dx = abs(finger.x - start.x)
            let dy = finger.y - start.y
            if abs(dy) >= Self.commitTravel, abs(dy) >= dx * Self.verticalDominance {
                phase = .active(side, startY: start.y)
                return .began(side, travel: dy)
            }
            if dx >= Self.commitTravel { phase = .rejected }
            return nil
        case .active(let side, let startY):
            return .changed(side, travel: finger.y - startY)
        }
    }

    /// Forgets any touch in progress — e.g. the device is being torn down. Returns `.ended`
    /// if a slide was active, so the caller can close it out cleanly.
    mutating func reset() -> Event? {
        let wasActive = isActive
        phase = .idle
        dropoutFrames = 0
        return wasActive ? .ended : nil
    }
}
