import SwiftUI

extension Color {
  init(hex: Int) {
    self.init(
      red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
  static let ink = Color(hex: 0x0c1017), tile = Color(hex: 0x1b2431), lime = Color(hex: 0xc1f675),
    sky = Color(hex: 0x85ccff), peach = Color(hex: 0xffad89), lilac = Color(hex: 0xbca6ff),
    aqua = Color(hex: 0x6de0c8), gold = Color(hex: 0xffcd73), muted = Color(hex: 0xa5b2c5)
}
extension View {
  func surface(_ color: Color = .tile) -> some View {
    self.background(
      LinearGradient(
        colors: [color, color.opacity(0.69)], startPoint: .topLeading, endPoint: .bottomTrailing),
      in: RoundedRectangle(cornerRadius: 19)
    )
    .overlay(RoundedRectangle(cornerRadius: 19).stroke(.white.opacity(0.085))).contentShape(
      Rectangle())
  }
}
struct Caption: View {
  let text: String
  init(_ t: String) { text = t }
  var body: some View {
    Text(text.uppercased()).font(.system(size: 14, weight: .bold)).tracking(1.6).foregroundColor(
      .muted
    ).frame(maxWidth: .infinity, alignment: .leading)
  }
}
struct Press: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.6 : 1).scaleEffect(
      configuration.isPressed ? 0.97 : 1)
  }
}
struct Key: View {
  @Environment(\.controlSize) private var controlSize
  private var compact: Bool { controlSize == .small }
  @EnvironmentObject var client: Client
  let title: String, icon: String, color: Color, action: Action?
  var handler: (() -> Void)?
  init(
    _ title: String, _ icon: String, _ color: Color = .sky, _ action: Action? = nil,
    handler: (() -> Void)? = nil
  ) {
    self.title = title
    self.icon = icon
    self.color = color
    self.action = action
    self.handler = handler
  }
  var enabled: Bool {
    guard let action else { return true }
    if action == .closeTab { return client.state.activeTab != nil }
    if action == .closePane { return client.state.activeTab != nil && client.state.focused != nil }
    if [.sidebar, .goTo, .previousWorkspace, .nextWorkspace, .previousTab, .nextTab].contains(
      action)
    {
      return client.state.herdr
    }
    return !action.requiresTarget || client.state.current != nil
  }
  var body: some View {
    Button {
      if let action { client.choose(action) } else { handler?() }
    } label: {
      VStack(alignment: .leading, spacing: compact ? 3 : 8) {
        Image(systemName: icon).font(.system(size: compact ? 24 : 28, weight: .medium))
          .foregroundColor(color)
        Spacer(minLength: 2)
        Text(title).font(.system(size: compact ? 18 : 21, weight: .semibold)).lineLimit(1)
          .minimumScaleFactor(0.7)
      }.padding(compact ? 15 : 20).frame(
        maxWidth: .infinity, maxHeight: .infinity, alignment: .leading
      ).surface()
    }.disabled(!enabled).opacity(enabled ? 1 : 0.47)
  }
}
@main struct ControlCenterApp: App {
  @StateObject var client = Client()
  var body: some Scene {
    WindowGroup { Deck().environmentObject(client).preferredColorScheme(.dark).tint(.lime) }
  }
}
struct Deck: View {
  @EnvironmentObject var c: Client
  @Environment(\.scenePhase) var phase
  @AppStorage("stayAwake") var awake = true
  @State private var battery = UIDevice.current.batteryState
  var index: Int { Page.allCases.firstIndex(of: c.page) ?? 0 }
  func updateSleep() {
    UIApplication.shared.isIdleTimerDisabled =
      awake && phase == .active && (battery == .charging || battery == .full)
  }
  var body: some View {
    GeometryReader { geo in
      let scale = min(geo.size.width / 1024, geo.size.height / 768)
      VStack(spacing: 0) {
        header.frame(height: 104)
        TabView(selection: $c.page) {
          ForEach(Page.allCases) { page in
            screen(page).padding(.horizontal, 36).padding(.bottom, 32).padding(.top, 2).tag(page)
          }
        }.tabViewStyle(.page(indexDisplayMode: .never)).buttonStyle(Press())
          .disabled(!c.available || c.busy)
        footer.frame(height: 74)
      }
      .frame(width: 1024, height: 768).scaleEffect(scale).frame(
        width: geo.size.width, height: geo.size.height)
    }.background(Color.ink).ignoresSafeArea().statusBarHidden().foregroundStyle(.white)
      .onAppear {
        c.foreground(phase == .active)
        updateSleep()
      }
      .onChange(of: phase) { v in
        c.foreground(v == .active)
        updateSleep()
      }
      .onChange(of: awake) { _ in updateSleep() }
      .onReceive(
        NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)
      ) { _ in
        battery = UIDevice.current.batteryState
        updateSleep()
      }
      .sheet(isPresented: $c.settings) { PairingView() }
      .sheet(item: $c.sheet) { panel in
        switch panel {
        case .workspace: SessionPicker()
        case .usage: UsageDetails()
        case .prompt(let t, let p, let target): PromptEditor(title: t, target: target, text: p)
        case .editor: GridEditor()
        }
      }
      .alert(
        c.confirm?.title ?? "",
        isPresented: Binding(get: { c.confirm != nil }, set: { if !$0 { c.confirm = nil } }),
        presenting: c.confirm
      ) { confirmation in
        Button("Cancel", role: .cancel) {}
        switch confirmation {
        case .closePane:
          Button("Confirm close", role: .destructive) { c.approve(confirmation) }
        case .closeTab:
          Button("Close tab", role: .destructive) { c.approve(confirmation) }
        case .run:
          Button("Run") { c.approve(confirmation) }
        }
      } message: { confirmation in
        switch confirmation {
        case .closePane(let pane, _):
          Text(
            "\(pane.location)\nClosing this pane ends the \(pane.app) terminal and any running work in it."
          )
        case .closeTab(let tab):
          Text("\(tab.space) / \(tab.name)\nThis ends every terminal in this tab.")
        case .run(let action, let session):
          Text(session.location + "\n" + action.summary)
        }
      }
  }
  @ViewBuilder func screen(_ page: Page) -> some View {
    switch page {
    case .control: Control()
    case .automation: Automation()
    case .monitor: Monitor()
    case .local: LocalPanel()
    case .agents: Agents()
    case .mac: MacPanel()
    case .custom: CustomPanel()
    }
  }
  var header: some View {
    HStack(spacing: 18) {
      HStack(alignment: .bottom, spacing: 4) {
        ForEach(0..<3) { i in
          RoundedRectangle(cornerRadius: 3).fill(Color.lime).frame(
            width: 9, height: CGFloat(34 - 5 * i))
        }
      }.rotationEffect(.degrees(16))
      Text(c.page.rawValue).font(.system(size: 37, weight: .bold))
      Spacer()
      Button {
        c.settings = true
      } label: {
        HStack(spacing: 11) {
          Circle().fill(c.demo ? Color.gold : c.online ? .lime : .orange).frame(
            width: 10, height: 10)
          Text(c.status).lineLimit(1)
          Image(systemName: c.available ? "wifi" : "wifi.slash").foregroundColor(.muted)
        }.font(.headline).frame(height: 52).contentShape(Rectangle())
      }.buttonStyle(.plain)
      Divider().frame(height: 24)
      TimelineView(.periodic(from: .now, by: 15)) { _ in
        Text(Date(), style: .time).font(.title3.weight(.semibold)).monospacedDigit()
      }
    }.padding(.horizontal, 36)
  }
  var footer: some View {
    ZStack {
      HStack {
        Image(systemName: "folder").foregroundColor(.muted)
        Text(
          c.state.focused?.space
            ?? (c.available
              ? (c.state.herdr ? "Select a pane" : "Herdr offline") : "Tap status to connect")
        ).lineLimit(1).frame(maxWidth: 310, alignment: .leading)
        Spacer()
        if c.busy { ProgressView() }
        Text("0\(index+1)   /   07").monospacedDigit().foregroundColor(.muted)
      }
      if !c.toast.isEmpty {
        Text(c.toast).font(.headline).lineLimit(2).padding(10).background(Color.ink).frame(
          maxWidth: 820)
      } else {
        HStack(spacing: 10) {
          ForEach(Page.allCases) { p in
            Capsule().fill(p == c.page ? Color.lime : Color(hex: 0x495468)).frame(
              width: p == c.page ? 34 : 9, height: 9)
          }
        }
      }
    }.overlay(alignment: .top) { Divider() }.padding(.horizontal, 36)
  }
}
extension Client.Confirmation {
  var title: String {
    switch self {
    case .closePane: return "Close pane?"
    case .closeTab: return "Close tab?"
    case .run: return "Run on the Mac?"
    }
  }
}
extension Action {
  var summary: String {
    switch self {
    case .tests: return "Run npm test in this pane’s project."
    case .dev: return "Start npm run dev in the local space folder."
    case .startCoding:
      return "Open the space in VS Code, launch npm run dev and open localhost:3000."
    case .reviewChanges: return "Run git diff and npm test in a new pane."
    case .endSession:
      return "Show git status and stop the dev server started by Companion for this space."
    default: return rawValue
    }
  }
}
