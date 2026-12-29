import SwiftUI

enum OnboardingSetupPages {
    struct Pasting: View {
        let trusted: Bool
        let compact: Bool
        private let grantName = Permissions.accessibilityName.resolved()

        var body: some View {
            VStack(spacing: compact ? Theme.Spacing.xl : Theme.Spacing.xxl) {
                Icon(symbol: "accessibility", compact: compact)
                Header(title: "Paste in Active App") {
                    Text("\(grantName) lets Tinycast Mini paste clipboard items into the app you were using.")
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: Theme.Spacing.lg) {
                    HStack(spacing: Theme.Spacing.md) {
                        Text(verbatim: grantName).fontWeight(.medium)
                        Text(verbatim: "·").accessibilityHidden(true)
                        Label {
                            Text(trusted ? "Granted" : "Not granted")
                        } icon: {
                            Image(systemName: trusted ? "checkmark.circle.fill" : "circle.dashed")
                        }
                        .foregroundStyle(trusted ? Theme.Colors.success : .secondary)
                    }
                    .font(.callout)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, Theme.Spacing.sm)
                    .background(Theme.Colors.cardFill, in: Capsule())
                    .accessibilityElement(children: .combine)
                    if !trusted {
                        Text("Optional — you can grant access later in Settings › Permissions.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: Theme.Onboarding.setupWidth)
        }
    }

    struct Header<Subtitle: View>: View {
        let title: LocalizedStringKey
        @ViewBuilder let subtitle: Subtitle

        var body: some View {
            VStack(spacing: Theme.Spacing.xl) {
                Text(title)
                    .font(.system(size: Theme.Onboarding.stepTitleSize, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                subtitle.font(.title3)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Icon: View {
        let symbol: String
        let compact: Bool
        var glyphScale: CGFloat = 0.5
        var weight: Font.Weight = .semibold

        var body: some View {
            let diameter = Theme.Onboarding.setupIconSize * (compact ? 0.6 : 1)
            Image(systemName: symbol)
                .font(.system(size: diameter * glyphScale, weight: weight))
                .foregroundStyle(Theme.Onboarding.emblemInk)
                .frame(width: diameter, height: diameter)
                .background(Theme.Onboarding.featureIconFill, in: Circle())
                .accessibilityHidden(true)
        }
    }
}
