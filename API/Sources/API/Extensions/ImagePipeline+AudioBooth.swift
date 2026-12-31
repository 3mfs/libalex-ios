import Foundation
import Nuke

extension URL {
  private var isAudioSiloCoverURL: Bool {
    path.contains("/api/v1/libraries/") && path.hasSuffix("/cover")
  }

  public func audioSiloCoverURL(raw: Bool) -> URL {
    guard isAudioSiloCoverURL,
      var components = URLComponents(url: self, resolvingAgainstBaseURL: false)
    else { return self }

    let items = components.queryItems ?? []
    let pathItem = items.first { $0.name == "path" }
    let tsItem = items.first { $0.name == "ts" }
    let otherItems = items.filter { !["path", "size", "ts", "raw"].contains($0.name) }

    var rebuilt: [URLQueryItem] = []
    if let pathItem { rebuilt.append(pathItem) }
    if !raw { rebuilt.append(URLQueryItem(name: "size", value: "640")) }
    if let tsItem { rebuilt.append(tsItem) }
    rebuilt.append(contentsOf: otherItems)

    components.queryItems = rebuilt.isEmpty ? nil : rebuilt
    return components.url ?? self
  }

  public var audioSiloThumbnailFallbackURL: URL? {
    guard isAudioSiloCoverURL,
      let components = URLComponents(url: self, resolvingAgainstBaseURL: false),
      !(components.queryItems?.contains(where: { $0.name == "size" }) ?? false)
    else { return nil }
    return audioSiloCoverURL(raw: false)
  }
}

extension ImagePipeline {
  nonisolated public static let maxImageCacheMBKey = "maxImageCacheMB"
  nonisolated public static let defaultMaxImageCacheMB = 500

  nonisolated private static func applyLimit(megabytes: Int, to cache: DataCache?) {
    guard let cache else { return }
    if megabytes <= 0 {
      cache.isSweepEnabled = false
      cache.sizeLimit = Int.max
    } else {
      cache.isSweepEnabled = true
      cache.sizeLimit = megabytes * 1024 * 1024
    }
  }

  nonisolated public static func applyImageCacheLimit(megabytes: Int) {
    applyLimit(megabytes: megabytes, to: dataCache)
  }

  nonisolated private static let dataCache: DataCache? = {
    let cache: DataCache?
    if let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
      var cacheURL = appSupport.appendingPathComponent("ImageCache", isDirectory: true)
      do {
        try FileManager.default.createDirectory(at: cacheURL, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? cacheURL.setResourceValues(values)
        cache = try DataCache(path: cacheURL)
      } catch {
        cache = try? DataCache(name: "me.jgrenier.audioBS.images")
      }
    } else {
      cache = try? DataCache(name: "me.jgrenier.audioBS.images")
    }
    cache?.sweepInterval = 86_400
    let storedMB = UserDefaults.standard.object(forKey: maxImageCacheMBKey) as? Int ?? defaultMaxImageCacheMB
    applyLimit(megabytes: storedMB, to: cache)
    return cache
  }()

  nonisolated static func audioBooth(
    customHeaders: [String: String]?,
    authorizationHeader: String? = nil
  ) -> ImagePipeline {
    ImagePipeline(delegate: RouteCacheKeyDelegate()) {
      let configuration = DataLoader.defaultConfiguration
      configuration.urlCache = nil
      var headers = customHeaders ?? [:]
      if let authorizationHeader {
        headers["Authorization"] = authorizationHeader
      }
      configuration.httpAdditionalHeaders = headers.isEmpty ? nil : headers
      $0.dataLoader = DataLoader(configuration: configuration)

      $0.dataCache = dataCache
      $0.dataCachePolicy = .storeAll
    }
  }

  nonisolated public func removeCachedCover(url: URL?) {
    guard let url else { return }
    let variants = Array(
      Set([
        url,
        url.audioSiloCoverURL(raw: false),
        url.audioSiloCoverURL(raw: true),
      ])
    )
    for variant in variants {
      let requests = [
        ImageRequest(url: variant),
        ImageRequest(url: variant, processors: [.resize(width: 60)]),
      ]
      for request in requests {
        cache.removeCachedImage(for: request, caches: [.all])
        cache.removeCachedData(for: request)
      }
    }
  }
}

private final class RouteCacheKeyDelegate: ImagePipeline.Delegate {
  func cacheKey(for request: ImageRequest, pipeline: ImagePipeline) -> String? {
    guard request.thumbnail == nil,
      let absolute = request.url?.absoluteString,
      let range = absolute.range(of: "/api/")
    else { return nil }
    return String(absolute[range.lowerBound...]) + ImageProcessors.Composition(request.processors).identifier
  }
}
