import SwiftUI

struct ActionButtonStyle: ButtonStyle {
    let symbol: String
    var primary = false
    var busy = false
    var succeeded = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let destructive = configuration.role == .destructive
        let prominent = primary && !destructive
        let foreground: Color = if succeeded {
            .mochaGreen
        } else if busy {
            .mochaText
        } else if !isEnabled {
            Color.mochaText.opacity(0.65)
        } else if destructive {
            .mochaRed
        } else {
            prominent ? .mochaBase : .mochaText
        }
        let background: Color = if !isEnabled || busy {
            .mochaSurface
        } else if destructive {
            .mochaBase
        } else {
            prominent ? .mochaAccent : .mochaSurface
        }
        let tint: Color = if succeeded {
            Color.mochaGreen.opacity(0.12)
        } else if !isEnabled || busy || prominent {
            .clear
        } else if destructive {
            Color.mochaRed.opacity(0.12)
        } else {
            Color.mochaText.opacity(0.08)
        }
        let border: Color = if succeeded {
            Color.mochaGreen.opacity(0.70)
        } else if !isEnabled || busy || prominent {
            .clear
        } else if destructive {
            Color.mochaRed.opacity(0.70)
        } else {
            Color.mochaText.opacity(0.50)
        }

        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stackedLabel(configuration.label)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        icon
                        configuration.label
                            .fixedSize(horizontal: true, vertical: true)
                            .frame(maxWidth: .infinity)
                        Color.clear
                            .frame(width: 24, height: 0)
                            .accessibilityHidden(true)
                    }
                    stackedLabel(configuration.label)
                }
            }
        }
        .font(.body.weight(.semibold))
        .multilineTextAlignment(.center)
        .foregroundStyle(foreground)
        .tint(foreground)
        .padding(.vertical, 12)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background {
            shape.fill(background)
            shape.fill(tint)
            if isEnabled && configuration.isPressed {
                shape.fill(.black.opacity(0.12))
            }
            shape.strokeBorder(border, lineWidth: 1)
        }
        .contentShape(shape)
    }

    private func stackedLabel(_ label: Configuration.Label) -> some View {
        VStack(spacing: 8) {
            icon
            label
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var icon: some View {
        Group {
            if busy {
                ProgressView()
            } else {
                Image(systemName: symbol)
            }
        }
        .font(.body.weight(.semibold))
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Announces the same progress label shown on the button when work begins.
    func announceActionProgress(_ phrase: String, busy: Bool) -> some View {
        onChange(of: busy) { _, isBusy in
            if isBusy {
                AccessibilityNotification.Announcement(phrase).post()
            }
        }
    }
}
