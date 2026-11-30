import SwiftUI

public struct InkEditor: View {
    @Binding var text: String
    let label: String
    let type: Tokens.TypeStyle.NoteType

    public init(
        text: Binding<String>, label: String, type: Tokens.TypeStyle.NoteType = Tokens.TypeStyle.standardNote
    ) {
        _text = text
        self.label = label
        self.type = type
    }

    public var body: some View {
        TextEditor(text: $text)
            .font(type.body)
            .scrollContentBackground(.hidden)
            .accessibilityLabel(label)
    }
}
