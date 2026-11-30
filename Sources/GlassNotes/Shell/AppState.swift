import AppKit
import NoteCore
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    let library: NoteLibrary
    @Published private(set) var notes: [Note]
    @Published var captureDraft = ""
    var changed: (() -> Void)?

    init(library: NoteLibrary) {
        self.library = library
        notes = library.notes
        library.onChange = { [weak self] in
            guard let self else { return }
            self.notes = self.library.notes
            self.changed?()
        }
    }

    @discardableResult
    func perform(allowRetry: Bool = false, _ change: () throws -> Void) -> Bool {
        while true {
            do {
                try change()
                return true
            } catch {
                let alert = allowRetry ? NSAlert() : NSAlert(error: error)
                alert.messageText = "未能保存这次更改"
                alert.informativeText = error.localizedDescription
                if allowRetry {
                    alert.addButton(withTitle: "重试")
                    alert.addButton(withTitle: "取消")
                }
                if alert.runModal() != .alertFirstButtonReturn || !allowRetry { return false }
            }
        }
    }
}

enum InitialNotes {
    static func make(display: String) -> [Note] {
        [
            Note(text: "记得带伞 ☂", placement: .init(display: display, x: 0.13, y: 0.16)),
            Note(
                text: "周五前发报价\n核对印刷和装订费用，\n把新版发给小陈。",
                placement: .init(display: display, x: 0.77, y: 0.32)),
            Note(
                text: "周末看展\n周六下午去美术馆",
                placement: .init(display: display, x: 0.18, y: 0.68)),
            Note(
                text: "看展清单\n带速写本和铅笔",
                placement: .init(display: display, x: 0.50, y: 0.80)),
        ]
    }
}
