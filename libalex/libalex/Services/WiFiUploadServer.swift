import Darwin
import Foundation
import Logging
import Models
import Network

final class WiFiUploadServer: @unchecked Sendable {
  struct UploadProgress: Sendable {
    let filename: String
    let bytesReceived: Int64
    let totalBytes: Int64
  }

  enum State: Equatable, Sendable {
    case stopped
    case starting
    case running(url: String)
    case failed(String)
  }

  var onStateChange: (@Sendable (State) -> Void)?
  var onUploadProgress: (@Sendable (UploadProgress?) -> Void)?
  var onImportingChange: (@Sendable (Bool) -> Void)?
  var onBooksChanged: (@Sendable () -> Void)?

  private let queue = DispatchQueue(label: "com.moxapps.libalex.wifi-upload-server")
  private var listener: NWListener?
  private var preferredPort: UInt16 = 8080
  private var hasRetriedRandomPort = false
  private var stagedBatches: [String: [LocalBookImporter.UploadedFile]] = [:]
  private let stagingRoot: URL

  init() {
    stagingRoot = FileManager.default.temporaryDirectory
      .appendingPathComponent("libalex-wifi-uploads", isDirectory: true)
  }

  static func localWiFiIPAddress() -> String? {
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
    defer { freeifaddrs(ifaddr) }

    var fallbackIP: String?
    for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
      let interface = ptr.pointee
      guard let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
      let flags = Int32(interface.ifa_flags)
      guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }

