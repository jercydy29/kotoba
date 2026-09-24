import SwiftUI

struct LanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showDictionarySheet = false

    private var languageCardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.94)
    }

    private var languageCardBorder: Color {
        AppTheme.surfaceBorder(for: colorScheme)
    }

    private var customHeader: some View {
        ZStack {
            Text("Input Language")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))

            HStack {
                Spacer()
                Button(action: { dismiss() }) {
                    Text("Done")
                        .font(AppTypography.ui(size: 16, relativeTo: .body, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(AppTheme.subtleAccentFill(for: colorScheme), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 44)
    }

    var body: some View {
        NavigationView {
            ZStack {
                AppThemeBackground()

                VStack(spacing: 0) {
                    customHeader
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    List(SupportedLanguage.allCases) { language in
                        Button {
                            selectedLanguage = language.rawValue
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Text(language.flag)
                                    .font(.system(size: 24))
                                Text(language.displayName)
                                    .font(AppTypography.ui(size: 16, relativeTo: .body, weight: .medium))
                                    .foregroundColor(.primary)
                                Spacer()
                                if language.rawValue == selectedLanguage {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.brandPrimary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                language.rawValue == selectedLanguage
                                    ? AppTheme.subtleAccentFill(for: colorScheme).opacity(colorScheme == .dark ? 0.68 : 0.72)
                                    : languageCardFill,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(
                                        language.rawValue == selectedLanguage
                                            ? Color.brandSecondary.opacity(colorScheme == .dark ? 0.42 : 0.30)
                                            : languageCardBorder,
                                        lineWidth: 0.8
                                    )
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    }
                    .dictionaryAccess(isPresented: $showDictionarySheet)
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationBarHidden(true)
            .tint(.brandSecondary)
        }
    }
}
