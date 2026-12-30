import Charts
import SwiftUI

struct Monitor: View {
  @EnvironmentObject var c: Client
  @AppStorage("monitorSource") private var source = UsageSource.local
  var usage: Usage { c.state.usage(for: source) }
  private var sources: SharedUsage? { c.state.sharedUsage }
  private var sourceLabel: String {
    if source == .local { return c.state.host }
    guard let sources else { return "Set up Usage sharing in Mac Companion" }
    if sources.refreshing { return "Checking remote Macs…" }
    let names = sources.online.joined(separator: ", ")
    if !sources.offline.isEmpty {
      let prefix =
        sources.online.isEmpty ? (source == .remote ? "" : "Local only · ") : "Partial · "
      return prefix + "Offline: " + sources.offline.joined(separator: ", ")
    }
    return source == .combined ? c.state.host + " + " + names : names
  }
  private var sourceBar: some View {
    HStack(spacing: 16) {
      Picker("Usage source", selection: $source) {
        ForEach(UsageSource.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
      }.pickerStyle(.segmented).frame(width: 405)
      Spacer()
      Label(sourceLabel, systemImage: source == .local ? "desktopcomputer" : "network")
        .font(.subheadline).lineLimit(1).truncationMode(.middle)
        .foregroundColor(
          source != .local && (sources == nil || sources?.offline.isEmpty == false) ? .gold : .muted
        )
    }
  }
  func meter(_ t: String, _ v: Double?, _ reset: Date?, _ col: Color) -> some View {
    VStack(spacing: 10) {
      HStack {
        Text(t)
        if let reset, reset > Date() { Text("Resets ") + Text(reset, style: .relative) }
        Spacer()
        Text(v.map { String(format: "%.0f%% left", $0) } ?? "—").font(.headline).foregroundColor(
          col)
      }.font(.subheadline).foregroundColor(.muted)
      GeometryReader { geo in
        Capsule().fill(Color.gray.opacity(0.25)).overlay(alignment: .leading) {
          Capsule().fill(col).frame(width: geo.size.width * (v ?? 0) / 100)
        }
      }.frame(height: 10)
    }
  }
  func limits(_ t: String, _ icon: String, _ v: Limits, _ col: Color) -> some View {
    VStack(alignment: .leading, spacing: 15) {
      Label(t, systemImage: icon).font(.title2.bold()).foregroundColor(col)
      meter("5 hours", v.short, v.shortReset, col)
      meter("7 days", v.week, v.weekReset, col)
    }.padding(18).surface(Color(hex: t == "Claude" ? 0x392e23 : 0x1d3044))
  }
  var body: some View {
    VStack(spacing: 14) {
      sourceBar
      HStack(spacing: 16) {
        limits("Claude", "sparkles", usage.claude, .peach)
        limits("Codex", "terminal", usage.codex, .sky)
      }
      HStack(spacing: 16) {
        dailyChart.frame(maxWidth: .infinity, maxHeight: .infinity).padding(20).surface()
        todayTable.frame(maxWidth: .infinity, maxHeight: .infinity).padding(20).surface()
      }
      HStack(spacing: 16) {
        Refresh()
        Button {
          c.sheet = .usage
        } label: {
          Label("Usage details", systemImage: "chart.bar").padding().surface()
        }
        Spacer()
        if let date = usage.updated { Text("Updated ") + Text(date, style: .time) }
      }
    }
  }

  private var dailyChart: some View {
    let days = usage.days.suffix(3)
    return VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Daily tokens").font(.title2.bold())
        Spacer()
        Text("• Claude").foregroundColor(.peach)
        Text("• Codex").foregroundColor(.sky)
      }
      if days.contains(where: { $0.claude != nil || $0.codex != nil }) {
        Chart(days) { day in
          let label =
            day.id == days.last?.id ? "Today" : day.id.formatted(.dateTime.weekday(.abbreviated))
          BarMark(x: .value("Day", label), y: .value("Tokens", day.claude ?? 0))
            .position(by: .value("Provider", "Claude")).foregroundStyle(Color.peach)
          BarMark(x: .value("Day", label), y: .value("Tokens", day.codex ?? 0))
            .position(by: .value("Provider", "Codex")).foregroundStyle(Color.sky)
        }
        .chartYAxis {
          AxisMarks(values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            if let n = value.as(Int.self) {
              AxisValueLabel { Text(compact(n)) }
            }
          }
        }
        .chartLegend(.hidden)
      } else {
        Text(
          source == .remote && sources?.remote == nil
            ? (sources?.refreshing == true ? "Connecting…" : "No remote reading")
            : (usage.updated == nil ? "Reading usage…" : "No usage in the last three days.")
        )
        .foregroundColor(.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  private func compact(_ value: Int?) -> String {
    value?.formatted(.number.notation(.compactName).precision(.significantDigits(1...3))) ?? "—"
  }

  private func tokenRow(_ name: String, _ field: KeyPath<TokenCounts, Int>) -> some View {
    GridRow {
      Text(name)
      Text(compact(usage.claudeToday?[keyPath: field]))
      Text(compact(usage.codexToday?[keyPath: field]))
    }
  }

  private var todayTable: some View {
    VStack(alignment: .leading, spacing: 10) {
      Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 10) {
        GridRow {
          Text("Today’s usage").font(.title2.bold()).fixedSize().gridColumnAlignment(.leading)
          Text("Claude").foregroundColor(.peach).frame(maxWidth: .infinity, alignment: .trailing)
          Text("Codex").foregroundColor(.sky).frame(maxWidth: .infinity, alignment: .trailing)
        }.font(.headline)
        Divider()
        tokenRow("Input", \.input)
        tokenRow("Output", \.output)
        tokenRow("Cached", \.cached)
        Divider()
        tokenRow("Total", \.total).font(.title3.bold())
      }.monospacedDigit()
      Spacer(minLength: 0)
      Text("Codex includes cached tokens in input.").font(.footnote).foregroundColor(.muted)
    }
  }
}
struct Refresh: View {
  @EnvironmentObject var c: Client
  var body: some View {
    Button {
      c.send(.refresh)
    } label: {
      Label("Refresh", systemImage: "arrow.clockwise").padding().surface()
    }
  }
}
struct UsageDetails: View {
  @AppStorage("monitorSource") private var source = UsageSource.local
  @EnvironmentObject var c: Client
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        if source != .local {
          if let shared = c.state.sharedUsage {
            if shared.refreshing { Text("Checking remote Macs…") }
            if !shared.offline.isEmpty {
              Text("Offline: " + shared.offline.joined(separator: ", ")).foregroundColor(.gold)
            }
          } else {
            Text("Set up Usage sharing in Mac Companion.")
          }
        }
        ForEach(c.state.usage(for: source).days.reversed()) { d in
          HStack {
            Text(d.id, format: .dateTime.month().day())
            Spacer()
            Text("Claude  " + (d.claude?.formatted() ?? "—")).foregroundColor(.peach)
            Spacer()
            Text("Codex  " + (d.codex?.formatted() ?? "—")).foregroundColor(.sky)
          }
        }
        Text(
          "Estimates from selected session logs, including cached tokens. Limits reflect recorded usage events, not live billing. A dash means no reading. Claude limits require the optional status line."
        ).foregroundColor(.muted)
      }.navigationTitle(source.rawValue + " · Daily token estimates").toolbar {
        Button("Done") { dismiss() }
      }
    }
  }
}
struct LocalPanel: View {
  @EnvironmentObject var c: Client
  var local: LocalAI { c.state.local }
  func metric(_ t: String, _ i: String, _ s: String?, _ col: Color) -> some View {
    VStack(alignment: .leading, spacing: 22) {
      Label(t, systemImage: i).foregroundColor(.muted)
      Text(s ?? "—").font(.title.bold()).foregroundColor(col)
    }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).padding(
      20
    ).surface()
  }
  var body: some View {
    VStack(spacing: 20) {
      HStack(spacing: 18) {
        Image(systemName: "server.rack").foregroundColor(.aqua).font(.largeTitle)
        VStack(alignment: .leading, spacing: 6) {
          Text("oMLX").font(.title.bold())
          Text("\(local.serverName ?? c.state.host)   /   \(local.models.count) models loaded")
            .lineLimit(1).truncationMode(.middle).foregroundColor(.muted)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 6) {
          Text(local.state).foregroundColor(local.state == "Online" ? .lime : .gold)
          if let transport = local.transport {
            Label(transport, systemImage: transport == "HTTP" ? "lock.open" : "lock.fill")
              .font(.subheadline).foregroundColor(transport == "HTTP" ? .gold : .aqua)
          }
        }
      }.padding(23).surface(Color(hex: 0x263833))
      HStack(spacing: 16) {
        metric("Generation", "bolt", local.speed.map { String(format: "%.1f tok/s", $0) }, .sky)
        metric(
          "Model RAM", "memorychip", local.memory.map { String(format: "%.1f GiB", $0) }, .lilac)
        metric("In queue", "list.number", local.waiting.map(String.init), .aqua)
        metric(
          "Tokens today", "chart.bar", local.tokens?.formatted(.number.notation(.compactName)),
          .peach)
      }
      Caption("Loaded models").padding(.top, 14)
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          if local.models.isEmpty { Text("No model data").padding().foregroundColor(.muted) }
          ForEach(local.models, id: \.self) { m in
            HStack(spacing: 14) {
              Image(systemName: "cube").foregroundColor(.sky)
              Text(m).font(.headline)
              Spacer()
              Text("Loaded").foregroundColor(.aqua)
            }.padding(20)
            Divider()
          }
        }.frame(maxWidth: .infinity, alignment: .leading).surface()
      }
      HStack(spacing: 16) {
        Refresh()
        Button {
          c.send(.dashboard)
        } label: {
          Label("Open dashboard", systemImage: "arrow.up.right.square").padding().surface()
        }
        Spacer()
      }
    }
  }
}