      let name = String(cString: interface.ifa_name)
      var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      let res = getnameinfo(
        addr,
        socklen_t(addr.pointee.sa_len),
        &hostname,
        socklen_t(hostname.count),
        nil,
        0,
        NI_NUMERICHOST
      )
      guard res == 0 else { continue }
      let ip = String(cString: hostname)
      if name == "en0" {
        return ip
      }
      if name.hasPrefix("en"), fallbackIP == nil {
        fallbackIP = ip
      }
    }
    return fallbackIP
  }

  func start() {
    queue.async { [weak self] in
      guard let self else { return }
      guard self.listener == nil else { return }

      guard let ip = Self.localWiFiIPAddress() else {
        self.onStateChange?(.failed("Connect to a Wi-Fi network to start local transfer."))
        return
      }

      self.hasRetriedRandomPort = false
      self.onStateChange?(.starting)
      try? FileManager.default.createDirectory(at: self.stagingRoot, withIntermediateDirectories: true)
      self.startListener(ip: ip, port: NWEndpoint.Port(rawValue: self.preferredPort))
    }
  }

  func stop() {
    queue.async { [weak self] in
      guard let self else { return }
      self.listener?.cancel()
      self.listener = nil
      self.cleanupAllStagedFiles()
      self.onUploadProgress?(nil)
      self.onImportingChange?(false)
      self.onStateChange?(.stopped)
    }
  }

  private func startListener(ip: String, port: NWEndpoint.Port?) {
    do {
      let parameters = NWParameters.tcp
      parameters.allowLocalEndpointReuse = true
      let listener = try NWListener(using: parameters, on: port ?? .any)
      self.listener = listener

      listener.stateUpdateHandler = { [weak self] newState in
        guard let self else { return }
        switch newState {
        case .ready:
          let activePort = listener.port?.rawValue ?? self.preferredPort
          let url = "http://\(ip):\(activePort)"
          AppLogger.download.info("Wi-Fi upload server listening at \(url)")
          self.onStateChange?(.running(url: url))
        case .failed(let error):
          AppLogger.download.error("Wi-Fi upload server failed: \(error.localizedDescription)")
          listener.cancel()
          self.listener = nil
          if !self.hasRetriedRandomPort {
            self.hasRetriedRandomPort = true
            self.startListener(ip: ip, port: .any)
          } else {
            self.onStateChange?(.failed(error.localizedDescription))
          }
        default:
          break
        }
      }

      listener.newConnectionHandler = { [weak self] connection in
        guard let self else {
          connection.cancel()
          return
        }
        self.handleConnection(connection)
      }

      listener.start(queue: queue)
    } catch {
      AppLogger.download.error("Failed to create NWListener: \(error.localizedDescription)")
      onStateChange?(.failed(error.localizedDescription))
    }
  }

  private func cleanupAllStagedFiles() {
    stagedBatches.removeAll()
    try? FileManager.default.removeItem(at: stagingRoot)
  }

  // MARK: - HTTP Connection Handling

  private func handleConnection(_ connection: NWConnection) {
    connection.start(queue: queue)
    receiveHeaders(on: connection, buffer: Data())
  }

  private func receiveHeaders(on connection: NWConnection, buffer: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
      [weak self] content, _, isComplete, error in
      guard let self else {
        connection.cancel()
        return
      }
      if error != nil {
        connection.cancel()
        return
      }

      var current = buffer
      if let content {
        current.append(content)
      }

      let delimiter = Data("\r\n\r\n".utf8)
      if let range = current.range(of: delimiter) {
        let headerData = current.subdata(in: current.startIndex..<range.lowerBound)
        let leftover = current.subdata(in: range.upperBound..<current.endIndex)
        guard let headerString = String(data: headerData, encoding: .utf8) else {
          self.sendResponse(on: connection, status: "400 Bad Request", body: "Invalid headers")
          return
        }
        self.routeRequest(on: connection, headerString: headerString, leftover: leftover)
        return
      }

      if current.count > 64 * 1024 {
        self.sendResponse(on: connection, status: "431 Request Header Fields Too Large", body: "Headers too large")
        return
      }

      if isComplete {
        connection.cancel()
        return
      }

      self.receiveHeaders(on: connection, buffer: current)
    }
  }

  private func routeRequest(on connection: NWConnection, headerString: String, leftover: Data) {
    let lines = headerString.components(separatedBy: "\r\n")
    guard let requestLine = lines.first else {
      sendResponse(on: connection, status: "400 Bad Request", body: "Empty request")
      return
    }
    let parts = requestLine.split(separator: " ")
    guard parts.count >= 2 else {
      sendResponse(on: connection, status: "400 Bad Request", body: "Malformed request line")
      return
    }

    let method = String(parts[0]).uppercased()
    let rawTarget = String(parts[1])
    let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      guard let colon = line.firstIndex(of: ":") else { continue }
      let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      headers[key] = value
    }

    switch (method, path) {
    case ("GET", "/"):
      sendResponse(
        on: connection,
        status: "200 OK",
        contentType: "text/html; charset=utf-8",
        bodyData: Data(Self.uploadPageHTML.utf8)
      )

    case ("GET", "/api/books"):
      Task { @MainActor [weak self] in
        guard let self else {
          connection.cancel()
          return
        }
        let books = LocalBookImporter.fetchImportedBooks()
        let json = (try? JSONEncoder().encode(books)) ?? Data("[]".utf8)
        self.queue.async {
          self.sendResponse(
            on: connection,
            status: "200 OK",
            contentType: "application/json; charset=utf-8",
            bodyData: json
          )
        }
      }

    case ("POST", "/api/upload"):
      handleUpload(on: connection, headers: headers, leftover: leftover)

    case ("POST", "/api/finalize"):
      handleFinalize(on: connection, headers: headers, leftover: leftover)

    default:
      if method == "DELETE", path.hasPrefix("/api/books/") {
        let encodedID = String(path.dropFirst("/api/books/".count))
        let bookID = encodedID.removingPercentEncoding ?? encodedID
        guard LocalBook.isLocalImport(bookID) else {
          sendJSON(on: connection, status: "400 Bad Request", payload: ["ok": false, "error": "Invalid book ID"])
          return
        }
        Task { @MainActor [weak self] in
          guard let self else {
            connection.cancel()
            return
          }
          LocalBookImporter.deleteImportedBook(bookID: bookID)
          self.onBooksChanged?()
          self.queue.async {
            self.sendJSON(on: connection, status: "200 OK", payload: ["ok": true])
          }
        }
      } else {
        sendResponse(on: connection, status: "404 Not Found", body: "Not found")
      }
    }
  }

  private func handleUpload(on connection: NWConnection, headers: [String: String], leftover: Data) {
    guard let contentLengthStr = headers["content-length"], let contentLength = Int64(contentLengthStr),
      contentLength >= 0
    else {
      sendJSON(on: connection, status: "411 Length Required", payload: ["ok": false, "error": "Missing Content-Length"])
      return
    }

    let rawFilename = headers["x-filename"]?.removingPercentEncoding ?? "upload.m4b"
    let sanitizedFilename = (rawFilename as NSString).lastPathComponent
    let ext = (sanitizedFilename as NSString).pathExtension.lowercased()
    guard LocalBookImporter.isSupportedExtension(ext) else {
      sendJSON(
        on: connection,
        status: "415 Unsupported Media Type",
        payload: ["ok": false, "error": "Unsupported file type: .\(ext)"]
      )
      return
    }

    let rawBatch = headers["x-batch-id"]?.removingPercentEncoding ?? UUID().uuidString
    let batchID = sanitizeBatchID(rawBatch)
    let batchDir = stagingRoot.appendingPathComponent(batchID, isDirectory: true)
    let tempURL = batchDir.appendingPathComponent("\(UUID().uuidString).\(ext)")

    do {
      try FileManager.default.createDirectory(at: batchDir, withIntermediateDirectories: true)
      FileManager.default.createFile(atPath: tempURL.path, contents: nil)
      let handle = try FileHandle(forWritingTo: tempURL)

      let proceed: () -> Void = { [weak self] in
        guard let self else {
          try? handle.close()
          connection.cancel()
          return
        }
        var received: Int64 = 0
        if !leftover.isEmpty {
          let slice = leftover.prefix(Int(contentLength))
          do {
            try handle.write(contentsOf: slice)
            received += Int64(slice.count)
          } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: tempURL)
            self.onUploadProgress?(nil)
            self.sendJSON(
              on: connection,
              status: "500 Internal Server Error",
              payload: ["ok": false, "error": error.localizedDescription]
            )
            return
          }
        }

        if received >= contentLength {
          self.finishUpload(
            on: connection,
            handle: handle,
            batchID: batchID,
            tempURL: tempURL,
            filename: sanitizedFilename,
            bytesReceived: received
          )
        } else {
          self.onUploadProgress?(
            UploadProgress(filename: sanitizedFilename, bytesReceived: received, totalBytes: contentLength)
          )
          self.streamUploadBody(
            on: connection,
            handle: handle,
            batchID: batchID,
            tempURL: tempURL,
            filename: sanitizedFilename,
            received: received,
            expectedLength: contentLength,
            lastProgressReport: Date()
          )
        }
      }

      if headers["expect"]?.lowercased() == "100-continue" {
        connection.send(
          content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
          completion: .contentProcessed { _ in
            self.queue.async(execute: proceed)
          }
        )
      } else {
        proceed()
      }
    } catch {
      try? FileManager.default.removeItem(at: tempURL)
      sendJSON(
        on: connection,
        status: "500 Internal Server Error",
        payload: ["ok": false, "error": error.localizedDescription]
      )
    }
  }

  private func streamUploadBody(
    on connection: NWConnection,
    handle: FileHandle,
    batchID: String,
    tempURL: URL,
    filename: String,
    received: Int64,
    expectedLength: Int64,
    lastProgressReport: Date
  ) {
    let remaining = expectedLength - received
    let maxChunk = Int(min(Int64(256 * 1024), max(remaining, 1)))
    connection.receive(minimumIncompleteLength: 1, maximumLength: maxChunk) {
      [weak self] content, _, isComplete, error in
      guard let self else {
        try? handle.close()
        connection.cancel()
        return
      }

      if let error {
        try? handle.close()
        try? FileManager.default.removeItem(at: tempURL)
        self.onUploadProgress?(nil)
        AppLogger.download.error("Upload receive error: \(error.localizedDescription)")
        connection.cancel()
        return
      }

      var totalReceived = received
      if let content, !content.isEmpty {
        let toWrite = content.prefix(Int(remaining))
        do {
          try handle.write(contentsOf: toWrite)
          totalReceived += Int64(toWrite.count)
        } catch {
          try? handle.close()
          try? FileManager.default.removeItem(at: tempURL)
          self.onUploadProgress?(nil)
          self.sendJSON(
            on: connection,
            status: "500 Internal Server Error",
            payload: ["ok": false, "error": error.localizedDescription]
          )
          return
        }
      }

      if totalReceived >= expectedLength {
        self.finishUpload(
          on: connection,
          handle: handle,
          batchID: batchID,
          tempURL: tempURL,
          filename: filename,
          bytesReceived: totalReceived
        )
        return
      }

      if isComplete {
        try? handle.close()
        try? FileManager.default.removeItem(at: tempURL)
        self.onUploadProgress?(nil)
        self.sendJSON(
          on: connection,
          status: "400 Bad Request",
          payload: ["ok": false, "error": "Upload interrupted before completion."]
        )
        return
      }

      let now = Date()
      var nextReport = lastProgressReport
      if now.timeIntervalSince(lastProgressReport) >= 0.1 {
        nextReport = now
        self.onUploadProgress?(
          UploadProgress(filename: filename, bytesReceived: totalReceived, totalBytes: expectedLength)
        )
      }

      self.streamUploadBody(
        on: connection,
        handle: handle,
        batchID: batchID,
        tempURL: tempURL,
        filename: filename,
        received: totalReceived,
        expectedLength: expectedLength,
        lastProgressReport: nextReport
      )
    }
  }

  private func finishUpload(
    on connection: NWConnection,
    handle: FileHandle,
    batchID: String,
    tempURL: URL,
    filename: String,
    bytesReceived: Int64
  ) {
    try? handle.close()
    let uploaded = LocalBookImporter.UploadedFile(
      tempURL: tempURL,
      originalFilename: filename,
      size: bytesReceived
    )
    stagedBatches[batchID, default: []].append(uploaded)
    onUploadProgress?(nil)
    sendJSON(on: connection, status: "200 OK", payload: ["ok": true])
  }

  private struct FinalizeRequest: Decodable {
    let batchId: String
    let combine: Bool?
    let title: String?
  }

  private struct FinalizeResponse: Encodable {
    let ok: Bool
    let books: [LocalBookImporter.ImportedBookSummary]
  }

  private func handleFinalize(on connection: NWConnection, headers: [String: String], leftover: Data) {
    let contentLength = headers["content-length"].flatMap(Int.init) ?? leftover.count
    let maxJSONBytes = 1024 * 1024
    guard contentLength >= 0, contentLength <= maxJSONBytes else {
      sendJSON(on: connection, status: "400 Bad Request", payload: ["ok": false, "error": "Invalid payload size"])
      return
    }

    let processBody: (Data) -> Void = { [weak self] data in
      guard let self else {
        connection.cancel()
        return
      }
      guard let request = try? JSONDecoder().decode(FinalizeRequest.self, from: data) else {
        self.sendJSON(on: connection, status: "400 Bad Request", payload: ["ok": false, "error": "Invalid JSON"])
        return
      }

      let batchID = self.sanitizeBatchID(request.batchId)
      let files = self.stagedBatches.removeValue(forKey: batchID) ?? []
      let batchDir = self.stagingRoot.appendingPathComponent(batchID, isDirectory: true)
      guard !files.isEmpty else {
        try? FileManager.default.removeItem(at: batchDir)
        self.sendJSON(on: connection, status: "400 Bad Request", payload: ["ok": false, "error": "No staged files"])
        return
      }

      self.onImportingChange?(true)
      Task { @MainActor [weak self] in
        guard let self else {
          try? FileManager.default.removeItem(at: batchDir)
          connection.cancel()
          return
        }
        defer {
          self.onImportingChange?(false)
          try? FileManager.default.removeItem(at: batchDir)
        }
        do {
          let books = try await LocalBookImporter.importFiles(
            files,
            combineIntoSingleBook: request.combine ?? false,
            customTitle: request.title
          )
          self.onBooksChanged?()
          let response = (try? JSONEncoder().encode(FinalizeResponse(ok: true, books: books))) ?? Data("{\"ok\":true,\"books\":[]}".utf8)
          self.queue.async {
            self.sendResponse(
              on: connection,
              status: "200 OK",
              contentType: "application/json; charset=utf-8",
              bodyData: response
            )
          }
        } catch {
          self.queue.async {
            self.sendJSON(
              on: connection,
              status: "500 Internal Server Error",
              payload: ["ok": false, "error": error.localizedDescription]
            )
          }
        }
      }
    }

    if leftover.count >= contentLength {
      processBody(leftover.prefix(contentLength))
    } else {
      receiveJSONBody(on: connection, buffer: leftover, expectedLength: contentLength, completion: processBody)
    }
  }

  private func receiveJSONBody(
    on connection: NWConnection,
    buffer: Data,
    expectedLength: Int,
    completion: @escaping (Data) -> Void
  ) {
    let remaining = expectedLength - buffer.count
    connection.receive(minimumIncompleteLength: 1, maximumLength: max(remaining, 1)) {
      [weak self] content, _, isComplete, error in
      guard let self else {
        connection.cancel()
        return
      }
      if error != nil {
        connection.cancel()
        return
      }
      var current = buffer
      if let content {
        current.append(content)
      }
      if current.count >= expectedLength || isComplete {
        completion(current.prefix(expectedLength))
      } else {
        self.receiveJSONBody(on: connection, buffer: current, expectedLength: expectedLength, completion: completion)
      }
    }
  }

  private func sanitizeBatchID(_ raw: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    let filtered = raw.unicodeScalars.filter { allowed.contains($0) }
    let result = String(String.UnicodeScalarView(filtered))
    return result.isEmpty ? UUID().uuidString : String(result.prefix(64))
  }

  private func sendJSON(on connection: NWConnection, status: String, payload: [String: Any]) {
    let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
    sendResponse(on: connection, status: status, contentType: "application/json; charset=utf-8", bodyData: data)
  }

  private func sendResponse(on connection: NWConnection, status: String, body: String) {
    sendResponse(on: connection, status: status, contentType: "text/plain; charset=utf-8", bodyData: Data(body.utf8))
  }

  private func sendResponse(
    on connection: NWConnection,
    status: String,
    contentType: String,
    bodyData: Data
  ) {
    var header = "HTTP/1.1 \(status)\r\n"
    header += "Content-Type: \(contentType)\r\n"
    header += "Content-Length: \(bodyData.count)\r\n"
    header += "Connection: close\r\n"
    header += "Cache-Control: no-store\r\n\r\n"

    var payload = Data(header.utf8)
    payload.append(bodyData)

    connection.send(
      content: payload,
      completion: .contentProcessed { _ in
        connection.cancel()
      }
    )
  }

  // MARK: - Embedded Web UI

  private static let uploadPageHTML = """
  <!doctype html>
  <html lang="en">
  <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>libalex Wi-Fi Transfer</title>
    <style>
      :root { color-scheme: dark; }
      * { box-sizing: border-box; }
      body {
        margin: 0;
        font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
        background: #0f1115;
        color: #f4f5f7;
        min-height: 100vh;
        padding: 32px 16px;
      }
      .container { max-width: 680px; margin: 0 auto; }
      header { margin-bottom: 24px; }
      h1 { font-size: 26px; margin: 0 0 6px; letter-spacing: -0.02em; }
      .sub { color: #9aa3b2; font-size: 14px; margin: 0; }
      .card {
        background: #181b22;
        border: 1px solid rgba(255,255,255,0.08);
        border-radius: 16px;
        padding: 20px;
        margin-bottom: 18px;
      }
      .dropzone {
        border: 2px dashed rgba(255,255,255,0.18);
        border-radius: 14px;
        padding: 36px 20px;
        text-align: center;
        cursor: pointer;
        transition: border-color .15s, background .15s;
      }
      .dropzone.drag { border-color: #2dd4bf; background: rgba(45,212,191,0.08); }
      .dropzone strong { display: block; font-size: 16px; margin-bottom: 6px; }
      .dropzone span { color: #9aa3b2; font-size: 13px; }
      input[type=file] { display: none; }
      .row { display: flex; flex-direction: column; gap: 10px; margin-top: 16px; }
      label.field { font-size: 13px; color: #b7bfcc; }
      input[type=text] {
        width: 100%;
        padding: 10px 12px;
        border-radius: 10px;
        border: 1px solid rgba(255,255,255,0.14);
        background: #101319;
        color: #f4f5f7;
        font-size: 14px;
      }
      label.check {
        display: flex;
        align-items: center;
        gap: 10px;
        font-size: 14px;
        color: #d7dce5;
        cursor: pointer;
      }
      button {
        border: 0;
        border-radius: 10px;
        padding: 10px 16px;
        font-size: 14px;
        font-weight: 600;
        cursor: pointer;
      }
      button.primary { background: #2dd4bf; color: #06211d; width: 100%; margin-top: 12px; }
      button.primary:disabled { opacity: 0.45; cursor: not-allowed; }
      button.danger { background: rgba(248,113,113,0.15); color: #fca5a5; padding: 6px 12px; font-size: 12px; }
      .queue { margin-top: 12px; font-size: 13px; color: #b7bfcc; }
      .queue div { padding: 4px 0; display: flex; justify-content: space-between; gap: 12px; }
      .progress-wrap { margin-top: 16px; display: none; }
      .bar-bg { height: 8px; border-radius: 999px; background: rgba(255,255,255,0.1); overflow: hidden; }
      .bar { height: 100%; width: 0%; background: #2dd4bf; transition: width .1s linear; }
      .status { font-size: 13px; color: #cbd5e1; margin-top: 8px; display: flex; justify-content: space-between; gap: 8px; }
      .error { color: #fca5a5; font-size: 13px; margin-top: 10px; display: none; }
      .section-title { font-size: 15px; font-weight: 600; margin: 0 0 12px; }
      .book {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 12px;
        padding: 10px 0;
        border-top: 1px solid rgba(255,255,255,0.06);
      }
      .book:first-child { border-top: 0; padding-top: 0; }
      .book-title { font-size: 14px; font-weight: 600; }
      .book-meta { font-size: 12px; color: #9aa3b2; margin-top: 2px; }
      .empty { color: #8c95a6; font-size: 13px; margin: 0; }
    </style>
  </head>
  <body>
    <div class="container">
      <header>
        <h1>libalex Wi-Fi Transfer</h1>
        <p class="sub">Upload audiobooks or eBooks directly to this device. Keep libalex open until complete.</p>
      </header>

      <div class="card">
        <div id="dropzone" class="dropzone">
          <strong>Drop files here or click to browse</strong>
          <span>Supported: m4b, m4a, mp3, flac, aac, wav, mp4, caf, ogg, opus, epub</span>
          <input id="fileInput" type="file" multiple accept=".m4b,.m4a,.mp3,.flac,.aac,.wav,.mp4,.caf,.ogg,.opus,.epub">
        </div>

        <div id="queue" class="queue"></div>

        <div class="row">
          <label class="field">
            Optional book title (used when importing a single or combined book)
            <input id="titleInput" type="text" placeholder="Leave blank to use embedded metadata or filename">
          </label>
          <label id="combineRow" class="check" style="display:none">
            <input id="combineCheck" type="checkbox" checked>
            Combine multiple audio files into one audiobook
          </label>
        </div>

        <button id="uploadBtn" class="primary" disabled>Upload to Device</button>

        <div id="progressWrap" class="progress-wrap">
          <div class="bar-bg"><div id="bar" class="bar"></div></div>
          <div class="status">
            <span id="statusText">Uploading…</span>
            <span id="speedText"></span>
          </div>
        </div>
        <div id="errorBox" class="error"></div>
      </div>

      <div class="card">
        <h2 class="section-title">Uploaded on Device</h2>
        <div id="booksList"><p class="empty">Loading…</p></div>
      </div>
    </div>

    <script>
      const AUDIO_EXTS = new Set(["m4b","m4a","mp3","flac","aac","wav","mp4","caf","ogg","opus"]);
      const dropzone = document.getElementById("dropzone");
      const fileInput = document.getElementById("fileInput");
      const queueEl = document.getElementById("queue");
      const titleInput = document.getElementById("titleInput");
      const combineRow = document.getElementById("combineRow");
      const combineCheck = document.getElementById("combineCheck");
      const uploadBtn = document.getElementById("uploadBtn");
      const progressWrap = document.getElementById("progressWrap");
      const bar = document.getElementById("bar");
      const statusText = document.getElementById("statusText");
      const speedText = document.getElementById("speedText");
      const errorBox = document.getElementById("errorBox");
      const booksList = document.getElementById("booksList");

      let selectedFiles = [];

      function fmtBytes(n) {
        if (n >= 1e9) return (n / 1e9).toFixed(2) + " GB";
        if (n >= 1e6) return (n / 1e6).toFixed(1) + " MB";
        if (n >= 1e3) return Math.round(n / 1e3) + " KB";
        return n + " B";
      }

      function fmtDuration(sec) {
        if (!sec || sec <= 0) return "";
        const h = Math.floor(sec / 3600);
        const m = Math.round((sec % 3600) / 60);
        return h > 0 ? `${h}h ${m}m` : `${m}m`;
      }

      function setError(msg) {
        if (!msg) { errorBox.style.display = "none"; return; }
        errorBox.textContent = msg;
        errorBox.style.display = "block";
      }

      function renderQueue() {
        queueEl.innerHTML = "";
        let audioCount = 0;
        for (const f of selectedFiles) {
          const ext = (f.name.split(".").pop() || "").toLowerCase();
          if (AUDIO_EXTS.has(ext)) audioCount++;
          const row = document.createElement("div");
          const name = document.createElement("span");
          name.textContent = f.name;
          const size = document.createElement("span");
          size.textContent = fmtBytes(f.size);
          row.appendChild(name);
          row.appendChild(size);
          queueEl.appendChild(row);
        }
        combineRow.style.display = audioCount > 1 ? "flex" : "none";
        uploadBtn.disabled = selectedFiles.length === 0;
      }

      function addFiles(list) {
        setError("");
        selectedFiles = Array.from(list);
        renderQueue();
      }

      dropzone.addEventListener("click", () => fileInput.click());
      fileInput.addEventListener("change", (e) => addFiles(e.target.files));
      dropzone.addEventListener("dragover", (e) => { e.preventDefault(); dropzone.classList.add("drag"); });
      dropzone.addEventListener("dragleave", () => dropzone.classList.remove("drag"));
      dropzone.addEventListener("drop", (e) => {
        e.preventDefault();
        dropzone.classList.remove("drag");
        if (e.dataTransfer.files.length) addFiles(e.dataTransfer.files);
      });

      function uploadOne(file, batchId, onProgress) {
        return new Promise((resolve, reject) => {
          const xhr = new XMLHttpRequest();
          xhr.open("POST", "/api/upload", true);
          xhr.setRequestHeader("X-Filename", encodeURIComponent(file.name));
          xhr.setRequestHeader("X-Batch-Id", batchId);
          xhr.upload.onprogress = (e) => {
            if (e.lengthComputable) onProgress(e.loaded, e.total);
          };
          xhr.onload = () => {
            try {
              const res = JSON.parse(xhr.responseText || "{}");
              if (xhr.status >= 200 && xhr.status < 300 && res.ok) resolve(res);
              else reject(new Error(res.error || ("Upload failed (" + xhr.status + ")")));
            } catch {
              reject(new Error("Upload failed (" + xhr.status + ")"));
            }
          };
          xhr.onerror = () => reject(new Error("Network error during upload."));
          xhr.send(file);
        });
      }

      uploadBtn.addEventListener("click", async () => {
        if (!selectedFiles.length) return;
        setError("");
        uploadBtn.disabled = true;
        progressWrap.style.display = "block";
        bar.style.width = "0%";
        speedText.textContent = "";

        const batchId = (crypto.randomUUID ? crypto.randomUUID() : String(Date.now()));
        const totalBytes = selectedFiles.reduce((s, f) => s + f.size, 0);
        let doneBytes = 0;
        const startTime = Date.now();

        try {
          for (let i = 0; i < selectedFiles.length; i++) {
            const file = selectedFiles[i];
            statusText.textContent = `Uploading (${i + 1}/${selectedFiles.length}): ${file.name}`;
            await uploadOne(file, batchId, (loaded) => {
              const overall = doneBytes + loaded;
              const pct = totalBytes > 0 ? Math.min(100, (overall / totalBytes) * 100) : 0;
              bar.style.width = pct.toFixed(1) + "%";
              const elapsed = Math.max((Date.now() - startTime) / 1000, 0.2);
              speedText.textContent = `${fmtBytes(overall / elapsed)}/s`;
            });
            doneBytes += file.size;
          }

          statusText.textContent = "Processing metadata & chapters…";
          speedText.textContent = "";
          bar.style.width = "100%";

          const fin = await fetch("/api/finalize", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              batchId,
              combine: combineCheck.checked,
              title: titleInput.value.trim() || null
            })
          });
          const res = await fin.json();
          if (!fin.ok || !res.ok) throw new Error(res.error || "Import failed");

          selectedFiles = [];
          fileInput.value = "";
          titleInput.value = "";
          renderQueue();
          statusText.textContent = `Added ${res.books.length} book(s) to Downloads!`;
          await loadBooks();
        } catch (err) {
          setError(err.message || String(err));
          statusText.textContent = "Failed";
          uploadBtn.disabled = false;
        }
      });

      async function loadBooks() {
        try {
          const res = await fetch("/api/books");
          const books = await res.json();
          if (!books.length) {
            booksList.innerHTML = '<p class="empty">No locally uploaded books yet.</p>';
            return;
          }
          booksList.innerHTML = "";
          for (const b of books) {
            const row = document.createElement("div");
            row.className = "book";
            const info = document.createElement("div");
            const title = document.createElement("div");
            title.className = "book-title";
            title.textContent = b.title;
            const meta = document.createElement("div");
            meta.className = "book-meta";
            const parts = [];
            if (b.author) parts.push(b.author);
            if (b.isEbook) parts.push("eBook");
            else {
              const d = fmtDuration(b.duration);
              if (d) parts.push(d);
              if (b.trackCount > 1) parts.push(`${b.trackCount} tracks`);
            }
            meta.textContent = parts.join(" · ") || "Audiobook";
            info.appendChild(title);
            info.appendChild(meta);

            const del = document.createElement("button");
            del.className = "danger";
            del.textContent = "Delete";
            del.onclick = async () => {
              if (!confirm(`Delete "${b.title}" from this device?`)) return;
              await fetch(`/api/books/${encodeURIComponent(b.id)}`, { method: "DELETE" });
              await loadBooks();
            };

            row.appendChild(info);
            row.appendChild(del);
            booksList.appendChild(row);
          }
        } catch {
          booksList.innerHTML = '<p class="empty">Could not load books list.</p>';
        }
      }

      loadBooks();
    </script>
  </body>
  </html>
  """
}
