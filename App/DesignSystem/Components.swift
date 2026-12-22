import SwiftUI

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            .foregroundStyle(Palette.secondaryText.opacity(0.65)).accessibilityHidden(true)
    }
}

/// Section title inside a card.
struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline).accessibilityAddTraits(.isHeader) }
}

/// A soft rounded-square medallion for icons in rows, settings, and timelines.
struct IconBadge: View {
    @Environment(\.colorScheme) private var scheme
    let systemName: String
    var tint: Color = Palette.sleep
    var size: CGFloat = 32
    var symbolSize: CGFloat = 15

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: systemName)
            .font(.system(size: symbolSize, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(scheme == .dark ? 0.16 : 0.10), in: shape)
            .overlay {
                shape.strokeBorder(tint.opacity(scheme == .dark ? 0.22 : 0.14), lineWidth: 0.75)
            }
            .accessibilityHidden(true)
    }
}

/// A soft beacon for live states and upcoming moments.
struct PulseDot: View {
    var color: Color
    var size: CGFloat = 7

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.25))
                .frame(width: size * 2.2, height: size * 2.2)
            Circle().fill(color).frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .accessibilityHidden(true)
    }
}

/// A tactile capsule segmented switcher with a sliding spring pill.
struct SegmentedPillPicker<Option: Hashable & RawRepresentable>: View where Option.RawValue == String {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace
    /// Spoken by VoiceOver for the group. Not shown.
    let title: String
    let options: [Option]
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.self) { option in
                let isSelected = selection == option
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.16)) {
                        selection = option
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(isSelected ? Color.primary : Palette.secondaryText)
                        .padding(.horizontal, Spacing.xs)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Palette.surface)
                                    .overlay {
                                        Capsule().strokeBorder(
                                            scheme == .dark ? Color.white.opacity(0.12) : Color(hex: 0x171E34).opacity(0.06),
                                            lineWidth: 0.75
                                        )
                                    }
                                    .matchedGeometryEffect(id: "pill-selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.inset, in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                scheme == .dark ? Color.white.opacity(0.05) : Color(hex: 0x171E34).opacity(0.05),
                lineWidth: 0.75
            )
        }
        // The options share one row, so past this size words would break. Apple's segmented control doesn't grow either.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Links grouped in one card, each with a crafted medallion and a chevron.
struct RowLinks<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id { Divider().padding(.leading, 62) }
                    }
                }
            }
        }
        .labelStyle(RowLabelStyle())
        .buttonStyle(PressableStyle())
    }
}

private struct RowLabelStyle: LabelStyle {
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.m) {
            configuration.icon
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.accent)
                .frame(width: 32, height: 32)
                .background(Palette.inset, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.07) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
                }
            configuration.title.foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            Spacer(minLength: Spacing.s)
            Chevron()
        }
        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Cards and rows that open something give slightly under the finger.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.978 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .spring(duration: 0.35, bounce: 0.25), value: configuration.isPressed)
    }
}

/// The one filled button on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(Palette.onInk)
            .frame(maxWidth: .infinity, minHeight: 54).padding(.horizontal, Spacing.l)
            .background(Palette.ink, in: .capsule)
            .overlay {
                Capsule().strokeBorder(.white.opacity(scheme == .dark ? 0.25 : 0.12), lineWidth: 0.75)
            }
            .shadow(
                color: scheme == .dark ? .black.opacity(0.28) : Palette.ink.opacity(0.18),
                radius: 10, y: 4
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.25), value: configuration.isPressed)
            .contentShape(.capsule)
    }
}

/// Recorded sleep is solid. Estimated sleep is striped where both kinds appear together. When everything on a chart is
/// an estimate, the caption says so once and the bars stay plain (DESIGN.md, "Measured vs predicted").
struct SleepBar: View {
    var striped = false
    var body: some View {
        Capsule()
            .fill(LinearGradient(
                colors: [Palette.sleep.opacity(0.95), Palette.sleep],
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay {
                if striped {
                    Canvas { context, size in
                        for x in stride(from: -size.height, to: size.width + size.height, by: 5.5) {
                            var line = Path()
                            line.move(to: CGPoint(x: x, y: size.height))
                            line.addLine(to: CGPoint(x: x + size.height * 0.75, y: 0))
                            context.stroke(line, with: .color(.white.opacity(0.42)), lineWidth: 1.4)
                        }
                    }.clipShape(Capsule())
                }
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(LinearGradient(colors: [.white.opacity(0.26), .clear], startPoint: .top, endPoint: .center))
            }
    }
}
