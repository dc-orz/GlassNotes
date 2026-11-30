import AppKit
import CoreGraphics
import NoteCore
import NoteDesign
import SwiftUI

@MainActor
final class NoteWindow: NSObject, NSWindowDelegate {
    static let restingLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    let panel: NotePanel
    let card: CardState
    let state: AppState
    private var positioning = false

    init(_ note: Note, state: AppState, complete: @escaping () -> Void, dismissed: @escaping () -> Void) {
        self.state = state
        card = CardState(note)
        panel = NotePanel(card: card)
        super.init()
        panel.title = note.title
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.appearance = NSAppearance(named: Tokens.NoteGlass.appearance)
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = Self.restingLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.delegate = self
        let view = NoteCard(
            state: card, edit: { [weak self] in self?.edit() },
            save: { [weak self] in self?.save() }, cancel: { [weak self] in self?.endEdit() },
            complete: complete, dismissed: dismissed,
            setFontSize: { size in
                _ = state.perform(allowRetry: true) { try state.library.setFontSize(size, for: note.id) }
            },
            adjustSize: { [weak self] in self?.adjustSize(by: $0) },
            activeEditor: { [weak panel] in panel?.firstResponder as? NSTextView })
        panel.didFinishResize = { [weak self] sizeChanged in
            guard let self else { return }
            if sizeChanged {
                persistSize(panel.frame.size, frame: panel.frame)
            } else {
                update(card.note)
            }
        }
        panel.contentView = NoteHostingView(rootView: view)
        update(note)
        panel.orderFrontRegardless()
    }

    static func size(for text: String) -> CGSize {
        text.count > 22 || text.components(separatedBy: .newlines).count > 2
            ? Tokens.Size.longNote : Tokens.Size.shortNote
    }

    private func savedFrame(for note: Note, in screen: NSScreen) -> CGRect {
        let size = note.manualSize ?? Self.size(for: note.text)
        let minimum = Tokens.Size.minimumNote
        let usable = CGSize(width: max(size.width, minimum.width), height: max(size.height, minimum.height))
        return DesktopLayout.frame(for: note.placement, size: usable, in: screen.visibleFrame)
    }

    func update(_ note: Note) {
        if card.note != note { card.note = note }
        panel.title = note.title
        guard let screen = NSScreen.forNote(note) else { return }
        if let drag = panel.resizeDrag {
            if note.completedAt == nil && drag.screen == screen.visibleFrame { return }
            panel.cancelResize()
        }
        let frame = savedFrame(for: note, in: screen)
        let steps = Set(NoteSizeStep.allCases.filter { $0.frame(from: frame, in: screen.visibleFrame) != frame })
        if steps != card.availableSizeSteps { card.availableSizeSteps = steps }
        guard frame != panel.frame else { return }
        positioning = true
        panel.setFrame(frame, display: true)
        positioning = false
    }

    func adjustSize(by step: NoteSizeStep?) {
        guard let screen = panel.screen, card.note.completedAt == nil else { return }
        let current = panel.frame
        if let step {
            let next = step.frame(from: current, in: screen.visibleFrame)
            if next != current { persistSize(next.size, frame: next) }
        } else {
            let size = Self.size(for: card.note.text)
            let target = CGRect(
                x: current.minX, y: current.maxY - size.height, width: size.width, height: size.height)
            persistSize(nil, frame: target)
        }
    }

    private func persistSize(_ size: CGSize?, frame: CGRect) {
        guard let screen = panel.screen else { return }
        let placement = DesktopLayout.placement(of: frame, in: screen.visibleFrame, display: screen.displayKey)
        let id = card.note.id
        // Modal error handling can deliver delayed windowDidMove notifications from the preview.
        positioning = true
        let saved = state.perform(allowRetry: true) { try state.library.resize(id, to: size, at: placement) }
        positioning = false
        if !saved { update(card.note) }
    }

    func edit() {
        guard card.note.completedAt == nil else { return }
        card.beginEditing()
        panel.level = .floating
        panel.makeKeyAndOrderFront(nil)
    }

    func endEdit() {
        card.editing = false
        panel.level = Self.restingLevel
    }

    @discardableResult func save() -> Bool {
        let ok = state.perform { try state.library.edit(card.note.id, text: card.draft) }
        if ok { endEdit() }
        return ok
    }

    func windowDidMove(_ notification: Notification) {
        guard !positioning, panel.resizeDrag == nil, let screen = panel.screen else { return }
        let note = card.note
        // AppKit can post a move notification after a programmatic display remap.
        if let target = NSScreen.forNote(note),
            savedFrame(for: note, in: target) == panel.frame
        {
            return
        }
        let placement = DesktopLayout.placement(
            of: panel.frame, in: screen.visibleFrame, display: screen.displayKey)
        if !state.perform({ try state.library.move(note.id, to: placement) }) { update(note) }
    }

    func windowDidBecomeKey(_ notification: Notification) { card.keyWindow = true }
    func windowDidResignKey(_ notification: Notification) {
        card.keyWindow = false
        // Keep the editor and draft available; only its temporary floating level changes.
        panel.level = Self.restingLevel
    }
}
