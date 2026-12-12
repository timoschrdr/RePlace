import SwiftUI

/// Opened with RePlace. > Settings… (⌘,) in the menu bar. The standard icon is shown large with a
/// tag; the older icons are collected below it as "Legacy Icons" and need no names.
struct SettingsView: View {
    @AppStorage(AppIcon.storageKey) private var choice = AppIconChoice.raccoon.rawValue
    @AppStorage(AppDelegate.resetOnQuitKey) private var resetOnQuit = false
    @AppStorage(SpeedBadge.enabledKey) private var showSpeed = false
    @AppStorage(SoundEffect.enabledKey) private var soundsEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.playSound) private var playSound

    /// The version of the app, e.g. "1.2.0".
    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    private var legacyChoices: [AppIconChoice] { AppIconChoice.allCases.filter { $0 != .raccoon } }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("App Icon")
                standardCard
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Legacy Icons")
                HStack(spacing: 12) {
                    ForEach(legacyChoices) { option in
                        legacyCard(option)
                    }
                }
                Text("Changes the icon in the Dock while RePlace. is running. The icon in Finder and in the Applications folder stays the same.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("Appearance")
                SettingRow("Show speed", "Shows the current speed on the map during a route.",
                           symbol: "speedometer", isOn: $showSpeed)
                    .card()
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("General")
                VStack(spacing: 12) {
                    SettingRow("Sound effects", "Plays sounds for buttons and when a location is set.",
                               symbol: "speaker.wave.2.fill", isOn: $soundsEnabled)
                    Divider()
                        .padding(.leading, SettingRow.textInset)
                    SettingRow("Reset when quitting", "Ends the simulation, so your iPhone uses its real location again.",
                               symbol: "arrow.counterclockwise", isOn: $resetOnQuit)
                }
                .card()
            }
        }
        .padding(28)
        .frame(width: 440)
        .tint(.brand)
        .animation(.calm, value: choice)
        .onChange(of: choice) { AppIcon.apply() }
    }

    // MARK: Cards

    private var standardCard: some View {
        let option = AppIconChoice.raccoon
        return Button {
            choice = option.rawValue
        } label: {
            HStack(spacing: 18) {
                icon(option, size: 76)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Standard")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(LinearGradient.brand, in: .capsule)
                    Text("Version \(appVersion)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                checkmark(isSelected: isSelected(option))
            }
            .padding(16)
            .modifier(SelectableCard(isSelected: isSelected(option)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected(option) ? .isSelected : [])
    }

    private func legacyCard(_ option: AppIconChoice) -> some View {
        Button {
            choice = option.rawValue
        } label: {
            VStack(spacing: 10) {
                icon(option, size: 56)
                checkmark(isSelected: isSelected(option))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .modifier(SelectableCard(isSelected: isSelected(option)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(isSelected(option) ? .isSelected : [])
    }

    private func icon(_ option: AppIconChoice, size: CGFloat) -> some View {
        Image(option.imageName(dark: colorScheme == .dark))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .scaleEffect(isSelected(option) ? 1.05 : 1)
    }

    /// A filled check when selected, an empty ring otherwise.
    private func checkmark(isSelected: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1.5)
                .opacity(isSelected ? 0 : 1)
            Circle().fill(LinearGradient.brand)
                .overlay(Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white))
                .scaleEffect(isSelected ? 1 : 0.4)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: 22, height: 22)
    }

    private func isSelected(_ option: AppIconChoice) -> Bool { choice == option.rawValue }
}

/// A setting with a small symbol, a short explanation and a switch.
private struct SettingRow: View {
    /// Where the text begins; dividers start there too.
    static let textInset: CGFloat = symbolSize + spacing
    private static let symbolSize: CGFloat = 30
    private static let spacing: CGFloat = 12
    private static let tileShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    /// The dark tile of the macOS System Settings, with the same brightness: a little lighter at
    /// the top, with a faint shine on the upper edge. SwiftUI has no ready-made style for it.
    private static let darkTile = LinearGradient(colors: [Color(white: 0.12), Color(white: 0.06)],
                                                 startPoint: .top, endPoint: .bottom)
    private static let darkEdge = LinearGradient(colors: [.white.opacity(0.13), .clear],
                                                 startPoint: .top, endPoint: .bottom)

    let title: LocalizedStringKey
    let explanation: LocalizedStringKey
    let symbol: String
    @Binding var isOn: Bool
    @Environment(\.playSound) private var playSound
    @Environment(\.colorScheme) private var colorScheme

    /// In dark mode the symbol has the colors and its tile is black, as in the macOS System Settings.
    private var isDark: Bool { colorScheme == .dark }

    init(_ title: LocalizedStringKey, _ explanation: LocalizedStringKey, symbol: String, isOn: Binding<Bool>) {
        self.title = title
        self.explanation = explanation
        self.symbol = symbol
        self._isOn = isOn
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isDark ? AnyShapeStyle(LinearGradient.brand) : AnyShapeStyle(.white))
                .frame(width: Self.symbolSize, height: Self.symbolSize)
                .background(isDark ? AnyShapeStyle(Self.darkTile) : AnyShapeStyle(LinearGradient.brand), in: Self.tileShape)
                .overlay { if isDark { Self.tileShape.strokeBorder(Self.darkEdge, lineWidth: 0.5) } }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle(title, isOn: Binding {
                isOn
            } set: { on in
                isOn = on
                playSound(on ? .toPoint : .toRoute)  // the higher click for on
            })
            .labelsHidden()
            .toggleStyle(.switch)
        }
    }
}

/// The soft card behind an icon choice; a colored ring marks the selected one.
private struct SelectableCard: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .background(
                isSelected ? Color.brand.opacity(0.12) : Color.primary.opacity(0.06),
                in: .rect(cornerRadius: Layout.cardRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    .strokeBorder(isSelected ? Color.brand : .clear, lineWidth: 2)
            }
            .contentShape(.rect(cornerRadius: Layout.cardRadius, style: .continuous))
    }
}
