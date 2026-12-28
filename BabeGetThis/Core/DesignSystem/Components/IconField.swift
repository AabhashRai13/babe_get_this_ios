import SwiftUI

/// The rounded, outlined box around a text field.
struct FieldChrome: ViewModifier {
    private let isError: Bool

    init(isError: Bool = false) {
        self.isError = isError
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppMetrics.tileRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, AppMetrics.fieldPadding)
            .frame(minHeight: AppMetrics.fieldMinHeight)
            .background(AppColors.surface, in: shape)
            .overlay {
                shape.strokeBorder(isError ? AppColors.error : AppColors.outline.opacity(AppMetrics.fieldBorderOpacity),
                                   lineWidth: AppMetrics.fieldBorderWidth)
            }
    }
}

/// A labelled field with a leading icon and, when there is a limit to show, a counter.
struct IconField<Field: View>: View {
    private let systemImage: String
    private let label: String
    private let counter: String?
    private let isError: Bool
    private let field: Field

    init(systemImage: String, label: String, counter: String? = nil, isError: Bool = false,
         @ViewBuilder field: () -> Field) {
        self.systemImage = systemImage
        self.label = label
        self.counter = counter
        self.isError = isError
        self.field = field()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppMetrics.fieldLabelSpacing) {
            caption(label)
            HStack {
                Image(systemName: systemImage)
                    .foregroundStyle(AppColors.primary)
                    .accessibilityHidden(true)
                field.frame(maxWidth: .infinity, alignment: .leading)
            }
            .modifier(FieldChrome(isError: isError))
            if let counter {
                caption(counter).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(AppColors.textSecondary)
    }
}
