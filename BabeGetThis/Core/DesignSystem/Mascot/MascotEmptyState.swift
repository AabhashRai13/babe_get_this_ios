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
        VStack(spacing: AppMetrics.sheetSpacing) {
            CappedPebbleMascot(look: look, hearts: hearts, height: Self.mascotHeight)
            words
            if let action {
                button(for: action)
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var words: some View {
        VStack(spacing: 8) {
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
                .padding(8)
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

/// A pebble whose height follows the text size, up to the first accessibility size, so it never
/// crowds out the words and buttons under it.
struct CappedPebbleMascot: View {
    let look: PebbleLook
    var hearts = false
    let height: CGFloat

    var body: some View {
        ScaledPebbleMascot(look: look, hearts: hearts, height: height)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Apart from `CappedPebbleMascot` because a view's own `@ScaledMetric` ignores a cap set in its body.
private struct ScaledPebbleMascot: View {
    private let look: PebbleLook
    private let hearts: Bool
    @ScaledMetric private var height: CGFloat

    init(look: PebbleLook, hearts: Bool, height: CGFloat) {
        self.look = look
        self.hearts = hearts
        _height = ScaledMetric(wrappedValue: height, relativeTo: .largeTitle)
    }

    var body: some View {
        PebbleMascot(look, hearts: hearts)
            .frame(height: height)
    }
}

#Preview {
    MascotEmptyState(look: PebbleLook(expression: .joyful), hearts: true, message: "All done")
        .padding()
        .background(AppColors.background)
}
