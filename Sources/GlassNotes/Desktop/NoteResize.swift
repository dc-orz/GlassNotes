import AppKit
import NoteCore
import NoteDesign
import SwiftUI

enum NoteResizeEdge: CaseIterable {
    case right, bottom, corner

    func bounds(in size: CGSize) -> CGRect {
        let edge = Tokens.Size.resizeEdge
        let corner = Tokens.Size.resizeCorner
        switch self {
        case .right:
            return CGRect(x: size.width - edge, y: corner, width: edge, height: size.height - corner)
        case .bottom:
            return CGRect(x: 0, y: 0, width: size.width - corner, height: edge)
        case .corner:
            return CGRect(x: size.width - corner, y: 0, width: corner, height: corner)
        }
    }

    @MainActor var cursor: NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch self {
            case .right: position = .right
            case .bottom: position = .bottom
            case .corner: position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        switch self {
        case .right: return .resizeLeftRight
        case .bottom: return .resizeUpDown
        case .corner:
            if let image = NSImage(
                systemSymbolName: "arrow.up.left.and.arrow.down.right", accessibilityDescription: nil)
            {
                return NSCursor(image: image, hotSpot: NSPoint(x: image.size.width / 2, y: image.size.height / 2))
            }
            return .crosshair
        }
    }
}

/// Cursor rectangles and pointer dispatch share the same window-relative hit regions.
final class NoteHostingView: NSHostingView<NoteCard> {
    private var hoverArea: NSTrackingArea?
    private var hover: (edge: NoteResizeEdge, cursor: NSCursor)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        let area = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited],
            owner: self, userInfo: nil)
        hoverArea = area
        addTrackingArea(area)
    }

    // AppKit manages cursor rectangles for key windows. Desktop notes usually aren't key.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateHover(at: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea { updateHover(at: event.locationInWindow) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea { endHover() }
    }

    private func updateHover(at point: CGPoint) {
        guard let panel = window as? NotePanel, !panel.isKeyWindow else {
            hover = nil
            return
        }
        if let edge = panel.resizeEdge(at: point) {
            if hover?.edge != edge { hover = (edge, edge.cursor) }
            if let hover, NSCursor.current != hover.cursor { hover.cursor.set() }
        } else {
            endHover()
        }
    }

    private func endHover() {
        if let hover, NSCursor.current == hover.cursor { NSCursor.arrow.set() }
        hover = nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let window else { return }
        for edge in NoteResizeEdge.allCases {
            addCursorRect(convert(edge.bounds(in: window.frame.size), from: nil), cursor: edge.cursor)
        }
    }
}

enum NoteSizeStep: CaseIterable {
    case wider, narrower, taller, shorter

    var label: String {
        switch self {
        case .wider: "加宽"
        case .narrower: "减窄"
        case .taller: "加高"
        case .shorter: "降低"
        }
    }

    func frame(from current: CGRect, in screen: CGRect) -> CGRect {
        var size = current.size
        switch self {
        case .wider: size.width += Tokens.Size.resizeStep
        case .narrower: size.width -= Tokens.Size.resizeStep
        case .taller: size.height += Tokens.Size.resizeStep
        case .shorter: size.height -= Tokens.Size.resizeStep
        }
        return DesktopLayout.resized(current, to: size, minimum: Tokens.Size.minimumNote, in: screen)
    }
}

struct NoteResizeDrag {
    let edge: NoteResizeEdge
    let start: CGPoint
    let frame: CGRect
    let screen: CGRect

    func frame(at point: CGPoint) -> CGRect {
        var size = frame.size
        if edge != .bottom { size.width += point.x - start.x }
        if edge != .right { size.height += start.y - point.y }
        return DesktopLayout.resized(frame, to: size, minimum: Tokens.Size.minimumNote, in: screen)
    }
}
