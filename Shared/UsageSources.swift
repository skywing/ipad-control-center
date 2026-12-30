import Foundation

enum UsageSource: String, CaseIterable {
  case local = "Local"
  case remote = "Remote"
  case combined = "Combined"
}

// Only these display summaries cross the existing iPad control link.
struct SharedUsage: Codable {
  var remote: Usage?
  var combined: Usage?
  var online: [String] = []
  var offline: [String] = []
  var refreshing = false
}

extension Snapshot {
  func usage(for source: UsageSource) -> Usage {
    switch source {
    case .local: return usage
    case .remote: return sharedUsage?.remote ?? Usage()
    case .combined: return sharedUsage?.combined ?? usage
    }
  }
}

#if os(macOS)
  import CryptoKit

  // Daily totals per log, identified only by an opaque fingerprint. This allows
  // two Macs with copies of the same log to contribute once to the combined view.
  struct UsageBucket: Codable {
    let fingerprint: Data
    let day: Int
    let claude: Bool
    let counts: TokenCounts

    static func fingerprint(_ filename: String) -> Data {
      Data(SHA256.hash(data: Data(filename.utf8)))
    }
  }

  struct UsageReport: Codable {
    // Absent from reports sent by v1.1 publishers with one port per grant.
    var sharedListener: Bool?
    var buckets: [UsageBucket] = []
    var claude = Limits()
    var codex = Limits()
    var updated = Date()

    static func dayKey(_ date: Date) -> Int {
      let parts = Calendar(identifier: .gregorian).dateComponents(
        [.year, .month, .day], from: date)
      return parts.year! * 10000 + parts.month! * 100 + parts.day!
    }

    func valid(at now: Date) -> Bool {
      guard buckets.count <= 20000, abs(updated.timeIntervalSince(now)) < 300 else { return false }
      for limit in [claude, codex] {
        for value in [limit.short, limit.week].compactMap({ $0 }) where !(0...100).contains(value) {
          return false
        }
        for stamp in [limit.shortRecorded, limit.weekRecorded, limit.shortReset, limit.weekReset]
          .compactMap({ $0 })
        {
          guard abs(stamp.timeIntervalSince(now)) < 31_536_000 else { return false }
        }
      }
      return buckets.allSatisfy { b in
        b.fingerprint.count == 32 && (19_000_101...30_001_231).contains(b.day)
          && [b.counts.input, b.counts.output, b.counts.cached, b.counts.total].allSatisfy {
            (0...10_000_000_000_000).contains($0)
          }
      }
    }

    static func summarize(_ reports: [Self], now: Date = Date()) -> Usage {
      let calendar = Calendar.current
      let today = calendar.startOfDay(for: now)
      var result = Usage(
        days: (-6...0).compactMap { offset in
          calendar.date(byAdding: .day, value: offset, to: today).map { Day(id: $0) }
        }, updated: reports.map(\.updated).max())
      let indices = Dictionary(
        uniqueKeysWithValues: result.days.enumerated().map { (dayKey($0.element.id), $0.offset) })
      struct Key: Hashable {
        let day: Int
        let claude: Bool
        let id: Data
      }
      var unique: [Key: TokenCounts] = [:]
      for report in reports {
        result.claude.merge(report.claude, now: now)
        result.codex.merge(report.codex, now: now)
        for bucket in report.buckets {
          guard let index = indices[bucket.day] else { continue }
          let key = Key(day: index, claude: bucket.claude, id: bucket.fingerprint)
          if let previous = unique[key], previous.total >= bucket.counts.total { continue }
          unique[key] = bucket.counts
        }
      }
      var claude = TokenCounts()
      var codex = TokenCounts()
      for (key, counts) in unique {
        if key.claude {
          result.days[key.day].claude = (result.days[key.day].claude ?? 0) + counts.total
          if key.day == result.days.count - 1 { claude += counts }
        } else {
          result.days[key.day].codex = (result.days[key.day].codex ?? 0) + counts.total
          if key.day == result.days.count - 1 { codex += counts }
        }
      }
      if result.days.last?.claude != nil { result.claudeToday = claude }
      if result.days.last?.codex != nil { result.codexToday = codex }
      return result
    }
  }

  extension Limits {
    mutating func merge(_ other: Limits, now: Date) {
      if let value = other.short, let reset = other.shortReset, reset > now,
        short == nil || (other.shortRecorded ?? .distantPast) > (shortRecorded ?? .distantPast)
      {
        short = value
        shortReset = reset
        shortRecorded = other.shortRecorded
      }
      if let value = other.week, let reset = other.weekReset, reset > now,
        week == nil || (other.weekRecorded ?? .distantPast) > (weekRecorded ?? .distantPast)
      {
        week = value
        weekReset = reset
        weekRecorded = other.weekRecorded
      }
    }
  }
#endif
