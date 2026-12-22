import API
import SwiftUI

struct EditBookMetadataSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State var model: Model

  var body: some View {
    NavigationStack {
      Form {
        Section("Basic") {
          TextField("Title", text: $model.title)
          TextField("Subtitle", text: $model.subtitle)
          TextField("Authors (comma-separated)", text: $model.authors)
          TextField("Narrators (comma-separated)", text: $model.narrators)
        }

        Section("Series") {
          TextField("Series Name", text: $model.seriesName)
          TextField("Sequence", text: $model.seriesSequence)
        }

        Section("Details") {
          TextField("Genres (comma-separated)", text: $model.genres)
          TextField("Publisher", text: $model.publisher)
          TextField("Published Year", text: $model.publishedYear)
          TextField("Language", text: $model.language)
          TextField("ISBN", text: $model.isbn)
          TextField("ASIN", text: $model.asin)
        }

        Section("Description") {
          TextEditor(text: $model.description)
            .frame(minHeight: 100)
        }

        Section("Lookup") {
          Picker("Provider", selection: $model.provider) {
            Text("Audible").tag("audible")
            Text("Google Books").tag("google")
            Text("Open Library").tag("openlibrary")
            Text("iTunes").tag("itunes")
          }

          Button {
            Task { await model.searchMetadata() }
          } label: {
            HStack {
              if model.isSearching {
                ProgressView().scaleEffect(0.8)
              } else {
                Image(systemName: "magnifyingglass")
              }
              Text(model.isSearching ? "Searching..." : "Search Metadata")
            }
          }
          .disabled(model.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSearching)

          ForEach(model.searchResults) { result in
            Button {
              model.apply(result)
            } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(result.title ?? "Untitled")
                  .font(.headline)
                  .foregroundStyle(.primary)
                if let author = result.author, !author.isEmpty {
                  Text(author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                if let year = result.publishedYear, !year.isEmpty {
                  Text(year)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
              }
            }
          }
        }
      }
      .navigationTitle("Edit Metadata")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("Cancel") { dismiss() }
            .disabled(model.isSaving)
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            Task {
              if await model.save() {
                dismiss()
              }
            }
          } label: {
            if model.isSaving {
              ProgressView()
            } else {
              Text("Save").bold()
            }
          }
          .disabled(model.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSaving)
        }
      }
    }
  }
}

extension EditBookMetadataSheet {
  @Observable
  @MainActor
  final class Model: Identifiable {
    let id = UUID()
    let bookID: String

    var title: String
    var subtitle: String
    var authors: String
    var narrators: String
    var seriesName: String
    var seriesSequence: String
    var genres: String
    var publisher: String
    var publishedYear: String
    var language: String
    var isbn: String
    var asin: String
    var description: String

    var provider = "audible"
    var isSearching = false
    var isSaving = false
    var searchResults: [BookMetadataSearchResult] = []
    var onSaved: (() async -> Void)?

    init(
      bookID: String,
      title: String = "",
      subtitle: String = "",
      authors: String = "",
      narrators: String = "",
      seriesName: String = "",
      seriesSequence: String = "",
      genres: String = "",
      publisher: String = "",
      publishedYear: String = "",
      language: String = "",
      isbn: String = "",
      asin: String = "",
      description: String = "",
      onSaved: (() async -> Void)? = nil
    ) {
      self.bookID = bookID
      self.title = title
      self.subtitle = subtitle
      self.authors = authors
      self.narrators = narrators
      self.seriesName = seriesName
      self.seriesSequence = seriesSequence
      self.genres = genres
      self.publisher = publisher
      self.publishedYear = publishedYear
      self.language = language
      self.isbn = isbn
      self.asin = asin
      self.description = description
      self.onSaved = onSaved
    }

    func searchMetadata() async {
      isSearching = true
      defer { isSearching = false }
      do {
        let firstAuthor = authors.split(separator: ",").first.map {
          $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        searchResults = try await Audiobookshelf.shared.books.searchMetadata(
          title: title.trimmingCharacters(in: .whitespacesAndNewlines),
          author: firstAuthor,
          provider: provider
        )
      } catch {
        Toast(error: error.localizedDescription).show()
      }
    }

    func apply(_ result: BookMetadataSearchResult) {
      if let value = result.title, !value.isEmpty { title = value }
      if let value = result.subtitle { subtitle = value }
      if let value = result.author, !value.isEmpty { authors = value }
      if let value = result.narrator { narrators = value }
      if let firstSeries = result.series?.first, let name = firstSeries.series {
        seriesName = name
        seriesSequence = firstSeries.sequence ?? ""
      }
      if let value = result.genres, !value.isEmpty { genres = value.joined(separator: ", ") }
      if let value = result.publisher { publisher = value }
      if let value = result.publishedYear { publishedYear = value }
      if let value = result.language { language = value }
      if let value = result.isbn { isbn = value }
      if let value = result.asin { asin = value }
      if let value = result.description { description = value }
    }

    func save() async -> Bool {
      isSaving = true
      defer { isSaving = false }

      let authorInputs: [BookMetadataUpdate.AuthorInput]? = {
        let list = authors.split(separator: ",")
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
          .map { BookMetadataUpdate.AuthorInput(name: $0) }
        return list.isEmpty ? nil : list
      }()

      let narratorList: [String]? = {
        let list = narrators.split(separator: ",")
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        return list.isEmpty ? nil : list
      }()

      let genreList: [String]? = {
        let list = genres.split(separator: ",")
          .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
          .filter { !$0.isEmpty }
        return list.isEmpty ? nil : list
      }()

      let trimmedSeries = seriesName.trimmingCharacters(in: .whitespacesAndNewlines)
      let seriesInputs: [BookMetadataUpdate.SeriesInput]? =
        trimmedSeries.isEmpty
        ? []
        : [
          BookMetadataUpdate.SeriesInput(
            name: trimmedSeries,
            sequence: seriesSequence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              ? nil : seriesSequence.trimmingCharacters(in: .whitespacesAndNewlines)
          )
        ]

      func nilIfEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
      }

      let update = BookMetadataUpdate(
        title: nilIfEmpty(title),
        subtitle: nilIfEmpty(subtitle),
        authors: authorInputs,
        narrators: narratorList,
        series: seriesInputs,
        genres: genreList,
        publisher: nilIfEmpty(publisher),
        publishedYear: nilIfEmpty(publishedYear),
        isbn: nilIfEmpty(isbn),
        asin: nilIfEmpty(asin),
        language: nilIfEmpty(language),
        description: nilIfEmpty(description)
      )

      do {
        try await Audiobookshelf.shared.books.updateMetadata(bookID: bookID, update: update)
        Toast(success: "Metadata updated").show()
        await onSaved?()
        return true
      } catch {
        Toast(error: error.localizedDescription).show()
        return false
      }
    }
  }
}
