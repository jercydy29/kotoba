import SwiftUI

struct SettingsView: View {
    @AppStorage("isSubscribed") private var isSubscribed = true
    @AppStorage("showCorrectedEnglish") private var showCorrectedEnglish = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [.vermillion, .deepVermillion],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Transcriber")
                                .font(.system(size: 18, weight: .bold))
                            Text("Speech to Japanese Translation")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                }

                Section {
                    Toggle("Corrected English", isOn: $showCorrectedEnglish)
                } header: {
                    Label("Display", systemImage: "eye")
                } footer: {
                    Text("Show the corrected English section in translation results.")
                }

                Section {
                    Toggle("Vocabulary", isOn: $isSubscribed)
                } header: {
                    Label("Subscription", systemImage: "star.fill")
                } footer: {
                    Text("Shows key vocabulary from translations. Will be locked behind subscription later.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .tint(.vermillion)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

#Preview {
    SettingsView()
        .preferredColorScheme(.dark)
}
