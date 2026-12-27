import SwiftUI

struct Control: View {
  @EnvironmentObject var c: Client
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 16) {
        Button {
          c.sheet = .workspace
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 9) {
              Caption("In focus")
              Text(
                c.state.focused?.app.capitalized ?? (c.state.herdr ? "Choose a pane" : "Open Herdr")
              ).font(.largeTitle.bold())
              Text(c.state.focused?.location ?? "Select a terminal on the Mac").foregroundColor(
                .muted)
              Spacer()
              Label("Switch workspace", systemImage: "rectangle.split.3x1").foregroundColor(.lime)
                .font(.headline)
            }.lineLimit(1).minimumScaleFactor(0.73)
            Spacer()
            HStack(spacing: 7) {
              RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x2a403b))
              VStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 7).fill(Color.lime).overlay(
                  Image(systemName: "terminal").foregroundColor(.ink).font(.title2))
                RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x2a403b))
              }
            }.padding(10).frame(width: 167, height: 118).surface(Color(hex: 0x101c1c))
              .accessibilityHidden(true)
          }.padding(20).frame(width: 552).surface(Color(hex: 0x263833))
        }
        VStack(spacing: 16) {
          jump("Waiting", "blocked", "bell.badge", .gold)
          jump("Done", "done", "checkmark.circle", .aqua)
        }
      }.frame(height: 184)
      Caption("Workspace").padding(.top, 6)
      HStack(spacing: 16) {
        Key("Sidebar", "sidebar.left", .sky, .sidebar)
        Key("Go to", "magnifyingglass", .sky, .goTo)
        Key("Close tab", "xmark.square", .peach, .closeTab)
        Key("New tab", "plus.square", .lilac, .tab)
      }
      HStack(spacing: 16) {
        Key("Previous workspace", "chevron.left.2", .lime, .previousWorkspace)
        Key("Next workspace", "chevron.right.2", .lime, .nextWorkspace)
        Key("Previous tab", "chevron.left", .lilac, .previousTab)
        Key("Next tab", "chevron.right", .lilac, .nextTab)
      }
      HStack(spacing: 16) {
        Key("Zoom pane", "arrow.up.left.and.arrow.down.right", .aqua, .zoom)
        Key("Close pane", "xmark.rectangle", .peach, .closePane)
        Key("Split right", "rectangle.split.2x1", .sky, .splitRight)
        Key("Split down", "rectangle.split.1x2", .sky, .splitDown)
      }
    }.controlSize(.small)
  }
  func jump(_ t: String, _ s: String, _ i: String, _ col: Color) -> some View {
    Button {
      if let target = c.state.next(s) {
        c.send(.focus, id: target.id)
      } else {
        c.display("No matching agents")
      }
    } label: {
      HStack(spacing: 18) {
        Image(systemName: i).font(.title).foregroundColor(col)
        Text(t).font(.title2.bold())
        Spacer()
        Text(String(c.state.agents.filter { $0.status == s }.count)).font(.largeTitle.bold())
          .foregroundColor(col)
      }.padding(.horizontal, 25).frame(maxWidth: .infinity, maxHeight: .infinity).surface(
        Color(hex: s == "blocked" ? 0x392e23 : 0x233930))
    }
  }
}
struct SessionPicker: View {
  @EnvironmentObject var c: Client
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        if c.state.sessions.isEmpty { Text("Open a terminal in Herdr on the Mac.") }
        ForEach(c.state.sessions) { s in
          Button {
            c.send(.focus, id: s.id)
            dismiss()
          } label: {
            HStack {
              VStack(alignment: .leading) {
                Text(s.title).font(.headline)
                Text(s.location + " · " + s.id).foregroundStyle(.secondary)
              }
              Spacer()
              if s.id == c.state.current { Image(systemName: "checkmark") }
            }
          }
        }
      }.navigationTitle("Switch workspace").toolbar { Button("Close") { dismiss() } }
    }
  }
}
struct Agents: View {
  @EnvironmentObject var c: Client
  @State private var filter = "all"
  let labels = [
    "all": "All", "blocked": "Waiting", "working": "Working", "done": "Done", "idle": "Idle",
  ]
  func matches(_ s: String) -> [Session] { c.state.agents.filter { s == "all" || $0.status == s } }
  var body: some View {
    VStack(spacing: 18) {
      HStack(spacing: 14) {
        ForEach(["all", "blocked", "working", "done", "idle"], id: \.self) { s in
          Button {
            filter = s
          } label: {
            Text((labels[s] ?? s) + "   " + String(matches(s).count)).font(.headline).frame(
              maxWidth: .infinity
            ).frame(height: 56).foregroundColor(s == filter ? .ink : .white).background(
              s == filter ? Color.lime : .tile, in: RoundedRectangle(cornerRadius: 16))
          }
        }
      }
      Caption("Sessions").padding(.top, 12)
      if matches(filter).isEmpty {
        Text("No matching sessions").foregroundColor(.muted).padding()
        Spacer()
      }
      ScrollView {
        LazyVStack(spacing: 12) {
          ForEach(matches(filter)) { s in
            Button {
              c.send(.focus, id: s.id)
            } label: {
              HStack(spacing: 18) {
                let claude = s.app.lowercased().hasPrefix("claude")
                Image(systemName: claude ? "sparkles" : "terminal").font(.title).foregroundColor(
                  claude ? .peach : .sky)
                VStack(alignment: .leading, spacing: 5) {
                  Text(s.title).font(.title3.bold())
                  Text(s.app.capitalized + " · " + s.pane + (c.state.current == s.id ? " · In focus" : ""))
                    .foregroundColor(c.state.current == s.id ? .lime : .muted)
                }.frame(width: 300, alignment: .leading)
                Text(s.space).frame(maxWidth: .infinity, alignment: .leading)
                Text(labels[s.status] ?? s.status).font(.headline).foregroundColor(
                  s.status == "blocked" ? .gold : .aqua)
                Image(systemName: "viewfinder").font(.title2).padding(.leading, 32)
              }.lineLimit(1).padding(.horizontal, 24).frame(height: 78).surface(
                c.state.current == s.id ? Color(hex: 0x263833) : .tile)
            }
          }
        }
      }
    }
  }
}
