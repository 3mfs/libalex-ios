import Foundation
import Nuke

extension ImagePipeline {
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
    cache?.sizeLimit = 500 * 1024 * 1024
    cache?.sweepInterval = 86_400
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
    let requests = [
      ImageRequest(url: url),
      ImageRequest(url: url, processors: [.resize(width: 60)]),
    ]
    for request in requests {
      cache.removeCachedImage(for: request, caches: [.all])
      cache.removeCachedData(for: request)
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
