#if os(macOS)
  import Foundation
  import SystemConfiguration

  struct OMLXEndpoint: Codable, Equatable {
    let base: URL
    private let key: String
    let rootDER: Data?
    var isHTTPS: Bool { base.scheme?.lowercased() == "https" }
    var hasKey: Bool { !key.isEmpty }
    static let tlsPort = 18443
    static var localHost: String? {
      guard let name = SCDynamicStoreCopyLocalHostName(nil) else { return nil }
      return (name as String) + ".local"
    }
    static var suggestedAddress: String {
      "https://\(localHost ?? "server.local"):\(tlsPort)"
    }

    init(address: String, key: String, allowHTTP: Bool = false, root: OMLXRoot? = nil) throws {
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
      guard root == nil || scheme == "https" else {
        throw Problem("A custom root CA requires HTTPS.")
      }
      rootDER = root?.der
      self.base = url
      self.key = token
    }

    static func local(
      settings: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".omlx/settings.json")
    ) throws -> Self {
      guard let data = try? Data(contentsOf: settings),
        let json = try? JSONSerialization.jsonObject(with: data) as? Object,
        let server = json["server"] as? Object
      else { throw Problem("Check local oMLX settings.") }
      let key = (json["auth"] as? Object)?["api_key"] as? String ?? ""
      if let settings = json["tls"] {
        guard let tls = settings as? Object, let enabled = tls["enabled"] as? Bool else {
          throw Problem("Check local oMLX TLS settings.")
        }
        if enabled {
          guard let host = localHost, let port = (tls["port"] ?? tlsPort) as? Int,
            (1...65535).contains(port)
          else { throw Problem("Check the local TLS host and port.") }
          return try Self(address: "https://\(host):\(port)", key: key)
        }
      }
      guard let port = server["port"] as? Int, (1...65535).contains(port)
      else { throw Problem("Check local oMLX settings.") }
      return try Self(address: "http://127.0.0.1:\(port)", key: key)
    }

    func changingRoot(_ root: OMLXRoot?) throws -> Self {
      try Self(address: base.absoluteString, key: key, root: root)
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
      let client = URLSession(
        configuration: config, delegate: try OMLXSessionDelegate(endpoint: self), delegateQueue: nil
      )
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
        state: "Online", serverName: serverName,
        transport: isHTTPS ? (rootDER == nil ? "HTTPS" : "HTTPS · Custom CA") : "HTTP",
        speed: stats["avg_generation_tps"] as? Double,
        memory: (live["model_memory_used"] as? Double).map { $0 / 1_073_741_824 },
        waiting: live["total_waiting_requests"] as? Int,
        tokens: (daily?["totals"] as? Object)?["total_tokens"] as? Int,
        models: (live["models"] as? [Object] ?? []).compactMap { $0["id"] as? String })
    }
  }
#endif
