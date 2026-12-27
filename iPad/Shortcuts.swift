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
