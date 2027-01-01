import SwiftUI

/// The "Join a shared list" sheet (Android `JoinListDialog`). A sheet like
/// `CreateListDialog`, because an alert's text field can't normalise the code or show the error.
struct JoinListDialog: View {
    /// The code, owned by `ListsViewModel` so reopening starts empty.
    let model: JoinListViewModel
    /// What the field shows. Every edit is normalised and written back here, so the field never
    /// holds a seventh character, a space or a lowercase letter.
    @State private var text = ""
    @FocusState private var isFocused: Bool
    /// Why the last join failed, shown under the field.
    let error: String?
    /// A join is running: Join stays disabled until it ends.
    let isJoining: Bool
    let onDismiss: () -> Void
    let onJoin: (String) -> Void

    var body: some View {
        FittedSheet(title: JoinListCopy.title) {
            codeField
        } actions: {
            SheetActionRow {
                Button(JoinListCopy.cancel, action: onDismiss)
                    .buttonStyle(OutlinedButtonStyle())
                    .accessibilityIdentifier("join.cancel")
            } confirm: {
                Button(JoinListCopy.join, action: join)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!model.isJoinEnabled(isJoining: isJoining))
                    .accessibilityIdentifier("join.confirm")
            }
        }
        .onAppear {
            text = model.code
            isFocused = true
        }
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: AppMetrics.fieldLabelSpacing) {
            Text(JoinListCopy.fieldLabel)
                .font(.caption)
                .foregroundStyle(error == nil ? AppColors.textSecondary : AppColors.error)
                .accessibilityHidden(true)
            TextField(JoinListCopy.fieldLabel, text: $text, prompt: Text(JoinListCopy.placeholder))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($isFocused)
                .submitLabel(.join)
                .onSubmit(join)
                .accessibilityLabel(JoinListCopy.fieldLabel)
                .accessibilityIdentifier("join.codeField")
                .onChange(of: text) { _, new in
                    model.updateCode(new)
                    if text != model.code { text = model.code }
                }
                .modifier(FieldChrome(isError: error != nil))
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(AppColors.error)
                    .accessibilityIdentifier("join.error")
            }
        }
    }

    private func join() {
        guard model.isJoinEnabled(isJoining: isJoining) else { return }
        onJoin(model.code)
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        JoinListDialog(model: JoinListViewModel(), error: nil, isJoining: false, onDismiss: {}, onJoin: { _ in })
    }
}
