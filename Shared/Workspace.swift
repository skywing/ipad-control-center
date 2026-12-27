import Foundation

struct Problem: LocalizedError {
  let detail: String
  init(_ message: String) { detail = message }
  var errorDescription: String? { detail }
}

#if os(macOS)
  typealias Object = [String: Any]
  extension TokenCounts {
    static func claude(_ usage: Object) -> Self {
      let input = usage["input_tokens"] as? Int ?? 0
      let output = usage["output_tokens"] as? Int ?? 0
      let cached =
        (usage["cache_read_input_tokens"] as? Int ?? 0)
        + (usage["cache_creation_input_tokens"] as? Int ?? 0)
      return Self(input: input, output: output, cached: cached, total: input + output + cached)
    }

    static func codex(_ usage: Object) -> Self {
      let input = usage["input_tokens"] as? Int ?? 0
      let output = usage["output_tokens"] as? Int ?? 0
      // Cached input and reasoning output are already part of Codex's reported totals.
      return Self(
        input: input, output: output, cached: usage["cached_input_tokens"] as? Int ?? 0,
        total: usage["total_tokens"] as? Int ?? (input + output))
    }
  }

  struct Workspace {
    var sessions: [Session] = []
    var current: String?
    var projectFolder: String?
    var activeTab: TabTarget?
    init(_ tree: Object, _ status: Object) {
      let blocked = (status["overlays"] as? [Any])?.isEmpty == false
      for space in tree["spaces"] as? [Object] ?? [] {
        for tab in space["tabs"] as? [Object] ?? [] {
          let selected =
            !blocked && space["active"] as? Bool == true && tab["active"] as? Bool == true
          if selected, let id = tab["id"] as? String, !id.isEmpty, id == status["tab"] as? String {
            activeTab = TabTarget(
              id: id, space: space["name"] as? String ?? "Space",
              name: tab["name"] as? String ?? "Tab")
          }
          for term in tab["terminals"] as? [Object] ?? [] {
            guard let id = term["terminal"] as? String, let pane = term["pane"] as? String else {
              continue
            }
            sessions.append(
              Session(
                id: id, pane: pane, app: term["app"] as? String ?? "Shell",
                name: term["name"] as? String ?? "", space: space["name"] as? String ?? "Space",
                tab: tab["name"] as? String ?? "Tab", status: term["status"] as? String ?? "idle"))
            if selected, status["focused_pane"] as? String == pane {
              current = id
              if space["machine"] as? String == nil,
                let path = space["folder"] as? String, path.hasPrefix("/")
              {
                projectFolder = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
              }
            }
          }
        }
      }
    }
    func closeArguments(for request: Request) throws -> Object {
      guard request.action == .closeTab, let tab = activeTab, request.tabID == tab.id else {
        throw Problem("Tab changed. Select the tab again.")
      }
      return ["id": tab.id, "confirmed": true]
    }

    func validate(_ request: Request) throws -> Session {
      guard let id = request.target, let session = sessions.first(where: { $0.id == id }),
        request.action == .focus || current == id
      else { throw Problem("Focus changed. Select the target again.") }
      if request.action.requiresProject {
        guard let projectFolder, request.confirmedFolder == projectFolder else {
          throw Problem("Project folder changed or unavailable. Confirm the folder again.")
        }
      }
      if request.action == .closePane {
        guard request.paneCloseConfirmed == true else {
          throw Problem("Confirm Close pane on the iPad first.")
        }
        guard let tab = activeTab, request.tabID == tab.id,
          !session.pane.isEmpty, request.paneID == session.pane
        else { throw Problem("Pane changed. Select the pane again.") }
      }
      if request.action == .prompt {
        guard session.ready else { throw Problem("Select an idle Claude or Codex session.") }
        guard let text = request.message,
          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 16000,
          !text.contains("\0")
        else { throw Problem("Enter a prompt of up to 16 KB.") }
      }
      return session
    }
  }
#endif
