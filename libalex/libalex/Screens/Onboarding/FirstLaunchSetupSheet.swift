import SwiftUI

struct FirstLaunchSetupSheet: View {
  @Environment(\.appTheme) private var theme
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var preferences = UserPreferences.shared

  @State private var didRestoreFromCloud = false

  private let skipOptions: [Double] = [5, 10, 15, 30, 60, 90]
  private let imageCacheOptions: [Int] = [250, 500, 1024, 2048, 5120, 0]

  private var cloudSyncBinding: Binding<Bool> {
    Binding(
      get: { preferences.iCloudSyncEnabled },
      set: { enabled in
        if enabled {
          let shouldRestore = !didRestoreFromCloud && preferences.hasCloudPreferences
          preferences.enableCloudSync(preferCloud: shouldRestore)
          if shouldRestore {
            didRestoreFromCloud = true
            Toast(success: "Settings restored from iCloud").show()
          }
        } else {
          preferences.disableCloudSync()
        }
      }
    )
  }

  private func formatCacheLimit(_ mb: Int) -> String {
    if mb == 0 {
      return String(localized: "Unlimited")
    }
    if mb >= 1024 && mb % 1024 == 0 {
      return "\(mb / 1024) GB"
    }
    return "\(mb) MB"
  }

  private func finishSetup() {
    preferences.hasCompletedInitialSetup = true
    dismiss()
  }

  var body: some View {
    NavigationStack {
      Form {
        if preferences.hasCloudPreferences && !didRestoreFromCloud {
          Section {
            VStack(alignment: .leading, spacing: 12) {
              PreferenceRow(
                systemImage: "icloud.and.arrow.down",
                tint: .blue,
                title: "iCloud Preferences Found",
                subtitle: "Restore your saved preferences from iCloud."
              )

              Button {
                preferences.enableCloudSync(preferCloud: true)
                didRestoreFromCloud = true
                Toast(success: "Settings restored from iCloud").show()
              } label: {
                Text("Restore from iCloud")
                  .font(.subheadline)
                  .fontWeight(.semibold)
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 4)
            .listRowBackground(theme.colors.background.card)
          }
        }

        Section {
          Toggle(isOn: cloudSyncBinding) {
            PreferenceRow(
              systemImage: "icloud.fill",
              tint: .blue,
              title: "Sync Settings with iCloud",
              subtitle: "Back up non-server preferences across installs and devices"
            )
          }
          .listRowBackground(theme.colors.background.card)
        } header: {
          Text("iCloud Backup")
        }

        Section {
          Picker(selection: $preferences.appTheme) {
            ForEach(AppTheme.allCases, id: \.self) { appTheme in
              Text(appTheme.displayText).tag(appTheme)
            }
          } label: {
            PreferenceRow(
              systemImage: "paintpalette",
              tint: .pink,
              title: "Theme"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Picker(selection: $preferences.colorScheme) {
            ForEach(ColorSchemeMode.allCases, id: \.self) { mode in
              Text(mode.displayText).tag(mode)
            }
          } label: {
            PreferenceRow(
              systemImage: "circle.lefthalf.filled",
              tint: .indigo,
              title: "Appearance"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Picker(selection: $preferences.playerBackgroundStyle) {
            ForEach(PlayerBackgroundStyle.allCases, id: \.self) { style in
              Text(style.displayText).tag(style)
            }
          } label: {
            PreferenceRow(
              systemImage: "rectangle.fill",
              tint: .purple,
              title: "Player Background"
            )
          }
          .listRowBackground(theme.colors.background.card)
        } header: {
          Text("Appearance")
        }

        Section {
          Picker(selection: $preferences.skipBackwardInterval) {
            ForEach(skipOptions, id: \.self) { seconds in
              Text("\(Int(seconds))s").tag(seconds)
            }
          } label: {
            PreferenceRow(
              systemImage: "gobackward",
              tint: .blue,
              title: "Skip Backward"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Picker(selection: $preferences.skipForwardInterval) {
            ForEach(skipOptions, id: \.self) { seconds in
              Text("\(Int(seconds))s").tag(seconds)
            }
          } label: {
            PreferenceRow(
              systemImage: "goforward",
              tint: .blue,
              title: "Skip Forward"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Toggle(isOn: $preferences.wavyProgressBar) {
            PreferenceRow(
              systemImage: "water.waves",
              tint: .teal,
              title: "Wavy Progress Bar",
              subtitle: "Animate a wavy scrubber while playing"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Toggle(isOn: $preferences.lockScreenAllowPlaybackPositionChange) {
            PreferenceRow(
              systemImage: "slider.horizontal.below.rectangle",
              tint: .orange,
              title: "Lock Screen Seeking",
              subtitle: "Allow dragging the Lock Screen progress bar"
            )
          }
          .listRowBackground(theme.colors.background.card)
        } header: {
          Text("Playback & Lock Screen")
        }

        Section {
          Toggle(isOn: $preferences.collapseSeriesInLibrary) {
            PreferenceRow(
              systemImage: "square.stack.3d.up",
              tint: .purple,
              title: "Collapse Series in Library",
              subtitle: "Group books from the same series together"
            )
          }
          .listRowBackground(theme.colors.background.card)

          Picker(selection: $preferences.maxImageCacheMB) {
            ForEach(imageCacheOptions, id: \.self) { mb in
              Text(formatCacheLimit(mb)).tag(mb)
            }
          } label: {
            PreferenceRow(
              systemImage: "sparkles",
              tint: .purple,
              title: "Image Cache Limit"
            )
          }
          .onChange(of: preferences.maxImageCacheMB) { _, newValue in
            StorageManager.shared.updateImageCacheLimit(megabytes: newValue)
          }
          .listRowBackground(theme.colors.background.card)
        } header: {
          Text("Library & Cache")
        }
      }
      .scrollContentBackground(.hidden)
      .background(theme.colors.background.page.ignoresSafeArea())
      .navigationTitle("Quick Setup")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Skip", action: finishSetup)
        }
      }
      .safeAreaInset(edge: .bottom) {
        Button(action: finishSetup) {
          Text("Continue")
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(theme.colors.background.page.ignoresSafeArea())
      }
      .onDisappear {
        preferences.hasCompletedInitialSetup = true
      }
    }
  }
}

#Preview {
  FirstLaunchSetupSheet()
}
