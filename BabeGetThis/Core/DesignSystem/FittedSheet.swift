import SwiftUI

/// Which height a sheet opens at, from how tall its content is.
enum FittedSheetSizing {
    static func detent(contentHeight: CGFloat, maxHeight: CGFloat) -> PresentationDetent {
        guard contentHeight > 0 else { return .medium }
        return contentHeight <= maxHeight ? .height(contentHeight.rounded(.up)) : .large
    }

    /// Sub-point differences are layout noise; following them could resize the sheet forever.
    static func accepts(_ measured: CGFloat, replacing current: CGFloat) -> Bool {
        abs(measured - current) >= 1
    }
}

extension EnvironmentValues {
    /// The tallest a fitted sheet may be before it opens large, set by `RootView`.
    @Entry var fittedSheetMaxHeight: CGFloat = .infinity
}

/// How much of a sheet's bottom its pinned actions take, so a message drawn over the sheet can
/// sit above them. Zero for a sheet without pinned actions.
struct PinnedActionsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// A sheet as tall as its content: a pinned title, content that scrolls when it has to, and
/// actions pinned at the bottom, above the keyboard.
struct FittedSheet<Content: View, Actions: View>: View {
    @Environment(\.fittedSheetMaxHeight) private var maxHeight
    @State private var naturalHeights = NaturalHeights()
    @State private var fittedHeight: CGFloat = 0

    private let title: String?
    private let content: Content
    private let actions: Actions

    init(title: String? = nil, @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 0) {
            if let title { pinnedTitle(title) }
            scrollingContent
        }
        .onChange(of: naturalHeights.total, initial: true) { _, total in fit(to: total) }
        .preference(key: PinnedActionsHeightKey.self, value: naturalHeights.actions)
        .presentationDetents([FittedSheetSizing.detent(contentHeight: fittedHeight, maxHeight: maxHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(AppMetrics.sheetRadius)
        .presentationBackground(AppColors.surface)
    }

    private func pinnedTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(AppColors.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, AppMetrics.sheetPadding)
            .padding(.top, AppMetrics.sheetPadding)
            .padding(.bottom, AppMetrics.sheetSpacing)
            .keepsNaturalHeight { naturalHeights.title = $0 }
    }

    private var scrollingContent: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity)
                .padding(.horizontal, AppMetrics.sheetPadding)
                .padding(.top, title == nil ? AppMetrics.sheetPadding : 0)
                .padding(.bottom, hasActions ? 0 : AppMetrics.sheetPadding)
                .keepsNaturalHeight { naturalHeights.content = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasActions { pinnedActions }
        }
    }

    private var pinnedActions: some View {
        actions
            .frame(maxWidth: .infinity)
            .padding(.horizontal, AppMetrics.sheetPadding)
            .padding(.top, AppMetrics.sheetSpacing)
            .padding(.bottom, AppMetrics.sheetPadding)
            .background(AppColors.surface)
            .keepsNaturalHeight { naturalHeights.actions = $0 }
    }

    private var hasActions: Bool { Actions.self != EmptyView.self }

    private func fit(to total: CGFloat) {
        guard FittedSheetSizing.accepts(total, replacing: fittedHeight) else { return }
        fittedHeight = total
    }
}

extension FittedSheet where Actions == EmptyView {
    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, content: content, actions: { EmptyView() })
    }
}

private struct NaturalHeights {
    var title: CGFloat = 0
    var content: CGFloat = 0
    var actions: CGFloat = 0

    var total: CGFloat { title + content + actions }
}

private extension View {
    /// Never squeezed by a shorter sheet or the keyboard, so the height reported is always the
    /// view's own.
    func keepsNaturalHeight(onChange report: @escaping (CGFloat) -> Void) -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in report(height) }
                }
            }
    }
}

/// Two buttons side by side; stacked, confirm first, at the accessibility text sizes.
struct SheetActionRow<Cancel: View, Confirm: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let cancel: Cancel
    private let confirm: Confirm

    init(@ViewBuilder cancel: () -> Cancel, @ViewBuilder confirm: () -> Confirm) {
        self.cancel = cancel()
        self.confirm = confirm()
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(spacing: AppMetrics.sheetSpacing) {
                confirm
                cancel
            }
        } else {
            HStack(spacing: AppMetrics.sheetSpacing) {
                cancel
                confirm
            }
        }
    }
}
