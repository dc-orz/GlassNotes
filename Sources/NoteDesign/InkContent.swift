import SwiftUI

public struct InkContent: View {
    let text: String
    let type: Tokens.TypeStyle.NoteType

    public init(_ text: String, type: Tokens.TypeStyle.NoteType = Tokens.TypeStyle.standardNote) {
        self.text = text
        self.type = type
    }

    public var body: some View {
        let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        VStack(alignment: .leading, spacing: Tokens.Space.tight) {
            Text(verbatim: String(lines.first ?? ""))
                .font(type.title)
            if lines.count > 1 {
                Text(verbatim: String(lines[1]))
                    .font(type.body)
                    .lineSpacing(Tokens.TypeStyle.bodyLineSpacing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
