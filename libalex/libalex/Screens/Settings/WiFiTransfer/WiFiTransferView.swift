import API
import LucidePlus
import Models
import NukeUI
import Observation
import SwiftUI
import UIKit

@Observable
@MainActor
final class WiFiTransferViewModel {
  var serverState: WiFiUploadServer.State = .stopped
  var uploadProgress: WiFiUploadServer.UploadProgress?
  var isImporting = false
  var importedBooks: [LocalBook] = []
  var copiedAddress = false

  private let server = WiFiUploadServer()
  private var booksObservation: Task<Void, Never>?

  var serverURL: String? {
    if case .running(let url) = serverState {
      return url
    }
    return nil
  }

  var isRunning: Bool {
    if case .running = serverState { return true }
    if case .starting = serverState { return true }
    return false
  }

  init() {
    server.onStateChange = { [weak self] state in
      Task { @MainActor [weak self] in
        self?.serverState = state
        UIApplication.shared.isIdleTimerDisabled = (state != .stopped) && {
          if case .failed = state { return false }
          return true
        }()
      }
    }
    server.onUploadProgress = { [weak self] progress in
      Task { @MainActor [weak self] in
        self?.uploadProgress = progress
      }
    }
    server.onImportingChange = { [weak self] importing in
      Task { @MainActor [weak self] in
        self?.isImporting = importing
      }
    }
    server.onBooksChanged = { [weak self] in
      Task { @MainActor [weak self] in
        self?.refreshImportedBooks()
      }
    }
  }

  func onAppear() {
    startObservingBooks()
    server.start()
  }

  func onDisappear() {
    booksObservation?.cancel()
    booksObservation = nil
    server.stop()
    UIApplication.shared.isIdleTimerDisabled = false
  }

  func toggleServer() {
    if isRunning {
      server.stop()
    } else {
      server.start()
    }
  }

  func copyAddress() {
    guard let serverURL else { return }
    UIPasteboard.general.string = serverURL
    copiedAddress = true
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(1.5))
      self?.copiedAddress = false
    }
  }

  func deleteBook(_ book: LocalBook) {
    LocalBookImporter.deleteImportedBook(bookID: book.bookID)
    refreshImportedBooks()
  }

  private func refreshImportedBooks() {
    let books = (try? LocalBook.fetchAll()) ?? []
    importedBooks = books
      .filter(\.isLocalImport)
      .sorted { $0.createdAt > $1.createdAt }
  }

  private func startObservingBooks() {
    refreshImportedBooks()
    booksObservation?.cancel()
    booksObservation = Task { [weak self] in
      for await books in LocalBook.observeAll() {
        guard !Task.isCancelled, let self else { break }
        self.importedBooks = books
          .filter(\.isLocalImport)
          .sorted { $0.createdAt > $1.createdAt }
      }
    }
  }
}

struct WiFiTransferView: View {
  @Environment(\.appTheme) private var theme
  @State private var model = WiFiTransferViewModel()

  var body: some View {
    Form {
      serverSection

      if model.uploadProgress != nil || model.isImporting {
        transferSection
      }

      importedBooksSection
    }
    .scrollContentBackground(.hidden)
    .background(theme.colors.background.page.ignoresSafeArea())
    .navigationTitle("Wi-Fi Transfer")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear { model.onAppear() }
    .onDisappear { model.onDisappear() }
  }

