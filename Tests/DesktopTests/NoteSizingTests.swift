import AppKit
import NoteCore
import NoteDesign
import SwiftUI
import Testing

@testable import GlassNotes

extension NativeDesktopTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GLASSNOTES_WINDOW_TESTS"] == "1"))
    func cornerDragPreviewsThenCommitsGeometry() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try NoteLibrary(directory: folder)
        let note = try library.add(text: "拉高", at: .init(display: screen.displayKey, x: 0.1, y: 0.1))
        let state = AppState(library: library)
        let desktop = DesktopWindows(state: state)
        state.changed = { desktop.reconcile() }
        defer { state.changed = nil }
        desktop.reconcile()
        let window = try #require(desktop.windows[note.id])
        let panel = window.panel
        defer { panel.close() }
        try await Task.sleep(for: .milliseconds(150))
        let host = try #require(panel.contentView as? NoteHostingView)
        #expect(
            host.trackingAreas.contains { $0.owner === host && $0.options.contains([.activeAlways, .mouseMoved]) })
        #expect(!panel.isKeyWindow)
        let originalCursor = NSCursor.current
        defer { originalCursor.set() }
        let hover = try #require(
            NSEvent.mouseEvent(
                with: .mouseMoved,
                location: CGPoint(x: panel.frame.width - 2, y: panel.frame.height / 2), modifierFlags: [],
                timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        host.mouseMoved(with: hover)
        #expect(NSCursor.current == NoteResizeEdge.right.cursor)
        #expect(!panel.isKeyWindow)
        func send(_ type: NSEvent.EventType, at point: CGPoint) throws {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: type, location: panel.convertPoint(fromScreen: point),
                    modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
        let initial = panel.frame
        let start = CGPoint(x: initial.maxX - 6, y: initial.minY + 6)
        let end = CGPoint(x: start.x + 40, y: start.y - 60)
        try send(.leftMouseDown, at: start)
        try send(.leftMouseDragged, at: end)
        desktop.reconcile()
        let preview = panel.frame
        #expect(preview.width == initial.width + 40 && preview.height == initial.height + 60)
        #expect(preview.minX == initial.minX && preview.maxY == initial.maxY)
        #expect(library.notes[0] == note)
        try send(.leftMouseUp, at: end)
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.frame == preview && library.notes[0].manualSize == preview.size)
        #expect(
            DesktopLayout.frame(for: library.notes[0].placement, size: preview.size, in: screen.visibleFrame)
                == preview)
        try library.edit(note.id, text: "长清单\n第二行\n第三行")
        #expect(panel.frame == preview)
        window.adjustSize(by: .taller)
        #expect(panel.frame.height == preview.height + 24)
        window.adjustSize(by: nil)
        #expect(library.notes[0].manualSize == nil && panel.frame.size == Tokens.Size.longNote)
        let edge = CGPoint(x: panel.frame.maxX - 4, y: panel.frame.midY)
        try send(.leftMouseDown, at: edge)
        try library.edit(note.id, text: "短签")
        try send(.leftMouseUp, at: edge)
        #expect(library.notes[0].manualSize == nil && panel.frame.size == Tokens.Size.shortNote)
        try library.resize(
            note.id, to: Tokens.Size.minimumNote, at: .init(display: screen.displayKey, x: 1, y: 0.5))
        #expect(!window.card.availableSizeSteps.contains(.narrower))
        #expect(!window.card.availableSizeSteps.contains(.wider))
        #expect(!window.card.availableSizeSteps.contains(.shorter))
        #expect(window.card.availableSizeSteps.contains(.taller))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["GLASSNOTES_WINDOW_TESTS"] == "1"))
    func editorObservesInheritedAndExplicitFontSizesInPlace() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let suite = "GlassNotesTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = try NoteLibrary(directory: folder)
        let note = try library.add(text: "测试草稿", at: .init(display: screen.displayKey, x: 0.2, y: 0.2))
        let state = AppState(library: library)
        let window = NoteWindow(note, state: state, complete: {}, dismissed: {})
        defer { window.panel.close() }
        state.changed = { [weak window] in window?.update(library.notes[0]) }
        defer { state.changed = nil }
        let host = try #require(window.panel.contentView as? NoteHostingView)
        let card = host.rootView
        window.panel.contentView = NSHostingView(rootView: card.defaultAppStorage(defaults))
        try await Task.sleep(for: .milliseconds(150))
        window.edit()
        try await Task.sleep(for: .milliseconds(250))
        let editor = try #require(window.panel.firstResponder as? NSTextView)
        #expect(editor.font?.pointSize == 19)
        let frame = window.panel.frame
        editor.setSelectedRange(NSRange(location: 1, length: 2))
        card.setFontSize(.standard)
        defaults.set("large", forKey: "desktopDefaultFontSize")
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.font?.pointSize == 19)
        card.setFontSize(nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.font?.pointSize == 24)
        #expect(
            window.panel.firstResponder === editor && editor.selectedRange() == NSRange(location: 1, length: 2))
        editor.setMarkedText(
            "pin", selectedRange: NSRange(location: 3, length: 0), replacementRange: editor.selectedRange())
        try #require(editor.hasMarkedText())
        let composed = editor.string
        defaults.set("extraLarge", forKey: "desktopDefaultFontSize")
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.hasMarkedText())
        #expect(editor.string == composed)
        editor.insertText("拼", replacementRange: editor.markedRange())
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.font?.pointSize == 29 && window.card.draft == "测拼稿")
        let current = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("s", selectedRange: NSRange(location: 1, length: 0), replacementRange: current)
        try #require(editor.hasMarkedText())
        defaults.set("small", forKey: "desktopDefaultFontSize")
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.hasMarkedText())
        editor.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: current)
        try await Task.sleep(for: .milliseconds(150))
        #expect(editor.font?.pointSize == 16 && editor.string == "测拼稿")
        #expect(window.panel.frame == frame && library.notes[0].text == note.text)
    }
}
