import AppKit
import SwiftUI

/// Route the initial press before a text or scroll view can claim the mouse drag.
/// Scroll-wheel events, keyboard input and the action buttons retain normal AppKit dispatch.
final class NotePanel: KeyablePanel {
    private let card: CardState
    fileprivate weak var actionBounds: NSView?
    private(set) var resizeDrag: NoteResizeDrag?
    var didFinishResize: ((_ sizeChanged: Bool) -> Void)?

    init(card: CardState) {
        self.card = card
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    }

    func isMoveArea(at windowPoint: NSPoint) -> Bool {
        guard !card.editing, resizeEdge(at: windowPoint) == nil, card.note.completedAt == nil, let contentView,
            contentView.bounds.contains(contentView.convert(windowPoint, from: nil)),
            let actionBounds, actionBounds.window === self
        else { return false }
        return !actionBounds.bounds.contains(actionBounds.convert(windowPoint, from: nil))
    }

    func resizeEdge(at point: NSPoint) -> NoteResizeEdge? {
        guard card.note.completedAt == nil else { return nil }
        if let actionBounds, actionBounds.bounds.contains(actionBounds.convert(point, from: nil)) { return nil }
        return NoteResizeEdge.allCases.first { $0.bounds(in: frame.size).contains(point) }
    }

    func cancelResize() { resizeDrag = nil }

    override func sendEvent(_ event: NSEvent) {
        if let drag = resizeDrag, event.type == .leftMouseDragged || event.type == .leftMouseUp {
            let target = drag.frame(at: convertPoint(toScreen: event.locationInWindow))
            if frame != target { setFrame(target, display: true) }
            if event.type == .leftMouseUp {
                resizeDrag = nil
                didFinishResize?(frame.size != drag.frame.size)
            }
            return
        }
        if event.type == .leftMouseDown, let edge = resizeEdge(at: event.locationInWindow), let screen {
            resizeDrag = NoteResizeDrag(
                edge: edge, start: convertPoint(toScreen: event.locationInWindow), frame: frame,
                screen: screen.visibleFrame)
            return
        }
        if event.type == .leftMouseDown, isMoveArea(at: event.locationInWindow) {
            if !event.modifierFlags.contains(.command), DesktopGlassPreference().usesNativeGlass,
                !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            {
                makeKeyAndOrderFront(nil)
            }
            performDrag(with: event)
        } else {
            super.sendEvent(event)
        }
    }
}

/// Read the bounds of the rendered button row rather than duplicating its geometry.
struct NoteActionBounds: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            (window as? NotePanel)?.actionBounds = self
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
