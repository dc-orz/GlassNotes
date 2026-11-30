import AppKit
import NoteCore
import NoteDesign
import SwiftUI

@MainActor
final class CardState: ObservableObject {
    @Published var note: Note
    @Published var editing = false
    @Published var keyWindow = false
    @Published var draft: String
    @Published var availableSizeSteps: Set<NoteSizeStep> = []

    init(_ note: Note) {
        self.note = note
        draft = note.text
    }

    func beginEditing() {
        guard !editing, note.completedAt == nil else { return }
        draft = note.text
        editing = true
    }
}

struct NoteCard: View {
    @ObservedObject var state: CardState
    let edit: () -> Void
    let save: () -> Void
    let cancel: () -> Void
    let complete: () -> Void
    let dismissed: () -> Void
    let setFontSize: (NoteFontSize?) -> Void
    let adjustSize: (NoteSizeStep?) -> Void
    let activeEditor: () -> NSTextView?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @FocusState private var editingFocus: Bool
    @ViewState private var hovering = false
    @ViewState private var editorSize: NoteFontSize = .standard
    @StateObject private var dismissal = InkDismissal()
    var glass = DesktopGlassPreference()
    var defaultFont = DesktopFontPreference()

    var body: some View {
        let fontSize = state.note.fontSize ?? defaultFont.size
        ZStack(alignment: .bottomTrailing) {
            Group {
                if state.editing {
                    InkEditor(text: $state.draft, label: "便签内容", type: editorSize.typography)
                        .focused($editingFocus)
                        .background {
                            // Changing TextEditor's font can discard uncommitted input. Wait for this editor's IME.
                            if editorSize != fontSize, let editor = activeEditor() {
                                let center = NotificationCenter.default
                                Color.clear.onReceive(
                                    center.publisher(for: NSText.didChangeNotification, object: editor)
                                        .merge(
                                            with: center.publisher(
                                                for: NSTextView.didChangeSelectionNotification, object: editor)
                                        )
                                ) { _ in
                                    // Let AppKit finish clearing a cancelled mark and SwiftUI propagate committed text.
                                    DispatchQueue.main.async {
                                        if !editor.hasMarkedText() {
                                            editorSize = state.note.fontSize ?? defaultFont.size
                                        }
                                    }
                                }
                            }
                        }
                } else {
                    ScrollView {
                        InkContent(state.note.text, type: fontSize.typography)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .accessibilityAction(named: "编辑", edit)
                    .accessibilityAction(named: "完成", complete)
                    .mask(InkWipe(progress: dismissal.wipe))
                }
            }
            .padding([.horizontal, .top], Tokens.Space.inset)
            .padding(.bottom, Tokens.Size.action + Tokens.Size.resizeEdge + Tokens.Space.tight)

            if state.note.completedAt == nil {
                HStack(spacing: Tokens.Space.tight) {
                    NoteDisplayMenu(
                        fontSize: state.note.fontSize, defaultFont: defaultFont.size,
                        automatic: state.note.manualSize == nil, availableSteps: state.availableSizeSteps,
                        setFontSize: setFontSize, adjustSize: adjustSize)
                    if state.editing {
                        SymbolAction("取消编辑", symbol: "xmark", action: cancel)
                            .keyboardShortcut(.cancelAction)
                        SymbolAction("保存便签", symbol: "checkmark", action: save)
                            .keyboardShortcut(.return, modifiers: .command)
                            .disabled(state.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } else {
                        SymbolAction("编辑便签", symbol: "pencil", action: edit)
                        SymbolAction("完成便签", symbol: "checkmark.circle", action: complete)
                    }
                }
                .opacity(state.editing || hovering || state.keyWindow || voiceOver ? 1 : 0)
                .background(NoteActionBounds().accessibilityHidden(true))
                .padding(.trailing, Tokens.Size.resizeCorner)
                .padding(.bottom, Tokens.Size.resizeEdge)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .desktopNoteGlass(glass.selection, useNativeGlass: glass.usesNativeGlass)
        .opacity(dismissal.visibility)
        .onHover { hovering = $0 }
        .onChange(of: state.editing, initial: true) { _, editing in
            editorSize = fontSize
            editingFocus = editing
        }
        .onChange(of: fontSize, initial: true) { _, size in
            if activeEditor()?.hasMarkedText() != true { editorSize = size }
        }
        .task(id: state.note.completedAt) {
            await dismissal.present(
                completed: state.note.completedAt != nil, reduceMotion: reducedMotion, didFinish: dismissed)
        }
    }
}
