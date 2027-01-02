import SwiftUI

enum HeaderVisibility {
    /// The large title counts as visible while any of it is below the navigation bar.
    static func isVisible(titleMaxY: CGFloat, barMaxY: CGFloat) -> Bool {
        titleMaxY > barMaxY
    }
}

/// The list's name as the screen's large title, beside its coloured tile.
struct ListDetailHeaderView: View {
    let name: String
    let accent: ListAccent
    let onTitleFrameChange: (CGRect) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `onTitleFrameChange` gets the title text's frame in global coordinates.
    init(name: String, accent: ListAccent, onTitleFrameChange: @escaping (CGRect) -> Void = { _ in }) {
        self.name = name
        self.accent = accent
        self.onTitleFrameChange = onTitleFrameChange
    }

    var body: some View {
        layout {
            ListIconTile(systemImage: "cart", accent: accent)
                .accessibilityHidden(true)
            title
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var layout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppMetrics.headerSpacing))
            : AnyLayout(HStackLayout(spacing: AppMetrics.headerSpacing))
    }

    private var title: some View {
        Text(name)
            .font(.title.bold())
            .foregroundStyle(AppColors.textPrimary)
            .multilineTextAlignment(.leading)
            .lineLimit(typeSize.titleLineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .background { titleFrameReader }
    }

    /// Reports on appearing as well: a recycled row can come back with the frame it left with.
    private var titleFrameReader: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            Color.clear
                .onAppear { onTitleFrameChange(frame) }
                .onChange(of: frame) { _, frame in onTitleFrameChange(frame) }
        }
    }
}

/// Decides when the progress card celebrates (Android `ProgressCard`'s `hasInitialized` guard):
/// only on a change from not finished to finished, never for the first value it is shown,
/// so opening a finished list doesn't replay the celebration.
struct ProgressCardCelebration: Equatable {
    private var lastAllDone: Bool?

    /// Feed every value the card shows, starting with the first. Returns whether to celebrate now.
    mutating func update(allDone: Bool) -> Bool {
        defer { lastAllDone = allDone }
        return lastAllDone == false && allDone
    }
}

/// "3 of 7 picked up", percentage badge and progress bar (Android `ProgressCard`).
/// On the transition to finished the card pops from 0.85 back to 1 with a spring, the check
/// pops in with a bouncy spring, the container pulses toward primary and back, and hearts rise from it.
/// The Success haptic is the view model's (`ListDetailViewModel.completionCount`).
struct ProgressCardView: View {
    let total: Int
    let pickedUp: Int

    @State private var celebration = ProgressCardCelebration()
    @State private var cardScale: CGFloat = 1
    @State private var checkScale: CGFloat = 1
    @State private var pulse: Double = 0
    @State private var burstCount = 0

    private var progress: Double { total == 0 ? 0 : Double(pickedUp) / Double(total) }
    private var allDone: Bool { total > 0 && pickedUp == total }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    if allDone {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(AppColors.onPrimaryContainer)
                            .scaleEffect(checkScale)
                            .transition(.scale.combined(with: .opacity))
                    }
                    Text(allDone ? String(localized: .progressAllDone)
                                 : String(localized: .progressPickedUp(pickedUp, total)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(allDone ? AppColors.onPrimaryContainer : AppColors.textPrimary)
                }
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(allDone ? AppColors.onBlushContainer : AppColors.onPrimaryContainer)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(allDone ? AppColors.blushContainer : AppColors.primaryContainer,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppColors.surfaceContainerHighest)
                    Capsule().fill(AppColors.primary)
                        .frame(width: proxy.size.width * progress)
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.25), value: progress)
        }
        .padding(AppMetrics.screenPadding)
        .background {
            // The pulse blends the container toward primary and back (Android `lerp`).
            RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)
                .fill(AppColors.primary.opacity(pulse))
        }
        .cardSurface(allDone ? AppColors.primaryContainer : AppColors.surfaceContainerLow,
                     elevation: .raised, isBordered: !allDone)
        .scaleEffect(cardScale)
        .overlay { HeartBurst(trigger: burstCount) }
        .animation(.easeOut(duration: 0.2), value: allDone)
        .onChange(of: allDone, initial: true) { _, done in
            if celebration.update(allDone: done) {
                celebrate()
            } else if !done {
                // Unticking or re-opening: reset without animating.
                checkScale = 0
                pulse = 0
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func celebrate() {
        burstCount += 1
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            cardScale = 0.85
            checkScale = 0
            pulse = 0
        }
        // Spring.DampingRatioLowBouncy (0.75) and DampingRatioHighBouncy (0.2) at StiffnessMediumLow.
        withAnimation(.interpolatingSpring(stiffness: 1500, damping: 2 * 0.75 * sqrt(1500))) { cardScale = 1 }
        withAnimation(.interpolatingSpring(stiffness: 400, damping: 2 * 0.2 * sqrt(400))) { checkScale = 1 }
        withAnimation(.easeOut(duration: 0.18)) {
            pulse = 1
        } completion: {
            withAnimation(.easeInOut(duration: 0.32)) { pulse = 0 }
        }
    }
}

