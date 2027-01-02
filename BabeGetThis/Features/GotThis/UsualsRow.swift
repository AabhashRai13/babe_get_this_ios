import SwiftUI

/// "Usually bought around now": a tap on a chip adds that item to the list.
struct UsualsRow: View {
    let state: UsualsState
    let onAdd: (UsualItem) -> Void
    let onExpand: () -> Void
    let onNotNow: () -> Void
    /// Nil once the person has answered the system's question.
    let onHeadsUp: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(.gotThisUsualsTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onNotNow) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppColors.textSecondary)
                        .frame(width: AppMetrics.minTapTarget, height: AppMetrics.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.gotThisUsualsNotNow))
            }
            ChipFlow {
                ForEach(state.chips) { item in
                    Button { onAdd(item) } label: {
                        SuggestionChipLabel(text: item.name, systemImage: "plus")
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel(Text(.gotThisUsualAdd(item.name)))
                }
                if state.more > 0 {
                    Button(action: onExpand) {
                        SuggestionChipLabel(text: String(localized: .gotThisUsualsMore(state.more)))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel(Text(.gotThisUsualsShowMore(state.more)))
                }
            }
            if let onHeadsUp {
                Button(action: onHeadsUp) {
                    Label(.gotThisHeadsUp, systemImage: "bell")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppColors.primary)
                        .frame(minHeight: AppMetrics.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SuggestionChipLabel: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(AppColors.onPrimaryContainer)
        .padding(.horizontal, 12)
        .frame(minHeight: AppMetrics.minTapTarget)
        .background(AppColors.primaryContainer, in: Capsule())
    }
}
