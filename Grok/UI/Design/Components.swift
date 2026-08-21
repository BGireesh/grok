import SwiftUI

// MARK: - Chrome

struct Hairline: View {
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
            .padding(.horizontal, inset)
    }
}

/// The shared chrome for every keyboard overlay: palette, switcher, model
/// picker, rename, cheat sheet. One look, so ⎋ and ↩ always mean the same thing.
struct OverlayPanel<Content: View>: View {
    var width: CGFloat = 580
    var onDismiss: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 0, content: content)
                .frame(width: width)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                        .fill(.regularMaterial)
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                                .strokeBorder(Theme.hairlineStrong, lineWidth: 1)
                        }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))
                .shadow(color: .black.opacity(0.34), radius: 34, y: 14)
                .padding(.top, 92)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
    }
}

// MARK: - Small parts

struct SectionLabel: View {
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(Theme.monoSmall)
            .tracking(0.7)
            .foregroundStyle(Theme.inkTertiary)
    }
}

/// A compact monospace token: model ids, counts, effort. Technical values read
/// as data, not prose.
struct Chip: View {
    var text: String
    var symbol: String?
    var tone: Color = Theme.inkSecondary
    var filled: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
            }
            Text(text)
                .font(Theme.monoLabel)
        }
        .foregroundStyle(tone)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background {
            Capsule(style: .continuous)
                .fill(filled ? Theme.tint(tone, 0.14) : Theme.hairline)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(filled ? Theme.tint(tone, 0.30) : .clear, lineWidth: 1)
                }
        }
        .fixedSize()
    }
}

/// A steady dot for idle state, a breathing one while a stream is open.
struct StatusDot: View {
    var color: Color
    var pulsing: Bool = false
    @State private var wide = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .overlay {
                if pulsing {
                    Circle()
                        .stroke(color, lineWidth: 1.5)
                        .scaleEffect(wide ? 2.6 : 1)
                        .opacity(wide ? 0 : 0.7)
                }
            }
            .onAppear {
                guard pulsing else { return }
                withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) {
                    wide = true
                }
            }
    }
}

/// The effort ladder. Effort is genuinely ordinal, so a stepped bar tells the
/// truth in a way a dropdown label cannot.
struct EffortLadder: View {
    var effort: Effort?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { rung in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(rung <= (effort?.rung ?? 0) ? Theme.amber : Theme.inkFaint)
                    .frame(width: 3, height: CGFloat(4 + rung * 2))
            }
        }
        .frame(height: 12, alignment: .bottom)
        .accessibilityLabel("Effort \(effort?.label ?? "none")")
    }
}

/// A borderless icon control that always advertises its key.
struct KeyedIconButton: View {
    var symbol: String
    var help: String
    var shortcut: Shortcut?
    var tone: Color = Theme.inkSecondary
    var isOn: Bool = false
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(isOn ? Theme.iris : tone)
                .frame(width: 26, height: 22)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                        .fill(isOn ? Theme.tint(Theme.iris, 0.14) : (hovering ? Theme.hairline : .clear))
                }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(shortcut.map { "\(help)  \($0.display)" } ?? help)
        .accessibilityLabel(help)
    }
}

// MARK: - Toast

struct ToastLayer: View {
    var toast: ToastMessage?

    var body: some View {
        VStack {
            Spacer()
            if let toast {
                HStack(spacing: 8) {
                    Image(systemName: toast.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tone(toast.tone))
                    Text(toast.text)
                        .font(Theme.label)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    Capsule(style: .continuous)
                        .fill(.regularMaterial)
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(Theme.hairlineStrong, lineWidth: 1)
                        }
                }
                .shadow(color: .black.opacity(0.24), radius: 14, y: 5)
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: toast?.id)
        .allowsHitTesting(false)
    }

    private func tone(_ tone: ToastMessage.Tone) -> Color {
        switch tone {
        case .neutral: Theme.inkSecondary
        case .good: Theme.teal
        case .bad: Theme.coral
        }
    }
}

// MARK: - Highlighting

enum Highlighted {
    /// Renders a candidate with its fuzzy-matched characters emphasised, so the
    /// palette shows *why* a result matched.
    static func text(_ source: String, matched: [Int], tint: Color) -> Text {
        guard !matched.isEmpty else { return Text(source) }
        let hits = Set(matched)
        var result = Text("")
        for (index, character) in source.enumerated() {
            let piece = Text(String(character))
            result = result + (hits.contains(index)
                ? piece.foregroundColor(tint).bold()
                : piece)
        }
        return result
    }
}
