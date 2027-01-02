import SwiftUI

/// Add-item sheet: name and quantity required, then category, shop and note (Android `AddItemDialog`).
/// Labels and placeholders are Android's `strings.xml` copy.
struct AddItemSheet: View {
    /// Saves the draft (adds, or edits when `editing` is set); returns whether it was saved.
    let onAdd: @MainActor (ItemDraft, CategoryPickerModel) async -> Bool
    private let isEditMode: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ItemDraft
    @State private var picker: CategoryPickerModel
    @State private var isSaving = false
    @FocusState private var isNameFocused: Bool

    /// Pass `editing` to open pre-filled in edit mode ("Edit Item" / "Save"), like Android's `editingItem`.
    /// `categorySource` creates the custom category when "Other" is picked.
    init(editing item: ShoppingItem? = nil, categorySource: (any CategoryPickerSource)? = nil,
         onAdd: @escaping @MainActor (ItemDraft, CategoryPickerModel) async -> Bool) {
        self.onAdd = onAdd
        isEditMode = item != nil
        _picker = State(initialValue: CategoryPickerModel(selectedId: item?.categoryId, source: categorySource))
        _draft = State(initialValue: item.map { ItemDraft(editing: $0) } ?? ItemDraft())
    }

    var body: some View {
        FittedSheet(title: title) {
            VStack(spacing: AppMetrics.sheetSpacing) {
                nameField
                quantityField
                categoryField
                shopField
                noteField
            }
        } actions: {
            SheetActionRow {
                Button(.cancel) { dismiss() }
                    .buttonStyle(OutlinedButtonStyle())
            } confirm: {
                confirmButton
            }
        }
        .onAppear { isNameFocused = !isEditMode }
        // Every category, live (Android `getAllCategories`), so custom ones are offered too.
        .task { await picker.observeCategories() }
    }

    private var title: String {
        isEditMode ? String(localized: .shoppingItemsEditTitle) : String(localized: .shoppingItemsAddTitle)
    }

    private var nameField: some View {
        IconField(systemImage: "cart", label: String(localized: .shoppingItemsNameHint), counter: draft.nameCounter) {
            TextField(String(localized: .shoppingItemsNameHint), text: $draft.name)
                .focused($isNameFocused)
                .accessibilityIdentifier("add-item-name")
        }
        .onChange(of: draft.name) { _, new in
            if new.count > ItemDraft.nameLimit { draft.name = String(new.prefix(ItemDraft.nameLimit)) }
        }
    }

    private var quantityField: some View {
        IconField(systemImage: "number", label: String(localized: .shoppingItemsQuantityHint)) {
            TextField(String(localized: .shoppingItemsQuantityHint), text: $draft.quantity,
                      prompt: Text(.shoppingItemsQuantityPlaceholder))
                .accessibilityIdentifier("add-item-quantity")
        }
    }

    private var categoryField: some View {
        IconField(systemImage: "tag", label: String(localized: .shoppingItemsCategory), labelsField: false) {
            CategoryPickerView(picker: picker)
        }
    }

    private var shopField: some View {
        IconField(systemImage: "storefront", label: String(localized: .shoppingItemsShop), counter: draft.shopCounter) {
            TextField(String(localized: .shoppingItemsShop), text: $draft.shop,
                      prompt: Text(.shoppingItemsShopPlaceholder))
        }
        .onChange(of: draft.shop) { _, new in
            if new.count > ItemDraft.shopLimit { draft.shop = String(new.prefix(ItemDraft.shopLimit)) }
        }
    }

    private var noteField: some View {
        IconField(systemImage: "pencil", label: String(localized: .shoppingItemsNote), counter: draft.noteCounter) {
            TextField(String(localized: .shoppingItemsNote), text: $draft.note,
                      prompt: Text(.shoppingItemsNotePlaceholder), axis: .vertical)
        }
        .onChange(of: draft.note) { _, new in
            if new.count > ItemDraft.noteLimit { draft.note = String(new.prefix(ItemDraft.noteLimit)) }
        }
    }

    private var confirmButton: some View {
        Button(action: save) {
            if isEditMode {
                Text(.save)
            } else {
                Label(.add, systemImage: "plus")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!draft.isValid || isSaving)
        .accessibilityIdentifier("add-item-confirm")
    }

    private func save() {
        isSaving = true
        Task {
            // Android keeps the dialog open when the save fails.
            if await onAdd(draft, picker) { dismiss() }
            isSaving = false
        }
    }
}
