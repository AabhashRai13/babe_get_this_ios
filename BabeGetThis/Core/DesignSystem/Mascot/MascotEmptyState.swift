import SwiftUI

struct EmptyStateAction {
    let title: String
    var systemImage: String?
    let identifier: String
    let perform: () -> Void
}

/// What a screen with nothing to show says, under a pebble that feels about it.
struct MascotEmptyState: View {
    private static let mascotHeight: CGFloat = 140

    private let look: PebbleLook
    private let hearts: Bool
    private let title: String?
    private let message: String
    private let action: EmptyStateAction?

    init(look: PebbleLook, hearts: Bool = false, title: String? = nil, message: String,
         action: EmptyStateAction? = nil) {
        self.look = look
        self.hearts = hearts
        self.title = title
        self.message = message
        self.action = action
    }

    var body: some View {
        VStack(spacing: AppMetrics.emptyStateSpacing) {
            CappedPebbleMascot(look: look, hearts: hearts, height: Self.mascotHeight)
            words
            if let action {
                button(for: action)
                    .padding(.top, AppMetrics.emptyStateButtonGap)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var words: some View {
        VStack(spacing: AppMetrics.emptyStateTitleSpacing) {
            if let title {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(AppColors.textPrimary)
            }
            Text(message)
                .font(.body)
                .foregroundStyle(AppColors.textSecondary)
        }
    }

    private func button(for action: EmptyStateAction) -> some View {
        Button(action: action.perform) {
            label(for: action)
                .padding(AppMetrics.emptyStateButtonLabelPadding)
        }
        .buttonStyle(PrimaryButtonStyle())
        .accessibilityIdentifier(action.identifier)
    }

    @ViewBuilder
    private func label(for action: EmptyStateAction) -> some View {
        if let systemImage = action.systemImage {
            Label(action.title, systemImage: systemImage)
        } else {
            Text(action.title)
        }
    }
}

#Preview {
    MascotEmptyState(look: PebbleLook(expression: .joyful), hearts: true, message: "All done")
        .padding()
        .background(AppColors.background)
}