/// "ACTIVE ITEMS" / "COMPLETED" heading with an optional count pill.
struct SectionHeaderView: View {
    let title: String
    var count: Int?

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(AppColors.primary).frame(width: 6, height: 6)
            Text(title)
                .font(.headline)
                .foregroundStyle(AppColors.primary)
            Spacer()
            if let count {
                Text(.shoppingItemsCount(count))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(AppColors.onPrimaryContainer)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(AppColors.primaryContainer, in: Capsule())
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Shop heading (pin icon, name, rule) or the lighter category heading beneath it.
struct GroupHeaderView: View {
    let title: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(AppColors.primary)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(systemImage == nil ? .subheadline.weight(.medium) : .headline)
                .foregroundStyle(systemImage == nil ? AppColors.textSecondary : AppColors.primary)
            Rectangle().fill(AppColors.outline.opacity(AppMetrics.cardBorderOpacity)).frame(height: AppMetrics.cardBorderWidth)
        }
        .padding(.leading, systemImage == nil ? 28 : 0)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What an item card can do: the tick circle and a swipe right toggle picked up, a tap edits,
/// a swipe left deletes.
struct ItemCardActions {
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    /// The actions of one row of the list detail screen: toggling goes to the view model,
    /// edit and delete are the screen's.
    @MainActor
    static func forItem(_ item: ShoppingItem, in model: ListDetailViewModel,
                        onEdit: @escaping () -> Void, onDelete: @escaping () -> Void) -> ItemCardActions {
        ItemCardActions(onToggle: { model.tick(item.id) }, onEdit: onEdit, onDelete: onDelete)
    }

    /// The swipeable card the screen shows for an item that looks `isPickedUp`: swipe right
    /// toggles, swipe left deletes. The screen and the tests both build the row through here.
    @MainActor
    func card<Content: View>(isPickedUp: Bool, haptics: any HapticPlaying = SystemHapticPlayer(),
                             @ViewBuilder content: () -> Content) -> SwipeableCard<Content> {
        // SwipeableCard plays the swipe's own haptic; the tick circle plays its own.
        SwipeableCard(
            onSwipeLeft: onDelete,
            onSwipeRight: onToggle,
            rightIcon: isPickedUp ? "arrow.uturn.backward" : "checkmark",
            leftActionName: .actionDelete,
            rightActionName: isPickedUp ? .itemMarkNotPickedUp : .itemMarkPickedUp,
            haptics: haptics,
            content: content)
    }
}

/// One item: tick circle, name, italic note, quantity and category chips (Android `ShoppingItemCard`).
/// Tapping the card (not the circle) opens the editor.
struct ItemCardView: View {
    let item: ShoppingItem
    /// The look. `item.isPickedUp` lags behind it while a tick is pending.
    let isPickedUp: Bool
    let onTick: () -> Void
    var onEdit: () -> Void = {}
    var boughtHint: BoughtHintMenu?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            Button(action: onTick) {
                TickCircle(isPickedUp: isPickedUp)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -7)
            .accessibilityLabel(isPickedUp ? Text(.itemMarkNamedNotPickedUp(item.name))
                                           : Text(.itemMarkNamedPickedUp(item.name)))
            // Its own container, or the card's default action would replace the tick's for VoiceOver.
            .accessibilityElement(children: .contain)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(isPickedUp ? .regular : .medium))
                    .strikethrough(isPickedUp)
                    .foregroundStyle(AppColors.textPrimary.opacity(isPickedUp ? 0.45 : 1))
                    .lineLimit(typeSize.nameLineLimit)
                if !isPickedUp { boughtHint }
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.footnote.italic())
                        .foregroundStyle(AppColors.textSecondary.opacity(isPickedUp ? 0.5 : 1))
                        .lineLimit(2)
                }
                if !isPickedUp {
                    HStack(spacing: 6) {
                        if !item.quantity.isEmpty {
                            ChipView(text: String(localized: .shoppingItemsQuantityChip(item.quantity)),
                                     fill: AppColors.secondaryContainer, content: AppColors.onSecondaryContainer)
                        }
                        if let category = item.categoryName {
                            ChipView(text: category,
                                     fill: AppColors.tertiaryContainer, content: AppColors.onTertiaryContainer)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .cardSurface(isPickedUp ? AppColors.surfaceContainer : AppColors.surfaceContainerLow,
                     radius: AppMetrics.tileRadius,
                     elevation: isPickedUp ? .flat : .card,
                     isBordered: !isPickedUp)
        .animation(ListDetailMotion.tickFade(reduceMotion: reduceMotion), value: isPickedUp)
        .contentShape(RoundedRectangle(cornerRadius: AppMetrics.tileRadius, style: .continuous))
        .pressFeedback(onTap: onEdit)
        .accessibilityAction(named: Text(.actionEdit), onEdit)
    }
}

private struct TickCircle: View {
    let isPickedUp: Bool
    @State private var scale: CGFloat = 1
    @State private var popTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(isPickedUp ? AppColors.primary : AppColors.surface)
            if isPickedUp {
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(AppColors.onPrimary)
            } else {
                Circle().strokeBorder(AppColors.outline, lineWidth: 1)
            }
        }
        .frame(width: 30, height: 30)
        .scaleEffect(scale)
        .onChange(of: isPickedUp) { pop() }
    }

    private func pop() {
        popTask?.cancel()
        scaleCircle(to: ListDetailMotion.tickPeakScale(reduceMotion: reduceMotion))
        popTask = Task {
            try? await Task.sleep(for: ListDetailMotion.tickPeakHold)
            guard !Task.isCancelled else { return }
            scaleCircle(to: 1)
        }
    }

    private func scaleCircle(to newScale: CGFloat) {
        withAnimation(ListDetailMotion.tickPop(reduceMotion: reduceMotion)) { scale = newScale }
    }
}

struct ChipView: View {
    let text: String
    let fill: Color
    let content: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(content)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(content.opacity(0.15), lineWidth: 0.5)
            }
    }
}

/// Bottom snackbar offering to undo a delete.
struct UndoSnackbar: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        Snackbar(message: message, actionTitle: String(localized: .undo), action: onUndo, lineLimit: 1)
    }
}

/// Empty-list state shown instead of the item list (Android `FirstItemPrompt`).
struct FirstItemPromptView: View {
    let onAddItem: () -> Void

    var body: some View {
        MascotEmptyState(look: PebbleLook(tone: .mist),
                         title: String(localized: .shoppingItemsListCreated),
                         message: String(localized: .shoppingItemsAddFirst),
                         action: EmptyStateAction(title: String(localized: .shoppingItemsAddFirstButton),
                                                  systemImage: "plus",
                                                  identifier: "add-first-item-button",
                                                  perform: onAddItem))
            .padding(.horizontal, 32)
            .padding(.vertical, AppMetrics.screenPadding)
            .frame(maxHeight: .infinity)
    }
}
