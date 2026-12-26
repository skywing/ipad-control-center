import SwiftUI

struct MacPanel: View {
  var body: some View {
    VStack(spacing: 17) {
      Caption("Applications")
      HStack(spacing: 16) {
        Key("VS Code", "chevron.left.forwardslash.chevron.right", .sky, .code)
        Key("Terminal", "terminal", .aqua, .terminal)
        Key("Safari", "safari", .sky, .safari)
        Key("Herdr", "rectangle.split.3x1", .lime, .herdr)
      }
      Caption("Active window").padding(.top, 19)
      HStack(spacing: 16) {
        Key("Left half", "sidebar.left", .lilac, .left)
        Key("Right half", "sidebar.right", .lilac, .right)
        Key("Maximize", "arrow.up.left.and.arrow.down.right", .lilac, .maximize)
        Key("Restore", "arrow.down.right.and.arrow.up.left", .lilac, .restore)
      }
      Caption("System").padding(.top, 19)
      HStack(spacing: 16) {
        Key("Screenshot", "viewfinder", .peach, .screenshot)
        Key("Mute", "speaker.slash", .peach, .mute)
        Key("Volume down", "speaker.wave.1", .peach, .quieter)
        Key("Volume up", "speaker.wave.3", .peach, .louder)
      }
    }
  }
}
struct Tile: Codable, Identifiable {
  var id = UUID()
  var name: String
  var action: Action
  var icon: String
  static let icons = [
    "book", "moon", "cup.and.saucer", "bolt", "star", "terminal", "command", "folder", "play",
    "sparkles", "hammer", "gearshape",
  ]
  static let defaults = [
    Tile(name: "Project docs", action: .docs, icon: "book"),
    Tile(name: "Focus mode", action: .focusMode, icon: "moon"),
    Tile(name: "End session", action: .endSession, icon: "cup.and.saucer"),
  ]
  static func load(_ data: Data) -> [Tile] {
    (try? JSONDecoder().decode([Tile].self, from: data)) ?? defaults
  }
}
extension Action {
  var label: String {
    switch self {
    case .code: return "VS Code"
    case .terminal: return "Mac Terminal"
    case .shell: return "Herdr shell"
    case .docs: return "Project README"
    case .dev: return "Start dev server"
    case .status: return "Git status"
    case .diff: return "Git diff"
    case .tests: return "Run tests"
    case .tab: return "New tab"
    case .previousWorkspace: return "Previous workspace"
    case .nextWorkspace: return "Next workspace"
    case .previousTab: return "Previous tab"
    case .nextTab: return "Next tab"
    case .closeTab: return "Close tab"
    case .goTo: return "Go to"
    case .zoom: return "Zoom pane"
    case .closePane: return "Close pane"
    case .claude: return "New Claude"
    case .codex: return "New Codex"
    case .quieter: return "Volume down"
    case .louder: return "Volume up"
    default:
      return rawValue.map { $0.isUppercase ? " " + String($0) : String($0) }.joined().capitalized
    }
  }
}
struct CustomPanel: View {
  @AppStorage("grid") var data = Data()
  @EnvironmentObject var c: Client
  func workflow(
    _ name: String, _ icon: String, _ desc: String, _ action: Action, _ col: Color, _ fill: Color
  ) -> some View {
    Button {
      c.choose(action)
    } label: {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Image(systemName: icon).font(.largeTitle)
          Spacer()
          Image(systemName: "play").font(.title2)
        }.foregroundColor(col)
        Spacer()
        Text(name).font(.title.bold())
        Text(desc).foregroundColor(.muted)
      }.padding(24).frame(maxWidth: .infinity).surface(fill)
    }.disabled(c.state.current == nil).opacity(c.state.current == nil ? 0.5 : 1)
  }
  var body: some View {
    VStack(spacing: 20) {
      HStack {
        Caption("My workflows")
        Button {
          c.sheet = .editor
        } label: {
          Label("Edit grid", systemImage: "pencil").fixedSize().padding().surface()
        }
      }
      HStack(spacing: 16) {
        workflow(
          "Start coding", "laptopcomputer", "VS Code, npm dev and localhost:3000", .startCoding,
          .lime, Color(hex: 0x263833))
        workflow(
          "Review changes", "arrow.triangle.branch", "Check diff and run tests", .reviewChanges,
          .lilac, Color(hex: 0x2b2541))
      }.frame(height: 186)
      Caption("Shortcuts").padding(.top, 18)
      ScrollView {
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 4), spacing: 16
        ) {
          ForEach(Tile.load(data)) { t in Key(t.name, t.icon, .sky, t.action).frame(height: 155) }
          Key("Add shortcut", "plus", .lime) { c.sheet = .editor }.frame(height: 155)
        }
      }
    }
  }
}
struct GridEditor: View {
  @AppStorage("grid") var data = Data()
  @State private var tiles: [Tile] = []
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section("Tap to edit, swipe to delete or hold and drag to reorder.") {
          ForEach($tiles) { $tile in
            NavigationLink {
              Form {
                TextField("Name", text: $tile.name)
                Picker("Action", selection: $tile.action) {
                  ForEach(Action.allCases.filter { ![.focus, .prompt, .refresh].contains($0) }) {
                    a in Text(a.label).tag(a)
                  }
                }
                Picker("Icon", selection: $tile.icon) {
                  ForEach(Tile.icons, id: \.self) { i in Label(i, systemImage: i).tag(i) }
                }
              }.navigationTitle("Edit shortcut")
            } label: {
              Label(tile.name, systemImage: tile.icon)
            }
          }.onMove { tiles.move(fromOffsets: $0, toOffset: $1) }.onDelete {
            tiles.remove(atOffsets: $0)
          }
        }
        Button("Add shortcut") {
          tiles.append(Tile(name: "New shortcut", action: .terminal, icon: "terminal"))
        }
      }.navigationTitle("Shortcut grid")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              data = (try? JSONEncoder().encode(tiles)) ?? data
              dismiss()
            }.disabled(tiles.contains { $0.name.trimmingCharacters(in: .whitespaces).isEmpty })
          }
        }
    }.onAppear { tiles = Tile.load(data) }
  }
}
