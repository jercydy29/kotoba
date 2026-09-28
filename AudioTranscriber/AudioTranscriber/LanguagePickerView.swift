import SwiftUI

struct LanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss
    @State private var showDictionarySheet = false

    var body: some View {
        NavigationView {
            ZStack {
                KotobaTheme.canvas
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        KotobaPageHeader("Input language") {
                            Button("Done") { dismiss() }
                                .buttonStyle(.kotobaTertiary)
                        }
                        Text("The language you speak or type before translating to Japanese.")
                            .kotobaFont(.meta)
                            .foregroundStyle(KotobaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .kotobaPageInsets()
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                    List(SupportedLanguage.allCases) { language in
                        let isSelected = language.rawValue == selectedLanguage
                        Button {
                            selectedLanguage = language.rawValue
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Text(language.displayName)
                                    .kotobaFont(.listTitle, weight: isSelected ? .semibold : .medium)
                                    .foregroundStyle(KotobaTheme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(language.flag)
                                    .kotobaFont(.listTitle)
                                    .accessibilityHidden(true)
                                Spacer(minLength: 8)
                                if isSelected {
                                    KotobaSymbol(.check, size: 18)
                                        .foregroundStyle(KotobaTheme.textPrimary)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(KotobaPressStyle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(language.displayName)
                        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                        .listRowBackground(isSelected ? KotobaTheme.surfaceSelected : KotobaTheme.canvas)
                        .listRowSeparatorTint(KotobaTheme.separator)
                        .listRowInsets(EdgeInsets(top: 0, leading: KotobaTheme.pageInset, bottom: 0, trailing: KotobaTheme.pageInset))
                    }
                    .dictionaryAccess(isPresented: $showDictionarySheet)
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
    }
}
