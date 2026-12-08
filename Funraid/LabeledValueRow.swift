import SwiftUI

struct LabeledValueRow<Value: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let label: Text
    private let value: Value

    init(_ label: Text, @ViewBuilder value: () -> Value) {
        self.label = label
        self.value = value()
    }

    init(_ title: LocalizedStringKey, @ViewBuilder value: () -> Value) {
        self.init(Text(title), value: value)
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                label.bold()
                value
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent {
                value.fixedSize(horizontal: false, vertical: true)
            } label: {
                label.bold().fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

extension LabeledValueRow where Value == Text {
    init(_ label: Text, value: String) {
        self.init(label) { Text(value) }
    }

    init(_ title: LocalizedStringKey, value: String) {
        self.init(Text(title), value: value)
    }
}
