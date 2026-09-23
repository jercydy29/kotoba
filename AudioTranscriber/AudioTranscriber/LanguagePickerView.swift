import SwiftUI

struct LanguagePickerView: View {
    @Binding var selectedLanguage: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showDictionarySheet = false

    private var customHeader: some View {
        ZStack {
            Text("Input Language")
                .font(AppTypography.ui(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))

            HStack {
                Spacer()
                Button(action: { dismiss() }) {
                    Text("Done")
                        .font(AppTypography.ui(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryIconColor(for: colorScheme))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .iconSurface(
                            colorScheme: colorScheme,
                            shape: Capsule(),
                            tint: AppTheme.iconGlassTint(for: colorScheme),
                            interactive: false
                        )
                        .overlay {
                            Capsule().strokeBorder(AppTheme.chromeStroke(for: colorScheme), lineWidth: 0.75)
                        }
                        .shadow(color: AppTheme.surfaceShadow(for: colorScheme), radius: 8, y: 4)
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
                                    .font(AppTypography.ui(size: 16, weight: .medium))
                                    .foregroundColor(.primary)
                                Spacer()
                                if language.rawValue == selectedLanguage {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.brandPrimary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 4)
                            .background(
                                AppTheme.cardFill(for: colorScheme),
                                in: RoundedRectangle(cornerRadius: 16)
                            )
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
