import Foundation
import Nuke

extension ImagePipeline {
  nonisolated private static let dataCache = try? DataCache(name: "me.jgrenier.audioBS.images")
  nonisolated private static let urlCache = URLCache(
    memoryCapacity: 20 * 1024 * 1024,
    diskCapacity: 200 * 1024 * 1024
  )

  nonisolated static func audioBooth(
    customHeaders: [String: String]?,
    authorizationHeader: String? = nil
  ) -> ImagePipeline {
    ImagePipeline(delegate: RouteCacheKeyDelegate()) {
      let configuration = DataLoader.defaultConfiguration
      configuration.urlCache = urlCache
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
