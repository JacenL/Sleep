import SleepScience
import SwiftUI

/// A duration is elapsed time. A clock-time picker would introduce a calendar and a time zone.
struct DurationChoice: View {
    let title: String
    let kind: Kind
    @Binding var minutes: Int
    @State private var showing = false

    enum Kind {
        case nap, target, allowance

        var limits: ClosedRange<Int> {
            switch self {
            case .nap: return NapDraft.lengths.lowerBound...(NapDraft.lengths.upperBound - 1)
            case .target:
                let range = DisplayConventions.sleepNeedRangeHours
                return Int(range.lowerBound * 60)...Int(range.upperBound * 60)
            case .allowance: return 0...60
            }
        }

        var step: Int {
            switch self {
            case .nap: 1
            case .target: 15
            case .allowance: 5
            }
        }

        func label(_ value: Int) -> String {
            if value == 0 { return self == .nap ? "Choose" : "None" }
            return Formatting.duration(TimeInterval(value * 60))
        }
    }

    var body: some View {
        Button { showing = true } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Text(kind.label(minutes)).foregroundStyle(Palette.accent).monospacedDigit()
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.secondaryText).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(kind.label(minutes))
        .sheet(isPresented: $showing) {
            DurationWheels(title: kind == .nap ? "Duration" : title, kind: kind, value: minutes) {
                minutes = $0
            }
        }
    }
}

private struct DurationWheels: View {
    let title: String
    let kind: DurationChoice.Kind
    @State var value: Int
    let apply: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type

    private var hours: Binding<Int> {
        Binding(get: { value / 60 }, set: { value = min($0 * 60 + value % 60, kind.limits.upperBound) })
    }

    private var remainder: Binding<Int> {
        Binding(get: { value % 60 }, set: { value = value / 60 * 60 + $0 })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if kind == .allowance {
                        wheel("Minutes", selection: $value, range: kind.limits, step: kind.step)
                    } else {
                        wheel("Hours", selection: hours, range: (kind.limits.lowerBound / 60)...(kind.limits.upperBound / 60), step: 1)
                        let last = min(59, kind.limits.upperBound - hours.wrappedValue * 60)
                        wheel("Minutes", selection: remainder, range: 0...last, step: kind.step)
                    }
                }
                Text(kind.limits.contains(value) ? kind.label(value) : "Choose a duration")
                    .font(.headline).monospacedDigit().foregroundStyle(Palette.secondaryText)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { apply(value); dismiss() }.disabled(!kind.limits.contains(value))
                }
            }
        }
        .presentationDetents(type.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func wheel(_ name: String, selection: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        VStack(spacing: 0) {
            Text(name).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            Picker(name, selection: selection) {
                ForEach(Array(stride(from: range.lowerBound, through: range.upperBound, by: step)), id: \.self) {
                    Text(String($0)).monospacedDigit().tag($0)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .accessibilityLabel(name)
        }
        .frame(maxWidth: .infinity)
    }
}

struct SleepDurationSettings: View {
    @Binding var targetHours: Double
    @Binding var allowance: Int

    var body: some View {
        DurationChoice(title: "Nightly target", kind: .target, minutes: Binding(
            get: { Int((targetHours * 60).rounded()) }, set: { targetHours = Double($0) / 60 }
        ))
        DurationChoice(title: "Time to fall asleep", kind: .allowance, minutes: $allowance)
    }
}
