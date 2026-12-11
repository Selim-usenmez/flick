import CoreGraphics
import Foundation
import Observation

/// User-tunable knobs for gesture recognition, editable live from the control panel.
/// Persisted to `UserDefaults` as each one changes, so a tweak (e.g. loosening the
/// diagonal tolerance) survives a relaunch instead of silently reverting to the default.
@Observable
final class GestureSettings {
    private enum Key {
        static let minimumSwipeDistance = "com.selim.Flick.minimumSwipeDistance"
        static let diagonalRatio = "com.selim.Flick.diagonalRatio"
        static let pinchThreshold = "com.selim.Flick.pinchThreshold"
        static let invertHorizontal = "com.selim.Flick.invertHorizontal"
        static let invertVertical = "com.selim.Flick.invertVertical"
        static let invertPinch = "com.selim.Flick.invertPinch"
        static let horizontalSplitRatio = "com.selim.Flick.horizontalSplitRatio"
        static let verticalSplitRatio = "com.selim.Flick.verticalSplitRatio"
        // Single switches from v5.1, now only read as the starting value of the finer
        // per-action switches below.
        static let legacyEdgeSlidersEnabled = "com.selim.Flick.edgeSlidersEnabled"
        static let legacyMediaZonesEnabled = "com.selim.Flick.mediaZonesEnabled"
        static let brightnessEdgeEnabled = "com.selim.Flick.brightnessEdgeEnabled"
        static let volumeEdgeEnabled = "com.selim.Flick.volumeEdgeEnabled"
        static let trackSwipeEnabled = "com.selim.Flick.trackSwipeEnabled"
        static let playPauseEnabled = "com.selim.Flick.playPauseEnabled"
        static let muteEnabled = "com.selim.Flick.muteEnabled"
        static let edgeWidth = "com.selim.Flick.edgeWidth"
        static let topStripHeight = "com.selim.Flick.topStripHeight"
        static let edgeCommitTravel = "com.selim.Flick.edgeCommitTravel"
        static let edgeCommitWindow = "com.selim.Flick.edgeCommitWindow"
        static let edgeMaxContactSize = "com.selim.Flick.edgeMaxContactSize"
        static let edgeSlideFullScaleTravel = "com.selim.Flick.edgeSlideFullScaleTravel"
    }

    /// Minimum swipe travel, in points, before it counts as intentional rather than noise.
    var minimumSwipeDistance: CGFloat {
        didSet { UserDefaults.standard.set(Double(minimumSwipeDistance), forKey: Key.minimumSwipeDistance) }
    }
    /// How close the smaller axis's magnitude must be to the larger one before a swipe is
    /// classified as diagonal rather than cardinal. 0.5 made an ordinary, not-perfectly-
    /// straight swipe (natural hand motion always has some drift on the other axis) land as
    /// a quarter instead of the intended half far too easily — this needs to look close to
    /// an actual 45° swipe before treating it as diagonal.
    var diagonalRatio: CGFloat {
        didSet { UserDefaults.standard.set(Double(diagonalRatio), forKey: Key.diagonalRatio) }
    }
    /// Minimum cumulative change in normalized inter-finger trackpad distance (roughly
    /// 0...1 across the whole pad) before it counts as a close/maximize (or quit/new-window)
    /// gesture rather than noise.
    var pinchThreshold: CGFloat {
        didSet { UserDefaults.standard.set(Double(pinchThreshold), forKey: Key.pinchThreshold) }
    }

    /// Flip these if directions feel backwards: `NSEvent`'s scrolling deltas invert with
    /// the system's "Natural Scrolling" trackpad setting, which isn't queryable from here.
    var invertHorizontal: Bool {
        didSet { UserDefaults.standard.set(invertHorizontal, forKey: Key.invertHorizontal) }
    }
    var invertVertical: Bool {
        didSet { UserDefaults.standard.set(invertVertical, forKey: Key.invertVertical) }
    }
    /// Flip if pinching closed triggers maximize/new-window instead of close/quit.
    var invertPinch: Bool {
        didSet { UserDefaults.standard.set(invertPinch, forKey: Key.invertPinch) }
    }

