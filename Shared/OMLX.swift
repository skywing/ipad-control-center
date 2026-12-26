#if os(macOS)
  import Foundation

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }
  }

  struct OMLXEndpoint: Codable, Equatable {
    let base: URL
    private let key: String

    init(address: String, key: String, allowHTTP: Bool = false) throws {
      let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !input.contains(where: { $0.isWhitespace || $0 == "\\" }),
        let parts = URLComponents(string: input),
        let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
        let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
        parts.query == nil, parts.fragment == nil,
        (1...65535).contains(parts.port ?? 80), let url = parts.url
      else {
        throw Problem("Enter the server URL with http:// or https:// and no credentials or query.")
      }
      guard !["admin", "v1"].contains(url.lastPathComponent.lowercased()) else {
        throw Problem("Use the server base URL without /admin or /v1.")
      }
      let token = key.trimmingCharacters(in: .whitespacesAndNewlines)
      guard token.rangeOfCharacter(from: .controlCharacters) == nil else {
        throw Problem("Check the API key.")
      }
      if scheme == "http", !["localhost", "127.0.0.1", "[::1]", "::1"].contains(host.lowercased()),
        !allowHTTP
      {
        throw Problem("Use HTTPS or confirm the unencrypted connection.")
      }
      self.base = url
      self.key = token
    }

    static func local(
      settings: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".omlx/settings.json")
    ) throws -> Self {
      guard let data = try? Data(contentsOf: settings),
        let json = try? JSONSerialization.jsonObject(with: data) as? Object,
        let port = (json["server"] as? Object)?["port"] as? Int, (1...65535).contains(port)
      else { throw Problem("Check local oMLX settings.") }
      return try Self(
        address: "http://127.0.0.1:\(port)",
        key: (json["auth"] as? Object)?["api_key"] as? String ?? "")
    }

    var dashboard: URL { base.appendingPathComponent("admin") }
    var serverName: String {
      (base.host ?? "") + (base.port.map { ":\($0)" } ?? "")
    }
    enum Resource { case stats, today }
    func request(_ resource: Resource) -> URLRequest {
      let api = dashboard.appendingPathComponent("api")
      let url =
        resource == .stats
        ? api.appendingPathComponent("stats")
        : api.appendingPathComponent("usage").appending(queryItems: [
          URLQueryItem(name: "range", value: "today")
        ])
      var request = URLRequest(url: url)
      if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
      return request
    }
    func read() async throws -> LocalAI {
      let config = URLSessionConfiguration.ephemeral
      config.timeoutIntervalForRequest = 4
      config.timeoutIntervalForResource = 7
      config.connectionProxyDictionary = [:]
      config.urlCredentialStorage = nil
      config.httpShouldSetCookies = false
      let client = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
      defer { client.invalidateAndCancel() }
      func get(_ resource: Resource) async throws -> Object {
        let (data, response) = try await client.data(for: request(resource))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200: break
        case 300..<400: throw Problem("Use the final URL. Redirects are blocked.")
        case 401, 403: throw Problem("Check the server API key.")
        default: throw Problem("Admin API returned HTTP \(status).")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? Object else {
          throw Problem("Expected an oMLX admin API response.")
        }
        return json
      }
      let stats = try await get(.stats)
      guard let live = stats["active_models"] as? Object else {
        throw Problem("No oMLX model statistics at this URL.")
      }
      let daily = try? await get(.today)
      return LocalAI(
        state: "Online", serverName: serverName, speed: stats["avg_generation_tps"] as? Double,
        memory: (live["model_memory_used"] as? Double).map { $0 / 1_073_741_824 },
        waiting: live["total_waiting_requests"] as? Int,
        tokens: (daily?["totals"] as? Object)?["total_tokens"] as? Int,
        models: (live["models"] as? [Object] ?? []).compactMap { $0["id"] as? String })
    }
  }
#endif
