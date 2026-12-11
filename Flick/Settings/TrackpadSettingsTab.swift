import SwiftUI

/// Settings for the trackpad-edge gestures: which actions are on, how deliberate a touch
/// must be to trigger one, and palm rejection — calibrated against the live contact-size
/// reading, since sizes differ from one trackpad model to the next.
struct TrackpadSettingsTab: View {
    let settings: GestureSettings
    let monitor: TouchGestureMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Trackpad")
                    .font(.system(size: 20, weight: .semibold))
                    .tracking(-0.1)
                    .foregroundStyle(FlickTheme.textPrimary)

                SettingsSection(title: "Actions") {
                    toggleRow("Luminosité — glisser sur le bord gauche", isOn: Binding(
                        get: { settings.brightnessEdgeEnabled }, set: { settings.brightnessEdgeEnabled = $0 }
                    ))
                    CardDivider()
                    toggleRow("Son — glisser sur le bord droit", isOn: Binding(
                        get: { settings.volumeEdgeEnabled }, set: { settings.volumeEdgeEnabled = $0 }
                    ))
                    CardDivider()
                    toggleRow("Piste suivante / précédente — glisser en haut", isOn: Binding(
                        get: { settings.trackSwipeEnabled }, set: { settings.trackSwipeEnabled = $0 }
                    ))
                    CardDivider()
                    toggleRow("Lecture / pause — clic ou tap en haut au milieu", isOn: Binding(
                        get: { settings.playPauseEnabled }, set: { settings.playPauseEnabled = $0 }
                    ))
                    CardDivider()
                    toggleRow("Muet — double clic ou tap en bas à droite", isOn: Binding(
                        get: { settings.muteEnabled }, set: { settings.muteEnabled = $0 }
                    ))
                }

                SettingsSection(title: "Déclenchement") {
                    sliderRow(
                        "Largeur des bords gauche / droit",
                        value: Binding(get: { settings.edgeWidth }, set: { settings.edgeWidth = $0 }),
                        range: 0.03...0.15, step: 0.01, format: Self.percent
                    )
                    CardDivider()
                    sliderRow(
                        "Hauteur de la bande du haut",
                        value: Binding(get: { settings.topStripHeight }, set: { settings.topStripHeight = $0 }),
                        range: 0.06...0.25, step: 0.01, format: Self.percent
                    )
                    CardDivider()
                    sliderRow(
                        "Distance avant de déclencher",
                        value: Binding(get: { settings.edgeCommitTravel }, set: { settings.edgeCommitTravel = $0 }),
                        range: 0.02...0.15, step: 0.01, format: Self.percent
                    )
                    CardDivider()
                    sliderRow(
                        "Délai pour démarrer le geste",
                        value: Binding(get: { settings.edgeCommitWindow }, set: { settings.edgeCommitWindow = $0 }),
                        range: 0.1...0.6, step: 0.05, format: { "\(Int(($0 * 1000).rounded())) ms" }
                    )
                    CardDivider()
                    sliderRow(
                        "Course pour aller de 0 à 100 %",
                        value: Binding(
                            get: { settings.edgeSlideFullScaleTravel }, set: { settings.edgeSlideFullScaleTravel = $0 }
                        ),
                        range: 0.3...1.0, step: 0.05, format: Self.percent
                    )
                }
                hint("Les distances sont en pourcentage de la taille du trackpad, donc identiques sur tous les Mac. Si une main posée déclenche encore, augmente la distance ou réduis le délai.")

                SettingsSection(title: "Rejet de la paume") {
                    sliderRow(
                        "Taille de contact maximale",
                        value: Binding(get: { settings.edgeMaxContactSize }, set: { settings.edgeMaxContactSize = $0 }),
                        range: 0...6, step: 0.1,
                        format: { $0 <= 0 ? "Désactivé" : String(format: "%.1f", $0) }
                    )
                    CardDivider()
                    HStack {
                        Text("Dernier contact mesuré")
                            .font(.system(size: 13))
                            .foregroundStyle(FlickTheme.textPrimary)
                        Spacer()
                        Text(lastContactText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(lastContactColor)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
                hint("Pour régler : glisse un doigt sur le trackpad et note la taille, puis pose la paume et note-la aussi. Mets la limite entre les deux. Au-dessus de la limite (en orange), le contact est ignoré par les gestes des bords.")

                Button("Rétablir les valeurs par défaut") {
                    settings.resetEdgeTuning()
                }
                .buttonStyle(.flickSecondary)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private static let percent: (CGFloat) -> String = { "\(Int(($0 * 100).rounded())) %" }

    private var lastContactText: String {
        guard let size = monitor.lastTouchPeakSize else { return "Touche le trackpad" }
        return String(format: "%.2f", size)
    }

    private var lastContactColor: Color {
        guard let size = monitor.lastTouchPeakSize else { return FlickTheme.textTertiary }
        return settings.edgeZoneConfig.isPalm(size: size) ? .orange : FlickTheme.accent
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundStyle(FlickTheme.textTertiary)
            .padding(.leading, 4)
    }

    private func sliderRow(
        _ title: String, value: Binding<CGFloat>, range: ClosedRange<CGFloat>, step: CGFloat,
        format: @escaping (CGFloat) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(FlickTheme.textPrimary)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlickTheme.accent)
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step)
                .tint(FlickTheme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(FlickTheme.textPrimary)
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.flick)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

#Preview {
    TrackpadSettingsTab(settings: GestureSettings(), monitor: TouchGestureMonitor())
        .frame(width: 460, height: 1100)
        .background(FlickTheme.windowBackground)
}
