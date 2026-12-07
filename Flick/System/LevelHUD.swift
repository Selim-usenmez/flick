import AppKit
import SwiftUI

/// The on-screen readout while an edge slide is adjusting brightness or volume — setting
/// either programmatically doesn't trigger the system's own OSD, so Flick shows its own.
struct LevelHUDView: View {
    let kind: SystemLevelKind
    /// Rounded to a whole percent by the caller; also the panel's content key.
    let percent: Int

    static let size = CGSize(width: 220, height: 52)

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(FlickTheme.textPrimary)
                .frame(width: 22)
                .contentTransition(.symbolEffect(.replace))
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.16))
                    Capsule()
                        .fill(FlickTheme.textPrimary)
                        .frame(width: proxy.size.width * CGFloat(percent) / 100)
                }
            }
            .frame(height: 6)
            Text("\(percent)%")
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FlickTheme.textSecondary)
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            RoundedRectangle(cornerRadius: FlickTheme.hudCornerRadius)
                .fill(FlickTheme.windowBackground.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: FlickTheme.hudCornerRadius)
                        .strokeBorder(FlickTheme.windowBorder)
                )
        )
    }

    private var symbolName: String {
        switch kind {
        case .brightness:
            return percent == 0 ? "sun.min" : "sun.max.fill"
        case .volume:
            switch percent {
            case 0: return "speaker.slash.fill"
            case ..<34: return "speaker.wave.1.fill"
            case ..<67: return "speaker.wave.2.fill"
            default: return "speaker.wave.3.fill"
            }
        }
    }
}

/// Shows `LevelHUDView` near the bottom of the screen the cursor is on, and fades it out
/// shortly after the slide ends.
final class LevelHUDPanelController {
    private let panel = FloatingPreviewPanel<LevelHUDView>()
    private var hideGeneration = 0

    private static let bottomInset: CGFloat = 90
    private static let lingerAfterEnd: TimeInterval = 0.8

    private struct ContentKey: Hashable {
        let kind: SystemLevelKind
        let percent: Int
    }

    func show(_ kind: SystemLevelKind, percent: Int) {
        hideGeneration += 1
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let frame = NSRect(
            x: visible.midX - LevelHUDView.size.width / 2,
            y: visible.minY + Self.bottomInset,
            width: LevelHUDView.size.width,
            height: LevelHUDView.size.height
        )
        panel.show(contentKey: ContentKey(kind: kind, percent: percent), frame: frame) {
            LevelHUDView(kind: kind, percent: percent)
        }
    }

    /// Hides after a short linger, unless the HUD is shown again in the meantime.
    func hideSoon() {
        hideGeneration += 1
        let generation = hideGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.lingerAfterEnd) { [weak self] in
            guard let self, self.hideGeneration == generation else { return }
            self.panel.hide()
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        LevelHUDView(kind: .brightness, percent: 62)
        LevelHUDView(kind: .volume, percent: 0)
        LevelHUDView(kind: .volume, percent: 85)
    }
    .padding(40)
    .background(.gray)
}
