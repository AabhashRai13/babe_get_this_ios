import SwiftUI

/// The rounded, outlined box around a text field. A tap anywhere in it focuses the field.
struct FieldChrome: ViewModifier {
    @FocusState private var isFocused: Bool
    private let isError: Bool

    init(isError: Bool = false) {
        self.isError = isError
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppMetrics.tileRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .padding(.horizontal, AppMetrics.fieldPadding)
            .frame(minHeight: AppMetrics.fieldMinHeight)
            .background(AppColors.surface, in: shape)
            .overlay {
                shape.strokeBorder(isError ? AppColors.error : AppColors.outline.opacity(AppMetrics.fieldBorderOpacity),
                                   lineWidth: AppMetrics.fieldBorderWidth)
            }
            .contentShape(shape)
            .onTapGesture { isFocused = true }
    }
}

/// A labelled field with a leading icon and, when there is a limit to show, a counter.
struct IconField<Field: View>: View {
    @ScaledMetric(relativeTo: .body) private var iconWidth = AppMetrics.fieldIconWidth
    private let systemImage: String
    private let label: String
    private let counter: String?
    private let isError: Bool
    private let labelsField: Bool
    private let field: Field

    /// Pass `labelsField: false` for a field made of several controls: one label over all of them
    /// would replace each control's own name for VoiceOver.
    init(systemImage: String, label: String, counter: String? = nil, isError: Bool = false,
         labelsField: Bool = true, @ViewBuilder field: () -> Field) {
        self.systemImage = systemImage
        self.label = label
        self.counter = counter
        self.isError = isError
        self.labelsField = labelsField
        self.field = field()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppMetrics.fieldLabelSpacing) {
            caption(label).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: systemImage)
                    .foregroundStyle(AppColors.primary)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
                namedField.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, AppMetrics.fieldPadding)
            .modifier(FieldChrome(isError: isError))
            if let counter {
                caption(counter).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var namedField: some View {
        if labelsField {
            field.accessibilityLabel(label)
        } else {
            field
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(AppColors.textSecondary)
    }
}