    /// Where the left/right half-split divider falls, as a fraction of screen width
    /// (0...1). 0.5 is an even half. Also anchors quarters' horizontal split. Overridden
    /// per app once `AdaptiveSnapZones` has learned a different preference for it.
    var horizontalSplitRatio: CGFloat {
        didSet { UserDefaults.standard.set(Double(horizontalSplitRatio), forKey: Key.horizontalSplitRatio) }
    }
    /// Same idea as `horizontalSplitRatio`, for the top/bottom quarter divider.
    var verticalSplitRatio: CGFloat {
        didSet { UserDefaults.standard.set(Double(verticalSplitRatio), forKey: Key.verticalSplitRatio) }
    }

    // MARK: Trackpad edges — see `EdgeSlideTracker` / `EdgeZoneConfig`

    /// One-finger slide along the left edge sets display brightness.
    var brightnessEdgeEnabled: Bool {
        didSet { UserDefaults.standard.set(brightnessEdgeEnabled, forKey: Key.brightnessEdgeEnabled) }
    }
    /// One-finger slide along the right edge sets output volume.
    var volumeEdgeEnabled: Bool {
        didSet { UserDefaults.standard.set(volumeEdgeEnabled, forKey: Key.volumeEdgeEnabled) }
    }
    /// One-finger flick right/left along the top strip: next/previous track.
    var trackSwipeEnabled: Bool {
        didSet { UserDefaults.standard.set(trackSwipeEnabled, forKey: Key.trackSwipeEnabled) }
    }
    /// Click or tap in the middle of the top strip: play/pause.
    var playPauseEnabled: Bool {
        didSet { UserDefaults.standard.set(playPauseEnabled, forKey: Key.playPauseEnabled) }
    }
    /// Double click or double tap in the bottom-right corner: mute.
    var muteEnabled: Bool {
        didSet { UserDefaults.standard.set(muteEnabled, forKey: Key.muteEnabled) }
    }
    /// Fraction of the pad's width the left/right strips cover.
    var edgeWidth: CGFloat {
        didSet { UserDefaults.standard.set(Double(edgeWidth), forKey: Key.edgeWidth) }
    }
    /// Fraction of the pad's height the top strip covers.
    var topStripHeight: CGFloat {
        didSet { UserDefaults.standard.set(Double(topStripHeight), forKey: Key.topStripHeight) }
    }
    /// Fraction of the pad a finger must travel along an edge before a gesture starts.
    var edgeCommitTravel: CGFloat {
        didSet { UserDefaults.standard.set(Double(edgeCommitTravel), forKey: Key.edgeCommitTravel) }
    }
    /// Seconds after touch-down within which `edgeCommitTravel` must be reached.
    var edgeCommitWindow: CGFloat {
        didSet { UserDefaults.standard.set(Double(edgeCommitWindow), forKey: Key.edgeCommitWindow) }
    }
    /// Largest contact (MultitouchSupport `size`) still treated as a fingertip; `0` = off.
    var edgeMaxContactSize: CGFloat {
        didSet { UserDefaults.standard.set(Double(edgeMaxContactSize), forKey: Key.edgeMaxContactSize) }
    }
    /// Fraction of the pad's height a slide must cover to sweep a level from 0 to 100%.
    var edgeSlideFullScaleTravel: CGFloat {
        didSet { UserDefaults.standard.set(Double(edgeSlideFullScaleTravel), forKey: Key.edgeSlideFullScaleTravel) }
    }

    /// The edge settings as the trackers consume them. Cheap enough to read every frame.
    var edgeZoneConfig: EdgeZoneConfig {
        EdgeZoneConfig(
            brightnessEnabled: brightnessEdgeEnabled,
            volumeEnabled: volumeEdgeEnabled,
            trackSwipeEnabled: trackSwipeEnabled,
            playPauseEnabled: playPauseEnabled,
            muteEnabled: muteEnabled,
            edgeWidth: edgeWidth,
            topStripHeight: topStripHeight,
            commitTravel: edgeCommitTravel,
            commitWindow: TimeInterval(edgeCommitWindow),
            maxContactSize: Float(edgeMaxContactSize)
        )
    }

