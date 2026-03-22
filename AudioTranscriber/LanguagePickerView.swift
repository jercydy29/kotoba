import SwiftUI

struct LanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List(SupportedLanguage.allCases) { language in
                Button {
                    selectedLanguage = language.rawValue
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Text(language.flag)
                            .font(.system(size: 24))
                        Text(language.displayName)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        if language.rawValue == selectedLanguage {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.vermillion)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("Input Language")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
