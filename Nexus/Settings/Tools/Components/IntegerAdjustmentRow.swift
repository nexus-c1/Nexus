import SwiftUI

struct ToolIntegerAdjustmentRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let suffix: String?

    var body: some View {
#if os(macOS)
        Stepper(value: $value, in: range, step: step) {
            HStack {
                Text(title)
                Spacer()
                Text(valueLabel)
                    .foregroundStyle(.secondary)
            }
        }
#else
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(valueLabel)
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { newValue in
                        let stepped = (newValue / Double(step)).rounded() * Double(step)
                        value = min(max(Int(stepped), range.lowerBound), range.upperBound)
                    }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: Double(step)
            )
        }
#endif
    }

    private var valueLabel: String {
        "\(value)\(suffix ?? "")"
    }
}