    /// Puts every trackpad-edge tuning value back to its default; on/off switches are kept.
    func resetEdgeTuning() {
        let defaults = EdgeZoneConfig()
        edgeWidth = defaults.edgeWidth
        topStripHeight = defaults.topStripHeight
        edgeCommitTravel = defaults.commitTravel
        edgeCommitWindow = CGFloat(defaults.commitWindow)
        edgeMaxContactSize = CGFloat(defaults.maxContactSize)
        edgeSlideFullScaleTravel = Self.defaultEdgeSlideFullScaleTravel
    }

    /// The finger can't physically reach the pad's very top/bottom edge, so a full 1.0
    /// would make 0% or 100% unreachable from a mid-range start.
    static let defaultEdgeSlideFullScaleTravel: CGFloat = 0.85

    init() {
        let defaults = UserDefaults.standard
        minimumSwipeDistance = Self.storedDouble(defaults, Key.minimumSwipeDistance, default: 60)
        diagonalRatio = Self.storedDouble(defaults, Key.diagonalRatio, default: 0.7)
        pinchThreshold = Self.storedDouble(defaults, Key.pinchThreshold, default: 0.08)
        invertHorizontal = Self.storedBool(defaults, Key.invertHorizontal, default: false)
        invertVertical = Self.storedBool(defaults, Key.invertVertical, default: false)
        invertPinch = Self.storedBool(defaults, Key.invertPinch, default: false)
        horizontalSplitRatio = Self.storedDouble(defaults, Key.horizontalSplitRatio, default: 0.5)
        verticalSplitRatio = Self.storedDouble(defaults, Key.verticalSplitRatio, default: 0.5)
        let edgeDefaults = EdgeZoneConfig()
        let legacyEdges = Self.storedBool(defaults, Key.legacyEdgeSlidersEnabled, default: true)
        let legacyMedia = Self.storedBool(defaults, Key.legacyMediaZonesEnabled, default: true)
        brightnessEdgeEnabled = Self.storedBool(defaults, Key.brightnessEdgeEnabled, default: legacyEdges)
        volumeEdgeEnabled = Self.storedBool(defaults, Key.volumeEdgeEnabled, default: legacyEdges)
        trackSwipeEnabled = Self.storedBool(defaults, Key.trackSwipeEnabled, default: legacyMedia)
        playPauseEnabled = Self.storedBool(defaults, Key.playPauseEnabled, default: legacyMedia)
        muteEnabled = Self.storedBool(defaults, Key.muteEnabled, default: legacyMedia)
        edgeWidth = Self.storedDouble(defaults, Key.edgeWidth, default: edgeDefaults.edgeWidth)
        topStripHeight = Self.storedDouble(defaults, Key.topStripHeight, default: edgeDefaults.topStripHeight)
        edgeCommitTravel = Self.storedDouble(defaults, Key.edgeCommitTravel, default: edgeDefaults.commitTravel)
        edgeCommitWindow = Self.storedDouble(
            defaults, Key.edgeCommitWindow, default: CGFloat(edgeDefaults.commitWindow)
        )
        edgeMaxContactSize = Self.storedDouble(
            defaults, Key.edgeMaxContactSize, default: CGFloat(edgeDefaults.maxContactSize)
        )
        edgeSlideFullScaleTravel = Self.storedDouble(
            defaults, Key.edgeSlideFullScaleTravel, default: Self.defaultEdgeSlideFullScaleTravel
        )
    }

    /// `object(forKey:) as? CGFloat` isn't a reliable cast from the `NSNumber` a stored
    /// double round-trips through — going via `double(forKey:)` (only meaningful once
    /// presence is confirmed, since it otherwise silently returns 0) is the safe path.
    private static func storedDouble(_ defaults: UserDefaults, _ key: String, default fallback: CGFloat) -> CGFloat {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return CGFloat(defaults.double(forKey: key))
    }

    private static func storedBool(_ defaults: UserDefaults, _ key: String, default fallback: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }
}
