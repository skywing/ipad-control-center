import Foundation

// Runs on a dedicated queue. Parse only usage-bearing JSONL records, never forward log text.
final class UsageReader {
  private struct FileTotals {
    var modified: Date
    var counts: [Date: TokenCounts] = [:]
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
  private func codexLimits(_ json: Object) -> Limits {
    func window(_ key: String) -> (Double?, Date?) {
      guard let obj = json[key] as? Object,
        let reset = obj["resets_at"] as? Double,
        let used = obj["used_percent"] as? Double
      else { return (nil, nil) }
      let date = Date(timeIntervalSince1970: reset)
      guard date > Date() else { return (nil, nil) }
      return (min(100, max(0, 100 - used)), date)
    }
    let s = window("primary")
    let w = window("secondary")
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
          file.counts[day, default: TokenCounts()] += .claude(usage)
        } else {
          guard let event = obj["payload"] as? Object, event["type"] as? String == "token_count"
          else { return }
          if let info = event["info"] as? Object, let last = info["last_token_usage"] as? Object {
            let cumulative = (info["total_token_usage"] as? Object)?["total_tokens"] as? Int
            if let cumulative, !seen.insert(String(cumulative)).inserted { return }
            file.counts[day, default: TokenCounts()] += .codex(last)
          }
          if let rates = event["rate_limits"] as? Object {
            var limits = codexLimits(rates)
            limits.shortRecorded = date
            limits.weekRecorded = date
            file.limits.merge(limits, now: date)
          }
        }
      }
    }
    cache[url] = file
    return file
  }
  func read() -> UsageReport {
    let now = Date()
    let today = calendar.startOfDay(for: now)
    let cutoff = calendar.date(byAdding: .day, value: -6, to: today)!
    var result = UsageReport()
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
        result.codex.merge(f.limits, now: now)
        let fingerprint = UsageBucket.fingerprint(url.lastPathComponent)
        for (day, counts) in f.counts where day >= cutoff && day <= today {
          result.buckets.append(
            UsageBucket(
              fingerprint: fingerprint, day: UsageReport.dayKey(day),
              claude: claude, counts: counts))
        }
      }
    }
    result.claude = Limits.claude(in: URL(fileURLWithPath: home + "/.config"))
    result.updated = Date()
    return result
  }
}
