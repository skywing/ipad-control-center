import Charts
import SwiftUI

struct Monitor: View {
  @EnvironmentObject var c: Client
  var usage: Usage { c.state.usage }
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
    VStack(alignment: .leading, spacing: 22) {
      Label(t, systemImage: icon).font(.title2.bold()).foregroundColor(col)
      meter("5 hours", v.short, v.shortReset, col)
      meter("7 days", v.week, v.weekReset, col)
    }.padding(24).surface(Color(hex: t == "Claude" ? 0x392e23 : 0x1d3044))
  }
  var body: some View {
    VStack(spacing: 20) {
      HStack(spacing: 16) {
        limits("Claude", "sparkles", usage.claude, .peach)
        limits("Codex", "terminal", usage.codex, .sky)
      }
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text("Daily tokens").font(.title2.bold())
          Spacer()
          Text("• Claude").foregroundColor(.peach)
          Text("• Codex").foregroundColor(.sky)
        }
        if usage.days.contains(where: { $0.claude != nil || $0.codex != nil }) {
          Chart(usage.days) { d in
            BarMark(x: .value("Day", d.id, unit: .day), y: .value("Tokens", d.claude ?? 0))
              .position(by: .value("Provider", "Claude")).foregroundStyle(Color.peach)
            BarMark(x: .value("Day", d.id, unit: .day), y: .value("Tokens", d.codex ?? 0)).position(
              by: .value("Provider", "Codex")
            ).foregroundStyle(Color.sky)
          }.chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
              AxisValueLabel(format: .dateTime.weekday(.abbreviated))
            }
          }
          .chartLegend(.hidden)
        } else {
          Text(usage.updated == nil ? "Reading usage…" : "No recent local usage found.")
            .foregroundColor(.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }.padding(24).surface(Color(hex: 0x151e29))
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
  @EnvironmentObject var c: Client
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        ForEach(c.state.usage.days.reversed()) { d in
          HStack {
            Text(d.id, format: .dateTime.month().day())
            Spacer()
            Text("Claude  " + (d.claude?.formatted() ?? "—")).foregroundColor(.peach)
            Spacer()
            Text("Codex  " + (d.codex?.formatted() ?? "—")).foregroundColor(.sky)
          }
        }
        Text(
          "Estimates from local session logs, including cached tokens. Limits reflect recorded usage events, not live billing. A dash means no reading. Claude limits require the optional status line."
        ).foregroundColor(.muted)
      }.navigationTitle("Daily token estimates").toolbar { Button("Done") { dismiss() } }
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
        Text(local.state).foregroundColor(local.state == "Online" ? .lime : .gold)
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
