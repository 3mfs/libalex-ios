import CoreNFC
import SwiftUI

struct AdvancedPreferencesView: View {
  @Environment(\.appTheme) var theme
  @ObservedObject var preferences = UserPreferences.shared

  @State private var showRestoreOrOverwriteAlert = false
  @State private var showPurgeCloudConfirmation = false

  private var cloudSyncBinding: Binding<Bool> {
    Binding(
      get: { preferences.iCloudSyncEnabled },
      set: { enabled in
        if enabled {
          preferences.cloud?.synchronize()
          if preferences.hasCloudPreferences {
            showRestoreOrOverwriteAlert = true
          } else {
            preferences.enableCloudSync(preferCloud: false)
          }
        } else {
          preferences.disableCloudSync()
        }
      }
    )
  }

  var body: some View {
    Form {
      Section {
        Toggle(isOn: cloudSyncBinding) {
          PreferenceRow(
            systemImage: "icloud.fill",
            tint: .blue,
            title: "iCloud Sync"
          )
        }
        .listRowBackground(theme.colors.background.card)

        if preferences.hasCloudPreferences || preferences.iCloudSyncEnabled {
          Button(role: .destructive) {
            showPurgeCloudConfirmation = true
          } label: {
            Text("Clear iCloud Preferences")
              .font(.subheadline)
              .fontWeight(.semibold)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .buttonStyle(.plain)
          .foregroundStyle(.red)
          .listRowBackground(theme.colors.background.card)
        }
      } header: {
        Text("iCloud")
      } footer: {
        Text("Sync your preferences across all your devices using iCloud.")
          .font(.caption)
      }

      if NFCNDEFReaderSession.readingAvailable {
        Section {
          Toggle(isOn: $preferences.showNFCTagWriting) {
            PreferenceRow(
              systemImage: "wave.3.right",
              tint: .indigo,
              title: "NFC Tag Writing"
            )
          }
          .listRowBackground(theme.colors.background.card)
        } header: {
          Text("NFC")
        } footer: {
          Text("Show option in book details menu to write book information to NFC tags for quick playback access.")
            .font(.caption)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(theme.colors.background.page.ignoresSafeArea())
    .navigationTitle("Advanced")
    .alert("iCloud Preferences Found", isPresented: $showRestoreOrOverwriteAlert) {
      Button("Restore from iCloud") {
        preferences.enableCloudSync(preferCloud: true)
        Toast(success: "Settings restored from iCloud").show()
      }
      Button("Keep Local Settings") {
        preferences.enableCloudSync(preferCloud: false)
        Toast(success: "iCloud sync enabled").show()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Would you like to restore your saved preferences from iCloud or overwrite them with your current settings?")
    }
    .alert("Clear iCloud Preferences?", isPresented: $showPurgeCloudConfirmation) {
      Button("Cancel", role: .cancel) {}
      Button("Clear", role: .destructive) {
        preferences.purgeCloud()
        preferences.disableCloudSync()
        Toast(success: "iCloud preferences cleared").show()
      }
    } message: {
      Text("This removes your backed-up preferences from iCloud and turns off iCloud Sync on this device.")
    }
  }
}

#Preview {
  NavigationStack {
    AdvancedPreferencesView()
  }
}
