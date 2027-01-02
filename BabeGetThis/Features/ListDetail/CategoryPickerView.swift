import SwiftUI

/// Searchable category field for the add/edit item sheet (Android's category dropdown):
/// a search field, then None, the matching categories (or a no-match message), and Other.
struct CategoryPickerView: View {
    @Bindable var picker: CategoryPickerModel
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppMetrics.fieldPadding) {
            HStack {
                if picker.isCreatingNewCategory {
                    Text(CategoryPickerModel.otherTitle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(Text(.shoppingItemsCategory))
                        .accessibilityValue(CategoryPickerModel.otherTitle)
                } else {
                    TextField(String(localized: .shoppingItemsCategory), text: Binding(
                        get: { picker.searchText },
                        set: { if picker.searchChanged($0) { isExpanded = true } }),
                        prompt: Text(CategoryPickerModel.searchPlaceholder))
                        .accessibilityLabel(Text(.shoppingItemsCategory))
                        .accessibilityIdentifier("add-item-category")
                }
                Button {
                    isExpanded.toggle()
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .frame(minWidth: AppMetrics.minTapTarget, minHeight: AppMetrics.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                // The tap target reaches into the box's padding, so the field stays one line tall.
                .padding(.vertical, -AppMetrics.fieldPadding)
                .accessibilityLabel(isExpanded ? Text(.categoryHideOptions) : Text(.categoryShowOptions))
            }
            if isExpanded {
                VStack(alignment: .leading, spacing: 0) { options }
            }
            if picker.isCreatingNewCategory {
                TextField(CategoryPickerModel.newCategoryLabel, text: $picker.newCategoryName)
                    .accessibilityLabel(CategoryPickerModel.newCategoryLabel)
                    .accessibilityIdentifier("add-item-new-category")
            }
        }
    }

    @ViewBuilder
    private var options: some View {
        optionRow(CategoryPickerModel.noneTitle, isSelected: picker.selection == .none) {
            picker.selectNone()
            isExpanded = false
        }
        if let message = picker.noMatchMessage {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppColors.textSecondary)
                .padding(.vertical, AppMetrics.optionRowPadding)
        } else {
            ForEach(picker.filteredCategories) { category in
                optionRow(category.name, isSelected: picker.selection == .category(category.id)) {
                    picker.select(category)
                    isExpanded = false
                }
            }
        }
        optionRow(CategoryPickerModel.otherTitle, isSelected: picker.selection == .other) {
            picker.selectOther()
            isExpanded = false
        }
    }

    private func optionRow(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, AppMetrics.optionRowPadding)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver says which option is the current choice.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