  private var serverSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 12) {
          LucideIcon(
            model.isRunning ? LucideIconData.wifi : LucideIconData.wifiOff,
            size: 22,
            strokeWidth: 2
          )
          .foregroundStyle(model.isRunning ? Color.teal : Color.secondary)
          .frame(width: 28)

          VStack(alignment: .leading, spacing: 2) {
            Text(statusTitle)
              .font(.headline)
            Text(statusSubtitle)
              .font(.caption)
              .foregroundStyle(.secondary)
          }

          Spacer()

          Button(model.isRunning ? "Stop" : "Start") {
            model.toggleServer()
          }
          .buttonStyle(.borderedProminent)
          .tint(model.isRunning ? .red : .teal)
          .controlSize(.small)
        }

        if let url = model.serverURL {
          HStack(spacing: 10) {
            Text(url)
              .font(.system(.body, design: .monospaced, weight: .semibold))
              .foregroundStyle(.primary)
              .textSelection(.enabled)
              .lineLimit(1)
              .minimumScaleFactor(0.75)

            Spacer()

            Button {
              model.copyAddress()
            } label: {
              LucideLabel(
                model.copiedAddress ? "Copied" : "Copy",
                icon: model.copiedAddress ? .check : .copy,
                size: 13,
                strokeWidth: 2
              )
              .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          .padding(12)
          .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
      }
      .padding(.vertical, 4)
      .listRowBackground(theme.colors.background.card)
    } header: {
      Text("Local Server")
    } footer: {
      Text("Open this address in a web browser on any computer connected to the same Wi-Fi network. The screen stays awake while transfer is active, and the server stops automatically when you leave this page.")
    }
  }

  private var transferSection: some View {
    Section("Transfer") {
      if let progress = model.uploadProgress {
        let fraction =
          progress.totalBytes > 0
          ? min(max(Double(progress.bytesReceived) / Double(progress.totalBytes), 0), 1)
          : 0
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(progress.filename)
              .font(.subheadline.weight(.medium))
              .lineLimit(1)
            Spacer()
            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
              .font(.caption.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(.secondary)
          }
          ProgressView(value: fraction)
            .tint(.teal)
          Text(
            "\(formatBytes(progress.bytesReceived)) of \(formatBytes(progress.totalBytes))"
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospacedDigit()
        }
        .padding(.vertical, 4)
        .listRowBackground(theme.colors.background.card)
      } else if model.isImporting {
        HStack(spacing: 12) {
          ProgressView()
          Text("Extracting metadata & chapters…")
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .listRowBackground(theme.colors.background.card)
      }
    }
  }

  private var importedBooksSection: some View {
    Section {
      if model.importedBooks.isEmpty {
        Text("No uploaded books on this device yet.")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .listRowBackground(theme.colors.background.card)
      } else {
        ForEach(model.importedBooks, id: \.bookID) { book in
          HStack(spacing: 12) {
            coverThumbnail(for: book)

            VStack(alignment: .leading, spacing: 2) {
              Text(book.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)

              Text(bookSubtitle(for: book))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
          }
          .listRowBackground(theme.colors.background.card)
          .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
              model.deleteBook(book)
            } label: {
              LucideLabel("Delete", icon: .trash)
            }
          }
        }
      }
    } header: {
      Text("Uploaded Books")
    } footer: {
      Text("Uploaded files are stored offline on this device and appear in the Downloads tab.")
    }
  }

  @ViewBuilder
  private func coverThumbnail(for book: LocalBook) -> some View {
    if let url = book.localCoverURL {
      LazyImage(url: url) { state in
        if let image = state.image {
          image
            .resizable()
            .aspectRatio(contentMode: .fill)
        } else {
          placeholderCover(for: book)
        }
      }
      .frame(width: 40, height: 40)
      .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    } else {
      placeholderCover(for: book)
    }
  }

  private func placeholderCover(for book: LocalBook) -> some View {
    RoundedRectangle(cornerRadius: 6, style: .continuous)
      .fill(Color.primary.opacity(0.08))
      .frame(width: 40, height: 40)
      .overlay {
        LucideIcon(
          book.mediaType.contains(.ebook) && book.tracks.isEmpty ? LucideIconData.book : LucideIconData.headphones,
          size: 16,
          strokeWidth: 1.9
        )
        .foregroundStyle(.secondary)
      }
  }

  private var statusTitle: String {
    switch model.serverState {
    case .stopped: "Stopped"
    case .starting: "Starting…"
    case .running: "Ready for Transfer"
    case .failed: "Unavailable"
    }
  }

  private var statusSubtitle: String {
    switch model.serverState {
    case .stopped: "Tap Start to accept uploads"
    case .starting: "Binding local Wi-Fi port"
    case .running: "Same Wi-Fi network required"
    case .failed(let message): message
    }
  }

  private func bookSubtitle(for book: LocalBook) -> String {
    var parts: [String] = []
    if !book.authorNames.isEmpty {
      parts.append(book.authorNames)
    }
    if book.mediaType.contains(.ebook) && book.tracks.isEmpty {
      parts.append("eBook")
    } else if book.duration > 0 {
      parts.append(
        Duration.seconds(book.duration).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
      )
    }
    if book.tracks.count > 1 {
      parts.append("\(book.tracks.count) tracks")
    }
    return parts.isEmpty ? "Audiobook" : parts.joined(separator: " · ")
  }

  private func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }
}

#Preview {
  NavigationStack {
    WiFiTransferView()
  }
}
