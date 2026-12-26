import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
enum Metrics {
  static func config() throws -> (Int, String) {
    let json = try object(Data(contentsOf: URL(fileURLWithPath: home + "/.omlx/settings.json")))
    guard let port = (json["server"] as? Object)?["port"] as? Int, (1...65535).contains(port) else {
      throw Problem("Check oMLX settings")
    }
    return (port, (json["auth"] as? Object)?["api_key"] as? String ?? "")
  }
  static func local() async -> LocalAI {
    guard let (port, key) = try? config() else { return LocalAI(state: "Not configured") }
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 4
    config.timeoutIntervalForResource = 7
    config.connectionProxyDictionary = [:]
    let client = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { client.invalidateAndCancel() }
    func get(_ path: String) async throws -> Object {
      var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/admin/api/" + path)!)
      if !key.isEmpty { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
      let (data, response) = try await client.data(for: req)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Check access") }
      return try object(data)
    }
    do {
      let s = try await get("stats")
      let live = s["active_models"] as? Object ?? [:]
      let daily = try? await get("usage?range=today")
      let names = (live["models"] as? [Object] ?? []).compactMap { $0["id"] as? String }
      return LocalAI(
        state: "Online", speed: s["avg_generation_tps"] as? Double,
        memory: (live["model_memory_used"] as? Double).map { $0 / 1_073_741_824 },
        waiting: live["total_waiting_requests"] as? Int,
        tokens: (daily?["totals"] as? Object)?["total_tokens"] as? Int, models: names)
    } catch { return LocalAI(state: error is Problem ? "Check access" : "Offline") }
  }
}

// Runs on a dedicated queue. Parse only usage-bearing JSONL records, never forward log text.
final class UsageReader {
  private struct FileTotals {
    var modified: Date
    var counts: [Date: Int] = [:]
    var latest = Date.distantPast
    var limits = Limits()
  }
  private var cache: [URL: FileTotals] = [:]
  private let calendar = Calendar.current
  private let fractional: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
  private let plain = ISO8601DateFormatter()
  private func limits(_ json: Object, claude: Bool) -> Limits {
    func window(_ key: String) -> (Double?, Date?) {
      guard let obj = json[key] as? Object,
        let reset = obj[claude ? "reset" : "resets_at"] as? Double,
        let used = obj[claude ? "used" : "used_percent"] as? Double
      else { return (nil, nil) }
      let date = Date(timeIntervalSince1970: reset)
      guard date > Date() else { return (nil, nil) }
      return (min(100, max(0, 100 - used)), date)
    }
    let s = window(claude ? "five_hour" : "primary")
    let w = window(claude ? "seven_day" : "secondary")
    return Limits(short: s.0, week: w.0, shortReset: s.1, weekReset: w.1)
  }
  private func scan(_ url: URL, modified: Date, claude: Bool) -> FileTotals {
    if let prior = cache[url], prior.modified == modified { return prior }
    var file = FileTotals(modified: modified)
    guard let handle = fopen(url.path, "r") else { return file }
    var ptr: UnsafeMutablePointer<CChar>?
    var capacity = 0
    defer {
      free(ptr)
      fclose(handle)
    }
    var seen = Set<String>()
    while true {
      let n = getline(&ptr, &capacity, handle)
      guard n > 0, let ptr else { break }
      guard n < 8_000_000, strstr(ptr, claude ? "\"usage\"" : "\"token_count\"") != nil else {
        continue
      }
      autoreleasepool {
        guard let obj = try? object(Data(bytes: ptr, count: n)),
          let stamp = obj["timestamp"] as? String,
          let date = fractional.date(from: stamp) ?? plain.date(from: stamp)
        else { return }
        let day = calendar.startOfDay(for: date)
        if claude {
          guard obj["type"] as? String == "assistant", let message = obj["message"] as? Object,
            let usage = message["usage"] as? Object
          else { return }
          if let id = message["id"] as? String, !seen.insert(id).inserted { return }
          for key in [
            "input_tokens", "output_tokens", "cache_read_input_tokens",
            "cache_creation_input_tokens",
          ] { file.counts[day, default: 0] += usage[key] as? Int ?? 0 }
        } else {
          guard let event = obj["payload"] as? Object, event["type"] as? String == "token_count"
          else { return }
          if let info = event["info"] as? Object, let last = info["last_token_usage"] as? Object,
            let total = last["total_tokens"] as? Int
          {
            let cumulative = (info["total_token_usage"] as? Object)?["total_tokens"] as? Int
            if let cumulative, !seen.insert(String(cumulative)).inserted { return }
            file.counts[day, default: 0] += total
          }
          if let rates = event["rate_limits"] as? Object, date > file.latest,
            rates["primary"] is Object
          {
            file.latest = date
            file.limits = limits(rates, claude: false)
          }
        }
      }
    }
    cache[url] = file
    return file
  }
  func read() -> Usage {
    let today = calendar.startOfDay(for: Date())
    var result = Usage(
      days: (-6...0).compactMap {
        calendar.date(byAdding: .day, value: $0, to: today).map { Day(id: $0) }
      })
    var latest = Date.distantPast
    let cutoff = result.days[0].id
    cache = cache.filter { $0.value.modified >= cutoff }
    for claude in [true, false] {
      let path = home + (claude ? "/.claude/projects" : "/.codex/sessions")
      guard
        let list = FileManager.default.enumerator(
          at: URL(fileURLWithPath: path),
          includingPropertiesForKeys: [
            .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
          ], options: [.skipsHiddenFiles])
      else { continue }
      for case let url as URL in list where url.pathExtension == "jsonl" {
        guard
          let attrs = try? url.resourceValues(forKeys: [
            .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
          ]), attrs.isRegularFile == true, attrs.isSymbolicLink != true,
          let modified = attrs.contentModificationDate, modified >= cutoff
        else { continue }
        let f = scan(url, modified: modified, claude: claude)
        if f.latest > latest {
          latest = f.latest
          result.codex = f.limits
        }
        for i in result.days.indices {
          guard let n = f.counts[result.days[i].id] else { continue }
          if claude {
            result.days[i].claude = (result.days[i].claude ?? 0) + n
          } else {
            result.days[i].codex = (result.days[i].codex ?? 0) + n
          }
        }
      }
    }
    if let d = try? Data(
      contentsOf: URL(fileURLWithPath: home + "/.config/ipad-control-center/claude.json")),
      let json = try? object(d)
    {
      result.claude = limits(json, claude: true)
    }
    if (result.codex.shortReset ?? .distantPast) < Date() { result.codex.short = nil }
    if (result.codex.weekReset ?? .distantPast) < Date() { result.codex.week = nil }
    result.updated = Date()
    return result
  }
}
