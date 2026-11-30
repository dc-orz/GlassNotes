import NoteCore
import NoteDesign
import SwiftUI

struct NoteDisplayMenu: View {
    let fontSize: NoteFontSize?
    let defaultFont: NoteFontSize
    let automatic: Bool
    let availableSteps: Set<NoteSizeStep>
    let setFontSize: (NoteFontSize?) -> Void
    let adjustSize: (NoteSizeStep?) -> Void

    var body: some View {
        Menu {
            Picker("字号", selection: Binding(get: { fontSize }, set: { setFontSize($0) })) {
                Text("跟随全局（\(defaultFont.label)）").tag(nil as NoteFontSize?)
                ForEach(NoteFontSize.allCases, id: \.self) { size in
                    Text(size.label).tag(Optional(size))
                }
            }.pickerStyle(.menu)
            Menu("尺寸") {
                ForEach(NoteSizeStep.allCases, id: \.self) { step in
                    Button(step.label) { adjustSize(step) }.disabled(!availableSteps.contains(step))
                }
                Divider()
                Button("恢复自动尺寸") { adjustSize(nil) }.disabled(automatic)
            }
        } label: {
            Image(systemName: "textformat")
                .frame(width: Tokens.Size.action, height: Tokens.Size.action)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("便签显示设置")
        .help("便签显示设置")
    }
}
