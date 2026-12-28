#if os(macOS)
  import Foundation

  // Both status-line formats use Unix seconds for reset times and percentages used.
  extension Limits {
    static func claude(in config: URL, now: Date = Date()) -> Limits {
      struct Window: Decodable {
        let used: Double
        let reset: Date
      }
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .secondsSince1970
      func read(_ path: String) -> Object {
        guard let data = try? Data(contentsOf: config.appendingPathComponent(path)),
          let json = try? JSONSerialization.jsonObject(with: data) as? Object
        else { return [:] }
        return json
      }
      func valid(_ raw: Any?) -> Window? {
        guard let fields = raw as? Object,
          let data = try? JSONSerialization.data(withJSONObject: fields),
          let window = try? decoder.decode(Window.self, from: data),
          (0...100).contains(window.used), window.reset > now
        else { return nil }
        return window
      }
      func modified(_ path: String) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(
          atPath: config.appendingPathComponent(path).path)
        return attributes?[.modificationDate] as? Date
      }
      let own = read("ipad-control-center/claude.json")
      var short = valid(own["five_hour"])
      var week = valid(own["seven_day"])
      let shortDate = modified(
        short == nil ? "herdr-deck/claude.json" : "ipad-control-center/claude.json")
      let weekDate = modified(
        week == nil ? "herdr-deck/claude.json" : "ipad-control-center/claude.json")
      if short == nil || week == nil {
        // Optional compatibility with an already configured Claude Code status line.
        let existing = read("herdr-deck/claude.json")
        short = short ?? valid(existing["short"])
        week = week ?? valid(existing["week"])
      }
      return Limits(
        short: short.map { 100 - $0.used }, week: week.map { 100 - $0.used },
        shortReset: short?.reset, weekReset: week?.reset,
        shortRecorded: short == nil ? nil : shortDate, weekRecorded: week == nil ? nil : weekDate)
    }
  }
#endif
