import SwiftUI

/// "Bought 3 days ago" under an item. A tap offers to take the item off the list or to stop saying so.
struct BoughtHintMenu: View {
    let daysAgo: Int
    let onRemove: () -> Void
    let onMute: () -> Void

    var body: some View {
        Menu {
            Button(.gotThisHintRemove, systemImage: "trash", role: .destructive, action: onRemove)
            Button(.gotThisHintMute, systemImage: "bell.slash", action: onMute)
        } label: {
            HStack(spacing: 4) {
                Text(Self.text(daysAgo: daysAgo))
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .font(.footnote)
            .foregroundStyle(AppColors.textSecondary)
            .frame(minHeight: AppMetrics.minTapTarget)
            .contentShape(Rectangle())
        }
        // The tall tap area reaches into the lines around it instead of pushing them apart.
        .padding(.vertical, -12)
        .accessibilityLabel(Text(Self.text(daysAgo: daysAgo)))
        // Its own container, or the card's default action would replace the menu's for VoiceOver.
        .accessibilityElement(children: .contain)
    }

    static func text(daysAgo: Int) -> String {
        switch daysAgo {
        case 0: String(localized: .gotThisBoughtToday)
        case 1: String(localized: .gotThisBoughtYesterday)
        default: String(localized: .gotThisBoughtDaysAgo(daysAgo))
        }
    }
}
